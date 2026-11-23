//===----- EVMEVMStackModel.cpp - EVM Stack Model ---------------*- C++ -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
//
//===----------------------------------------------------------------------===//

#include "EVMStackModel.h"
#include "EVMMachineFunctionInfo.h"
#include "EVMSubtarget.h"
#include "llvm/CodeGen/MachineFunction.h"

using namespace llvm;

bool llvm::isLinkerPseudoMI(const MachineInstr &MI) {
  return MI.getOpcode() == EVM::DATASIZE || MI.getOpcode() == EVM::DATAOFFSET ||
         MI.getOpcode() == EVM::LOADIMMUTABLE ||
         MI.getOpcode() == EVM::LINKERSYMBOL;
}
bool llvm::isPushOrDupLikeMI(const MachineInstr &MI) {
  return isLinkerPseudoMI(MI) || MI.getOpcode() == EVM::CONST_I256 ||
         MI.getOpcode() == EVM::HEAP_CONST ||
         MI.getOpcode() == EVM::COPY_I256 ||
         MI.getOpcode() == EVM::IMPLICIT_DEF;
}
bool llvm::isNoReturnCallMI(const MachineInstr &MI) {
  assert(MI.getOpcode() == EVM::FCALL && "Unexpected call instruction");
  const MachineOperand *FuncOp = MI.explicit_uses().begin();
  const auto *F = cast<Function>(FuncOp->getGlobal());
  return F->hasFnAttribute(Attribute::NoReturn);
}

static std::string getInstName(const MachineInstr *MI) {
  const MachineFunction *MF = MI->getParent()->getParent();
  const TargetInstrInfo *TII = MF->getSubtarget().getInstrInfo();
  return TII->getName(MI->getOpcode()).str();
}

std::string SymbolSlot::toString() const {
  return getInstName(MI) + ":" + std::string(Symbol->getName());
}
std::string CallerReturnSlot::toString() const {
  const MachineOperand *FuncOp = Call->explicit_uses().begin();
  const auto *F = cast<Function>(FuncOp->getGlobal());
  return "RET[" + std::string(F->getName()) + "]";
}

EVMStackModel::EVMStackModel(MachineFunction &MF, const LiveIntervals &LIS,
                             unsigned StackDepthLimit)
    : MF(MF), LIS(LIS), StackDepthLimit(StackDepthLimit),
      IsRecursive(MF.getFunction().hasFnAttribute("evm-recursive")),
      HasReturnBlock(false),
      FunctionParameters(MF.getInfo<EVMMachineFunctionInfo>()->getNumParams(),
                         getUnusedSlot()) {
  for (MachineBasicBlock &MBB : MF) {
    HasReturnBlock |= MBB.isReturnBlock();
    for (const MachineInstr &MI : instructionsToProcess(&MBB))
      processMI(MI);
  }

  // A function without blocks has no arguments to collect.
  if (MF.empty())
    return;

  for (const MachineInstr &MI : MF.front()) {
    if (MI.getOpcode() == EVM::ARGUMENT) {
      int64_t ArgIdx = MI.getOperand(1).getImm();
      FunctionParameters[ArgIdx] = getRegisterSlot(MI.getOperand(0).getReg());
    }
  }
}

// Return true if \p Callee belongs to the same call graph cycle as \p F, so
// a call to it may create a new activation of \p F. The cycle id is the value
// of the "evm-recursive" attribute, see EVMMarkRecursiveFunctions.
static bool inSameRecursiveCycle(const Function &F, const Function &Callee) {
  if (&Callee == &F)
    return true;

  if (!F.hasFnAttribute("evm-recursive") ||
      !Callee.hasFnAttribute("evm-recursive"))
    return false;

  return F.getFnAttribute("evm-recursive").getValueAsString() ==
         Callee.getFnAttribute("evm-recursive").getValueAsString();
}

bool EVMStackModel::crossesReentrantCall(const Register &Reg) const {
  // The register crosses the call if its value is live into the call and
  // is not killed by it. A register defined by the call has no live-in
  // value there. A register whose last use is a call argument is killed at
  // the call, and its last reload happens before the callee starts.
  const LiveInterval &LI = LIS.getInterval(Reg);
  return any_of(ReentrantCalls, [&LI, this](const MachineInstr *Call) {
    LiveQueryResult Q = LI.Query(LIS.getInstructionIndex(*Call));
    return Q.valueIn() && !Q.isKill();
  });
}

void EVMStackModel::addSpillRegs(const SmallSet<Register, 4> &SpillRegs) const {
  for (const auto &R : SpillRegs) {
    // Note: getRegisterSlot may create the slot. A register whose only use
    // is RET has no slot yet at this point, because RET is not processed by
    // the model.
    auto *RegSlot = getRegisterSlot(R);
    assert(!RegSlot->isSpill() &&
           "Register slot has already been marked as spill");
    RegSlot->setIsSpill();
  }

  if (!spillsNeedCalleeSave())
    return;

  // Sort for a deterministic slot creation order.
  SmallVector<Register> Sorted(SpillRegs.begin(), SpillRegs.end());
  llvm::sort(Sorted, [](Register A, Register B) { return A.id() < B.id(); });
  for (const auto &R : Sorted)
    if (crossesReentrantCall(R))
      getCalleeSavedSlot(R);
}

Stack EVMStackModel::getFunctionEntryStack() const {
  Stack EntryStack;
  bool IsNoReturn = MF.getFunction().hasFnAttribute(Attribute::NoReturn);

  // We assume the function containing PUSHDEPLOYADDRESS instruction has the
  // following properties:
  //   - It is unique (verified in AsmPrinter)
  //   - It appears first in the module layout. TODO: #778
  //   - It does not return and has no arguments
  if (const auto *MFI = MF.getInfo<EVMMachineFunctionInfo>();
      MFI->getHasPushDeployAddress()) {
    MachineBasicBlock::const_iterator I = MF.front().getFirstNonDebugInstr();
    assert(I != MF.front().end() && I->getOpcode() == EVM::PUSHDEPLOYADDRESS &&
           "MF has no PUSHDEPLOYADDRESS");
    assert(IsNoReturn && FunctionParameters.empty() &&
           "PUSHDEPLOYADDRESS in a non - void/nullary function");
    EntryStack.push_back(getRegisterSlot(I->getOperand(0).getReg()));
  }
  if (!IsNoReturn)
    EntryStack.push_back(getCalleeReturnSlot(&MF));

  // Calling convention: input arguments are passed in stack such that the
  // first one specified in the function declaration is passed on the stack TOP.
  append_range(EntryStack, reverse(FunctionParameters));
  return EntryStack;
}

StackSlot *EVMStackModel::getStackSlot(const MachineOperand &MO) const {
  // If the virtual register defines a constant and this is the only
  // definition, emit the literal slot as MI's input.
  const LiveInterval *LI = &LIS.getInterval(MO.getReg());
  if (LI->containsOneValue()) {
    SlotIndex Idx = LIS.getInstructionIndex(*MO.getParent());
    const VNInfo *VNI = LI->Query(Idx).valueIn();
    assert(VNI && "Use of non-existing value");
    assert(!VNI->isPHIDef());
    const MachineInstr *DefMI = LIS.getInstructionFromIndex(VNI->def);
    assert(DefMI && "Dead valno in interval");
    if (DefMI->getOpcode() == EVM::CONST_I256)
      return getLiteralSlot(DefMI->getOperand(1).getCImm()->getValue());
    if (DefMI->getOpcode() == EVM::HEAP_CONST)
      return getHeapConstSlot(DefMI->getOperand(1).getCImm()->getValue(),
                              DefMI->getOperand(2).getCImm()->getValue());
  }
  return getRegisterSlot(MO.getReg());
}

Stack EVMStackModel::getSlotsForInstructionUses(const MachineInstr &MI) const {
  Stack In;
  for (const auto &MO : reverse(MI.explicit_uses())) {
    if (MO.isReg() && MO.getReg() != EVM::SP)
      In.push_back(getStackSlot(MO));
    else if (MO.isMCSymbol())
      In.push_back(getSymbolSlot(MO.getMCSymbol(), &MI));
  }
  return In;
}

void EVMStackModel::processMI(const MachineInstr &MI) {
  unsigned Opc = MI.getOpcode();
  assert(Opc != EVM::STACK_LOAD && Opc != EVM::STACK_STORE &&
         "Unexpected stack memory instruction");
  assert(all_of(MI.implicit_operands(),
                [](const MachineOperand &MO) {
                  return MO.getReg() == EVM::VALUE_STACK ||
                         MO.getReg() == EVM::ARGUMENTS ||
                         MO.getReg() == EVM::SP;
                }) &&
         "Unexpected implicit def or use");

  assert(all_of(MI.explicit_operands(),
                [](const MachineOperand &MO) {
                  return !MO.isReg() ||
                         Register::isVirtualRegister(MO.getReg());
                }) &&
         "Unexpected explicit def or use");

  if (Opc == EVM::FCALL) {
    const auto *Callee =
        cast<Function>(MI.explicit_uses().begin()->getGlobal());
    if (Callee->hasFnAttribute("evm-recursive"))
      RecursiveCalls.insert(&MI);
    if (inSameRecursiveCycle(MF.getFunction(), *Callee))
      ReentrantCalls.insert(&MI);

    Stack Input;
    if (!isNoReturnCallMI(MI))
      Input.push_back(getCallerReturnSlot(&MI));

    append_range(Input, getSlotsForInstructionUses(MI));
    MIInputMap[&MI] = Input;
    return;
  }
  if (Opc == EVM::CONST_I256) {
    MIInputMap[&MI] =
        Stack(1, getLiteralSlot(MI.getOperand(1).getCImm()->getValue()));
    return;
  }
  if (Opc == EVM::HEAP_CONST) {
    MIInputMap[&MI] =
        Stack(1, getHeapConstSlot(MI.getOperand(1).getCImm()->getValue(),
                                  MI.getOperand(2).getCImm()->getValue()));
    return;
  }
  if (isLinkerPseudoMI(MI)) {
    MCSymbol *Sym = MI.getOperand(1).getMCSymbol();
    MIInputMap[&MI] = Stack(1, getSymbolSlot(Sym, &MI));
    return;
  }
  if (Opc == EVM::IMPLICIT_DEF) {
    MIInputMap[&MI] = Stack(1, getLiteralSlot(APInt::getZero(256)));
    return;
  }
  MIInputMap[&MI] = getSlotsForInstructionUses(MI);
}

Stack EVMStackModel::getReturnArguments(const MachineInstr &MI) const {
  assert(MI.getOpcode() == EVM::RET);
  Stack Input = getSlotsForInstructionUses(MI);
  // We need to reverse input operands to restore original ordering,
  // in the instruction.
  // Calling convention: return values are passed in stack such that the
  // last one specified in the RET instruction is passed on the stack TOP.
  std::reverse(Input.begin(), Input.end());
  Input.push_back(getCalleeReturnSlot(&MF));
  // The callee-saved words of the spill slots sit on top. The code emitter
  // consumes each of them with a store back to its slot just before the
  // return jump. This restores the caller's spill area.
  append_range(Input, getCalleeSavedSlots());
  return Input;
}
