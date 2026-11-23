//===--- EVMOptimizeHeapConst.cpp - Optimize heap constants ---------------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// This pass folds arithmetic on HEAP_CONST and a constant into one HEAP_CONST,
// which EVMFinalizeStackFrames converts into a constant.
// It also sinks HEAP_CONST phi inputs into their incoming blocks to reduce
// register pressure.
//
// It erases the instructions it leaves unused.
//
//===----------------------------------------------------------------------===//

#include "EVM.h"
#include "EVMMachineFunctionInfo.h"
#include "MCTargetDesc/EVMMCTargetDesc.h"
#include "llvm/ADT/DenseMap.h"
#include "llvm/ADT/PostOrderIterator.h"
#include "llvm/CodeGen/MachineFunctionPass.h"
#include "llvm/CodeGen/MachineInstrBuilder.h"
#include "llvm/CodeGen/MachineRegisterInfo.h"
#include "llvm/CodeGen/TargetInstrInfo.h"
#include "llvm/CodeGen/TargetRegisterInfo.h"
#include "llvm/CodeGen/TargetSubtargetInfo.h"
#include "llvm/IR/Constants.h"

using namespace llvm;

#define DEBUG_TYPE "evm-optimize-heap-const"

namespace {
class EVMOptimizeHeapConst final : public MachineFunctionPass {
public:
  static char ID;

  EVMOptimizeHeapConst() : MachineFunctionPass(ID) {}

  StringRef getPassName() const override {
    return "EVM optimize heap constants";
  }

  void getAnalysisUsage(AnalysisUsage &AU) const override {
    AU.setPreservesCFG();
    MachineFunctionPass::getAnalysisUsage(AU);
  }

  bool runOnMachineFunction(MachineFunction &MF) override;
};
} // end anonymous namespace

char EVMOptimizeHeapConst::ID = 0;

INITIALIZE_PASS(EVMOptimizeHeapConst, DEBUG_TYPE, "Optimize EVM heap constants",
                false, false)

FunctionPass *llvm::createEVMOptimizeHeapConst() {
  return new EVMOptimizeHeapConst();
}

// Whether MI adds its operands: an ADD, or an OR whose operands share no bits.
static bool isAddLike(const MachineInstr &MI) {
  return MI.getOpcode() == EVM::ADD ||
         (MI.getOpcode() == EVM::OR && MI.getFlag(MachineInstr::Disjoint));
}

// Whether MI is an add-like or SUB of a HEAP_CONST and a constant.
static bool isFoldingCandidate(const MachineInstr &MI,
                               const MachineRegisterInfo &MRI) {
  if (!isAddLike(MI) && MI.getOpcode() != EVM::SUB)
    return false;

  const MachineInstr *LHS = MRI.getVRegDef(MI.getOperand(1).getReg());
  const MachineInstr *RHS = MRI.getVRegDef(MI.getOperand(2).getReg());
  if (!LHS || !RHS)
    return false;

  if (LHS->getOpcode() == EVM::HEAP_CONST &&
      RHS->getOpcode() == EVM::CONST_I256)
    return true;

  // Instruction selection puts the constant of an add-like second, so only a
  // SUB can have it first.
  return MI.getOpcode() == EVM::SUB && LHS->getOpcode() == EVM::CONST_I256 &&
         RHS->getOpcode() == EVM::HEAP_CONST;
}

// Returns the fixed part and factor of add-like MI, for a constant c:
//   (HEAP_CONST fixed, factor) + c = HEAP_CONST fixed + c, factor
static std::pair<APInt, APInt> foldAddLike(const MachineInstr &MI,
                                           const MachineRegisterInfo &MRI) {
  const MachineInstr *HeapConst = MRI.getVRegDef(MI.getOperand(1).getReg());
  const MachineInstr *Const = MRI.getVRegDef(MI.getOperand(2).getReg());
  const APInt &Fixed = HeapConst->getOperand(1).getCImm()->getValue();
  const APInt &Factor = HeapConst->getOperand(2).getCImm()->getValue();
  const APInt &C = Const->getOperand(1).getCImm()->getValue();
  return {Fixed + C, Factor};
}

// Returns the fixed part and factor of SUB MI, for a constant c:
//   (HEAP_CONST fixed, factor) - c = HEAP_CONST fixed - c, factor
//   c - (HEAP_CONST fixed, factor) = HEAP_CONST c - fixed, -factor
static std::pair<APInt, APInt> foldSub(const MachineInstr &MI,
                                       const MachineRegisterInfo &MRI) {
  const MachineInstr *LHS = MRI.getVRegDef(MI.getOperand(1).getReg());
  const MachineInstr *RHS = MRI.getVRegDef(MI.getOperand(2).getReg());
  if (LHS->getOpcode() == EVM::HEAP_CONST) {
    const APInt &Fixed = LHS->getOperand(1).getCImm()->getValue();
    const APInt &Factor = LHS->getOperand(2).getCImm()->getValue();
    const APInt &C = RHS->getOperand(1).getCImm()->getValue();
    return {Fixed - C, Factor};
  }

  const APInt &C = LHS->getOperand(1).getCImm()->getValue();
  const APInt &Fixed = RHS->getOperand(1).getCImm()->getValue();
  const APInt &Factor = RHS->getOperand(2).getCImm()->getValue();
  return {C - Fixed, -Factor};
}

// Folds arithmetic on HEAP_CONST and a constant into one HEAP_CONST, and adds
// the operands it no longer reads to MaybeUnused. Blocks are visited in reverse
// post-order, so a chain of such operations folds into a single HEAP_CONST.
static bool foldHeapConst(MachineFunction &MF,
                          SmallVectorImpl<Register> &MaybeUnused) {
  MachineRegisterInfo &MRI = MF.getRegInfo();
  const TargetInstrInfo *TII = MF.getSubtarget().getInstrInfo();
  const TargetRegisterInfo *TRI = MF.getSubtarget().getRegisterInfo();
  LLVMContext &Context = MF.getFunction().getContext();
  bool Changed = false;
  ReversePostOrderTraversal<MachineFunction *> RPOT(&MF);
  for (MachineBasicBlock *MBB : RPOT) {
    for (MachineInstr &MI : make_early_inc_range(*MBB)) {
      if (!isFoldingCandidate(MI, MRI))
        continue;

      auto [Fixed, Factor] =
          isAddLike(MI) ? foldAddLike(MI, MRI) : foldSub(MI, MRI);
      BuildMI(*MBB, MI, MI.getDebugLoc(), TII->get(EVM::HEAP_CONST),
              MI.getOperand(0).getReg())
          .addCImm(ConstantInt::get(Context, Fixed))
          .addCImm(ConstantInt::get(Context, Factor))
          ->addRegisterDead(EVM::ARGUMENTS, TRI);
      MaybeUnused.push_back(MI.getOperand(1).getReg());
      MaybeUnused.push_back(MI.getOperand(2).getReg());
      MI.eraseFromParent();
      Changed = true;
    }
  }
  return Changed;
}

// Puts a copy of each HEAP_CONST phi input at the end of its incoming block, so
// the value is live only from there to the phi. The phis that read identical
// HEAP_CONSTs from one block share the copy. The input can be a copy of a
// HEAP_CONST, made by a no-op cast. Adds the replaced inputs to MaybeUnused.
static bool sinkPhiInputs(MachineFunction &MF,
                          SmallVectorImpl<Register> &MaybeUnused) {
  MachineRegisterInfo &MRI = MF.getRegInfo();
  const TargetInstrInfo *TII = MF.getSubtarget().getInstrInfo();
  const TargetRegisterInfo *TRI = MF.getSubtarget().getRegisterInfo();

  // A HEAP_CONST put at the end of a block: the block, fixed and factor.
  using HeapConstKey =
      std::tuple<MachineBasicBlock *, const ConstantInt *, const ConstantInt *>;
  DenseMap<HeapConstKey, Register> SunkHeapConsts;
  bool Changed = false;
  for (MachineBasicBlock &MBB : MF) {
    for (MachineInstr &Phi : MBB.phis()) {
      for (unsigned I = 1, E = Phi.getNumOperands(); I != E; I += 2) {
        MachineOperand &Input = Phi.getOperand(I);
        MachineBasicBlock &Incoming = *Phi.getOperand(I + 1).getMBB();
        Register Source = TRI->lookThruCopyLike(Input.getReg(), &MRI);
        if (!Source.isVirtual())
          continue;

        MachineInstr *HeapConst = MRI.getVRegDef(Source);
        if (!HeapConst || HeapConst->getOpcode() != EVM::HEAP_CONST ||
            HeapConst->getParent() == &Incoming)
          continue;

        // MachineCSE does not merge identical instructions used only by phis,
        // so phis reading the same value from Incoming share one HEAP_CONST.
        Register &IncomingHeapConst =
            SunkHeapConsts[{&Incoming, HeapConst->getOperand(1).getCImm(),
                            HeapConst->getOperand(2).getCImm()}];
        if (!IncomingHeapConst.isValid()) {
          IncomingHeapConst =
              MRI.createVirtualRegister(MRI.getRegClass(Input.getReg()));
          BuildMI(Incoming, Incoming.getFirstTerminator(),
                  HeapConst->getDebugLoc(), TII->get(EVM::HEAP_CONST),
                  IncomingHeapConst)
              .add(HeapConst->getOperand(1))
              .add(HeapConst->getOperand(2))
              ->addRegisterDead(EVM::ARGUMENTS, TRI);
        }
        MaybeUnused.push_back(Input.getReg());
        Input.setReg(IncomingHeapConst);
        Changed = true;
      }
    }
  }
  return Changed;
}

// Erases the definition of each register that nothing uses, and any copy it
// read that then has no users.
static void eraseUnused(MachineRegisterInfo &MRI, ArrayRef<Register> Regs) {
  for (Register Reg : Regs) {
    while (Reg.isVirtual() && MRI.use_nodbg_empty(Reg)) {
      MachineInstr *Def = MRI.getVRegDef(Reg);

      // Skip already removed instructions.
      if (!Def)
        break;

      Reg = Def->isCopy() ? Def->getOperand(1).getReg() : Register();
      Def->eraseFromParent();
    }
  }
}

bool EVMOptimizeHeapConst::runOnMachineFunction(MachineFunction &MF) {
  if (!MF.getInfo<EVMMachineFunctionInfo>()->getHasHeapConst())
    return false;

  SmallVector<Register, 8> MaybeUnused;
  bool Changed = foldHeapConst(MF, MaybeUnused);
  Changed |= sinkPhiInputs(MF, MaybeUnused);
  eraseUnused(MF.getRegInfo(), MaybeUnused);
  return Changed;
}
