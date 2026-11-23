//===----------- EVMTargetTransformInfo.cpp - EVM-specific TTI -*- C++ -*--===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// This file defines the EVM-specific TargetTransformInfo
// implementation.
//
//===----------------------------------------------------------------------===//

#include "EVMTargetTransformInfo.h"
#include "llvm/Analysis/ScalarEvolutionExpressions.h"
#include "llvm/IR/IntrinsicsEVM.h"
#include "llvm/Transforms/InstCombine/InstCombiner.h"
using namespace llvm;
using namespace llvm::PatternMatch;

#define DEBUG_TYPE "evmtti"

static std::optional<Instruction *> instCombineSignExtend(InstCombiner &IC,
                                                          IntrinsicInst &II) {
  // Fold signextend(b, signextend(b, x)) -> signextend(b, x)
  Value *B = nullptr, *X = nullptr;
  if (match(&II, m_Intrinsic<Intrinsic::evm_signextend>(
                     m_Value(B), m_Intrinsic<Intrinsic::evm_signextend>(
                                     m_Deferred(B), m_Value(X)))))
    return IC.replaceInstUsesWith(II, II.getArgOperand(1));

  return std::nullopt;
}

std::optional<Instruction *>
EVMTTIImpl::instCombineIntrinsic(InstCombiner &IC, IntrinsicInst &II) const {
  if (II.getIntrinsicID() == Intrinsic::evm_signextend)
    return instCombineSignExtend(IC, II);

  return std::nullopt;
}

unsigned EVMTTIImpl::getAssumedAddrSpace(const Value *V) const {
  const auto *LD = dyn_cast<LoadInst>(V);
  if (!LD)
    return 0;

  return LD->getPointerAddressSpace();
}

InstructionCost EVMTTIImpl::getVectorInstrCost(unsigned Opcode, Type *Val,
                                               TTI::TargetCostKind CostKind,
                                               unsigned Index, const Value *,
                                               const Value *) const {
  InstructionCost Cost = BasicTTIImplBase::getVectorInstrCost(
      Opcode, Val, CostKind, Index, nullptr, nullptr);
  return Cost + 25 * TargetTransformInfo::TCC_Expensive;
}

// Whether V, in each iteration of L once unrolled, is memoryguard plus a
// constant, which ISel turns into a HEAP_CONST.
static bool isHeapConstWhenUnrolled(Value *V, const Loop *L,
                                    ScalarEvolution &SE) {
  if (!SE.isSCEVable(V->getType()))
    return false;

  const auto *AddRec = dyn_cast<SCEVAddRecExpr>(SE.getSCEV(V));
  if (!AddRec || AddRec->getLoop() != L || !AddRec->isAffine() ||
      !isa<SCEVConstant>(AddRec->getStepRecurrence(SE)))
    return false;

  const SCEV *Start = AddRec->getStart();
  if (const auto *Add = dyn_cast<SCEVAddExpr>(Start))
    if (Add->getNumOperands() == 2 && isa<SCEVConstant>(Add->getOperand(0)))
      Start = Add->getOperand(1);
  const auto *Base = dyn_cast<SCEVUnknown>(Start);
  return Base &&
         match(Base->getValue(), m_Intrinsic<Intrinsic::evm_memoryguard>());
}

void EVMTTIImpl::getUnrollingPreferences(Loop *L, ScalarEvolution &SE,
                                         TTI::UnrollingPreferences &UP,
                                         OptimizationRemarkEmitter *ORE) const {
  BaseT::getUnrollingPreferences(L, SE, UP, ORE);

  // Only allow unrolling small loops.
  UP.Threshold = 4;
  UP.MaxIterationsCountToAnalyze = 4;

  // The unroll cost charges the heap address arithmetic of each iteration,
  // which folds away when the heap start is a constant. memoryguard is a
  // constant only to codegen, so the threshold takes that charge instead.
  // The trip count is the one the unroller takes, the smallest exact one of
  // any exit, which a loop with an early exit such as a range check has too.
  unsigned TripCount = 0;
  SmallVector<BasicBlock *, 8> ExitingBlocks;
  L->getExitingBlocks(ExitingBlocks);
  for (BasicBlock *ExitingBlock : ExitingBlocks)
    if (unsigned TC = SE.getSmallConstantTripCount(L, ExitingBlock))
      if (!TripCount || TC < TripCount)
        TripCount = TC;
  if (TripCount && TripCount <= UP.MaxIterationsCountToAnalyze) {
    InstructionCost HeapCost = 0;
    for (BasicBlock *BB : L->blocks())
      for (Instruction &I : *BB) {
        Value *Address = isa<IntToPtrInst>(I) ? I.getOperand(0) : &I;
        if (!isHeapConstWhenUnrolled(Address, L, SE))
          continue;
        SmallVector<const Value *, 2> Operands(I.operand_values());
        HeapCost += getInstructionCost(&I, Operands, TTI::TCK_SizeAndLatency);
      }
    UP.Threshold += HeapCost.getValue() * TripCount;
  }

  // Disable runtime, partial unrolling and unrolling using
  // trip count upper bound.
  UP.Partial = UP.Runtime = UP.UpperBound = false;
  UP.PartialThreshold = 0;

  // Avoid unrolling when optimizing for size.
  UP.OptSizeThreshold = 0;
  UP.PartialOptSizeThreshold = 0;
}

bool EVMTTIImpl::isLSRCostLess(const TargetTransformInfo::LSRCost &C1,
                               const TargetTransformInfo::LSRCost &C2) const {
  return C1.NumRegs < C2.NumRegs;
}

bool EVMTTIImpl::isNumRegsMajorCostOfLSR() const { return true; }
