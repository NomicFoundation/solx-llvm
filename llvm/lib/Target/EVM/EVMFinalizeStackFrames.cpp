//===----- EVMFinalizeStackFrames.cpp - Finalize stack frames --*- C++ -*--===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// This pass places the stack frames of all functions one after another from
// the memoryguard size, with the heap past them, and replaces each frame index
// push and HEAP_CONST_S with a push of its value. It reports the size of the
// frames to the front end as a diagnostic.
//
//===----------------------------------------------------------------------===//

#include "EVM.h"
#include "EVMDiagnosticInfo.h"
#include "EVMMachineFunctionInfo.h"
#include "EVMSubtarget.h"
#include "MCTargetDesc/EVMMCTargetDesc.h"
#include "TargetInfo/EVMTargetInfo.h"
#include "llvm/CodeGen/MachineFrameInfo.h"
#include "llvm/CodeGen/MachineModuleInfo.h"
#include "llvm/CodeGen/Passes.h"
#include "llvm/CodeGen/TargetInstrInfo.h"
#include "llvm/CodeGen/TargetSubtargetInfo.h"
#include "llvm/IR/Constants.h"
#include "llvm/IR/Module.h"
#include "llvm/InitializePasses.h"
#include <limits>

using namespace llvm;

#define DEBUG_TYPE "evm-finalize-stack-frames"
#define PASS_NAME "EVM finalize stack frames"

static const ConstantInt *getFlag(const Module &M, StringRef Name) {
  return mdconst::extract_or_null<ConstantInt>(M.getModuleFlag(Name));
}

namespace {
class EVMFinalizeStackFrames : public ModulePass {
public:
  static char ID;

  EVMFinalizeStackFrames() : ModulePass(ID) {
    initializeEVMFinalizeStackFramesPass(*PassRegistry::getPassRegistry());
  }

  bool runOnModule(Module &M) override;

  StringRef getPassName() const override { return PASS_NAME; }

  void getAnalysisUsage(AnalysisUsage &AU) const override {
    AU.addRequired<MachineModuleInfoWrapperPass>();
    AU.addPreserved<MachineModuleInfoWrapperPass>();
    AU.setPreservesAll();
    ModulePass::getAnalysisUsage(AU);
  }

private:
  /// Calculate the stack allocation offsets for all stack objects, starting at
  /// CurOffset, and return the stack size.
  uint64_t calculateFrameObjectOffsets(MachineFunction &MF,
                                       uint64_t CurOffset) const;

  /// Replace each frame index push and HEAP_CONST_S with a push of its value.
  void lowerFrameAndHeapConsts(MachineFunction &MF, const APInt &SpillAreaStart,
                               uint64_t SpillAreaSize) const;
};
} // end anonymous namespace

char EVMFinalizeStackFrames::ID = 0;

INITIALIZE_PASS_BEGIN(EVMFinalizeStackFrames, DEBUG_TYPE, PASS_NAME, false,
                      false)
INITIALIZE_PASS_DEPENDENCY(MachineModuleInfoWrapperPass)
INITIALIZE_PASS_END(EVMFinalizeStackFrames, DEBUG_TYPE, PASS_NAME, false, false)

ModulePass *llvm::createEVMFinalizeStackFrames() {
  return new EVMFinalizeStackFrames();
}

uint64_t
EVMFinalizeStackFrames::calculateFrameObjectOffsets(MachineFunction &MF,
                                                    uint64_t CurOffset) const {
  // Bail out if there are no stack objects.
  auto &MFI = MF.getFrameInfo();
  if (!MFI.hasStackObjects())
    return 0;

  // Set the stack offsets for each object.
  uint64_t StackSize = 0;
  for (int I = 0, E = MFI.getObjectIndexEnd(); I != E; ++I) {
    if (MFI.isDeadObjectIndex(I))
      continue;

    MFI.setObjectOffset(I, CurOffset + StackSize);
    StackSize += alignTo(MFI.getObjectSize(I), 32);
  }
  return StackSize;
}

void EVMFinalizeStackFrames::lowerFrameAndHeapConsts(
    MachineFunction &MF, const APInt &SpillAreaStart,
    uint64_t SpillAreaSize) const {
  const MachineFrameInfo &MFI = MF.getFrameInfo();
  const TargetInstrInfo *TII = MF.getSubtarget().getInstrInfo();

  // Replaces MI with the shortest push of Value.
  auto ReplaceWithPush = [&](MachineInstr &MI, const APInt &Value) {
    unsigned PushOpc =
        EVM::getPUSHOpcode(Value, MF.getSubtarget<EVMSubtarget>().hasPush0());
    auto NewMI = BuildMI(*MI.getParent(), MI, MI.getDebugLoc(),
                         TII->get(EVM::getStackOpcode(PushOpc)));
    if (PushOpc != EVM::PUSH0)
      NewMI.addCImm(ConstantInt::get(MF.getFunction().getContext(), Value));
    MI.eraseFromParent();
  };

  for (MachineBasicBlock &MBB : MF) {
    for (MachineInstr &MI : make_early_inc_range(MBB)) {
      if (MI.getOpcode() == EVM::PUSH_FRAME) {
        ReplaceWithPush(MI, SpillAreaStart + MFI.getObjectOffset(
                                                 MI.getOperand(0).getIndex()));
      } else if (MI.getOpcode() == EVM::HEAP_CONST_S) {
        const APInt &Fixed = MI.getOperand(0).getCImm()->getValue();
        const APInt &Factor = MI.getOperand(1).getCImm()->getValue();
        ReplaceWithPush(MI, Fixed + Factor * SpillAreaSize);
      }
    }
  }
}

bool EVMFinalizeStackFrames::runOnModule(Module &M) {
  LLVM_DEBUG({ dbgs() << "********** Finalize stack frames **********\n"; });

  uint64_t TotalStackSize = 0;
  MachineModuleInfo &MMI = getAnalysis<MachineModuleInfoWrapperPass>().getMMI();
  SmallVector<MachineFunction *, 8> ToReplace;

  // Place each function's frame past the previous one in the spill area.
  for (Function &F : M) {
    MachineFunction *MF = MMI.getMachineFunction(F);
    if (!MF)
      continue;

    uint64_t StackSize = calculateFrameObjectOffsets(*MF, TotalStackSize);
    if (StackSize > 0 ||
        MF->getInfo<EVMMachineFunctionInfo>()->getHasHeapConst())
      ToReplace.push_back(MF);
    TotalStackSize += StackSize;
  }
  LLVM_DEBUG({ dbgs() << "Total stack size: " << TotalStackSize << "\n"; });

  // Without a memoryguard, memory-unsafe assembly may use any address, so
  // there is no memory for the frames and the diagnostic is an error. The
  // frames still get addresses so that code generation finishes, and the front
  // end drops its output.
  const ConstantInt *MemoryGuardSize = getFlag(M, EVMMemoryGuardSizeFlag);
  if (TotalStackSize > 0)
    M.getContext().diagnose(DiagnosticInfoEVMSpillArea(
        M, TotalStackSize, MemoryGuardSize ? DS_Remark : DS_Error));

  // The optimizer took every memoryguard to be its size plus a spill area
  // below 2^32 bytes.
  if (TotalStackSize > std::numeric_limits<uint32_t>::max() && MemoryGuardSize)
    report_fatal_error("The spill area reaches 2^32 bytes");

  APInt SpillAreaStart = MemoryGuardSize
                             ? MemoryGuardSize->getValue().zextOrTrunc(256)
                             : APInt::getZero(256);
  for (MachineFunction *MF : ToReplace)
    lowerFrameAndHeapConsts(*MF, SpillAreaStart, TotalStackSize);

  return !ToReplace.empty();
}
