//===-- EVMAliasAnalysis.cpp - EVM alias analysis ---------------*- C++ -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// This is the EVM address space based alias analysis pass.
//
//===----------------------------------------------------------------------===//

#include "EVMAliasAnalysis.h"
#include "EVM.h"
#include "llvm/Analysis/ValueTracking.h"
#include "llvm/IR/Instructions.h"
#include "llvm/IR/IntrinsicInst.h"
#include "llvm/IR/IntrinsicsEVM.h"
#include "llvm/IR/Module.h"
#include <optional>

using namespace llvm;

#define DEBUG_TYPE "evm-aa"

AnalysisKey EVMAA::Key;

// Register this pass...
char EVMAAWrapperPass::ID = 0;
char EVMExternalAAWrapper::ID = 0;

INITIALIZE_PASS(EVMAAWrapperPass, "evm-aa",
                "EVM Address space based Alias Analysis", false, true)

INITIALIZE_PASS(EVMExternalAAWrapper, "evm-aa-wrapper",
                "EVM Address space based Alias Analysis Wrapper", false, true)

ImmutablePass *llvm::createEVMAAWrapperPass() { return new EVMAAWrapperPass(); }

ImmutablePass *llvm::createEVMExternalAAWrapperPass() {
  return new EVMExternalAAWrapper();
}

// Get the base pointer and the offset by looking through the
// ptrtoint+arithmetic+inttoptr sequence.
static std::pair<const Value *, APInt>
getBaseWithOffset(const Value *V, unsigned BitWidth, unsigned MaxLookup = 6) {
  auto Offset = APInt::getZero(BitWidth);

  // Bail out if this is not an inttoptr instruction.
  if (!isa<IntToPtrInst>(V))
    return {nullptr, Offset};

  V = cast<IntToPtrInst>(V)->getOperand(0);

  for (unsigned I = 0; I < MaxLookup; ++I) {
    // If this is a ptrtoint, get the operand and stop the lookup.
    if (const auto *PtrToInt = dyn_cast<PtrToIntInst>(V)) {
      V = PtrToInt->getOperand(0);
      break;
    }

    // We only handle binary operations.
    const auto *BOp = dyn_cast<BinaryOperator>(V);
    if (!BOp)
      break;

    // With constant operand.
    const auto *CI = dyn_cast<ConstantInt>(BOp->getOperand(1));
    if (!CI)
      break;

    auto Val = CI->getValue();

    // If the value is larger than the current bitwidth, extend the offset
    // and remember the new bitwidth.
    if (Val.getBitWidth() > BitWidth) {
      BitWidth = Val.getBitWidth();
      Offset = Offset.sext(BitWidth);
    } else {
      // Otherwise, extend the value to the current bitwidth.
      Val = Val.sext(BitWidth);
    }

    // TODO: CPR-1652 Support more instructions.
    if (BOp->getOpcode() == Instruction::Add)
      Offset += Val;
    else if (BOp->getOpcode() == Instruction::Sub)
      Offset -= Val;
    else
      break;

    V = BOp->getOperand(0);
  }
  return {V, Offset};
}

static std::optional<APInt> getConstStartLoc(const MemoryLocation &Loc,
                                             unsigned BitWidth) {
  if (isa<ConstantPointerNull>(Loc.Ptr))
    return APInt::getZero(BitWidth);

  if (const auto *CE = dyn_cast<ConstantExpr>(Loc.Ptr)) {
    if (CE->getOpcode() == Instruction::IntToPtr) {
      if (auto *CI = dyn_cast<ConstantInt>(CE->getOperand(0)))
        return CI->getValue();
    }
  }

  if (const auto *IntToPtr = dyn_cast<IntToPtrInst>(Loc.Ptr)) {
    if (auto *CI = dyn_cast<ConstantInt>(IntToPtr->getOperand(0)))
      return CI->getValue();
  }

  return std::nullopt;
}

AliasResult EVMAAResult::alias(const MemoryLocation &LocA,
                               const MemoryLocation &LocB, AAQueryInfo &AAQI,
                               const Instruction *I) {
  const unsigned ASA = LocA.Ptr->getType()->getPointerAddressSpace();
  const unsigned ASB = LocB.Ptr->getType()->getPointerAddressSpace();

  // If we don't know what this is, bail out.
  if (ASA > EVMAS::MAX_ADDRESS || ASB > EVMAS::MAX_ADDRESS)
    return AAResultBase::alias(LocA, LocB, AAQI, I);

  // Pointers can't alias if they are not in the same address space.
  if (ASA != ASB)
    return AliasResult::NoAlias;

  // Since pointers are in the same address space, handle only cases that are
  // interesting to us.
  if (ASA != EVMAS::AS_STORAGE && ASA != EVMAS::AS_TSTORAGE &&
      ASA != EVMAS::AS_HEAP)
    return AAResultBase::alias(LocA, LocB, AAQI, I);

  LocationSize SizeA = LocA.Size;
  LocationSize SizeB = LocB.Size;

  // We can only reason if one size is precise and the other is precise or
  // afterPointer.
  if ((!SizeA.isPrecise() && SizeA != LocationSize::afterPointer()) ||
      (!SizeB.isPrecise() && SizeB != LocationSize::afterPointer()) ||
      (SizeA == LocationSize::afterPointer() &&
       SizeB == LocationSize::afterPointer()))
    return AAResultBase::alias(LocA, LocB, AAQI, I);

  // Only 256-bit keys are valid for storage.
  if (ASA == EVMAS::AS_STORAGE || ASA == EVMAS::AS_TSTORAGE) {
    constexpr unsigned KeyByteWidth = 32;
    if (SizeA != KeyByteWidth || SizeB != KeyByteWidth)
      return AAResultBase::alias(LocA, LocB, AAQI, I);
  }

  unsigned BitWidth = DL.getPointerSizeInBits(ASA);
  auto StartA = getConstStartLoc(LocA, BitWidth);
  auto StartB = getConstStartLoc(LocB, BitWidth);

  // If we don't have constant start locations, try to get the base pointer and
  // the offset. In case we managed to find them and pointers have the same
  // base, we can compare offsets to prove aliasing. Otherwise, forward the
  // query to the next alias analysis.
  if (!StartA || !StartB) {
    auto [BaseA, OffsetA] = getBaseWithOffset(LocA.Ptr, BitWidth);
    auto [BaseB, OffsetB] = getBaseWithOffset(LocB.Ptr, BitWidth);
    if (!BaseA || !BaseB || BaseA != BaseB)
      return AAResultBase::alias(LocA, LocB, AAQI, I);

    StartA = OffsetA;
    StartB = OffsetB;
  }

  // Extend start locations to the same bitwidth and not less than pointer size.
  unsigned MaxBitWidth = std::max(StartA->getBitWidth(), StartB->getBitWidth());
  MaxBitWidth = std::max(MaxBitWidth, BitWidth);
  const APInt StartAVal = StartA->sext(MaxBitWidth);
  const APInt StartBVal = StartB->sext(MaxBitWidth);

  // Keys in storage can't overlap.
  if (ASA == EVMAS::AS_STORAGE || ASA == EVMAS::AS_TSTORAGE) {
    if (StartAVal == StartBVal)
      return AliasResult::MustAlias;
    return AliasResult::NoAlias;
  }

  bool HasImpreciseSize = !SizeA.isPrecise() || !SizeB.isPrecise();

  // If heap locations are the same, they either must or partially alias based
  // on the size of locations.
  if (StartAVal == StartBVal) {
    // If either of the memory references is empty, it doesn't matter what the
    // pointer values are.
    if (SizeA.isZero() || SizeB.isZero())
      return AliasResult::NoAlias;

    // If both sizes are imprecise, we can't say for sure if they must or
    // partially alias, so be conservative and forward the query.
    if (HasImpreciseSize)
      return AAResultBase::alias(LocA, LocB, AAQI, I);
    if (SizeA == SizeB)
      return AliasResult::MustAlias;
    return AliasResult::PartialAlias;
  }

  // Handle the case where one of the sizes is imprecise.
  if (HasImpreciseSize) {
    APInt PreciseEnd, ImpreciseStart;
    if (SizeA.isPrecise()) {
      PreciseEnd = StartAVal + SizeA.getValue();
      ImpreciseStart = StartBVal;
    } else {
      assert(SizeB.isPrecise() && "One size must be precise");
      PreciseEnd = StartBVal + SizeB.getValue();
      ImpreciseStart = StartAVal;
    }

    // We can only prove NoAlias iff the imprecise location is larger or equal
    // than the precise location end.
    if (ImpreciseStart.sge(PreciseEnd))
      return AliasResult::NoAlias;

    // If the imprecise location is in the middle of the precise location,
    // we can return PartialAlias, but ignore such cases as unlikely to worth
    // the effort.
    return AAResultBase::alias(LocA, LocB, AAQI, I);
  }

  // Handle the case where both sizes are known.
  auto DoesOverlap = [](const APInt &X, const APInt &XEnd, const APInt &Y) {
    return Y.sge(X) && Y.slt(XEnd);
  };

  // For heap accesses, if locations don't overlap, they are not aliasing.
  if (!DoesOverlap(StartAVal, StartAVal + SizeA.getValue(), StartBVal) &&
      !DoesOverlap(StartBVal, StartBVal + SizeB.getValue(), StartAVal))
    return AliasResult::NoAlias;
  return AliasResult::PartialAlias;
}

ModRefInfo EVMAAResult::getArgModRefInfo(const CallBase *Call,
                                         unsigned ArgIdx) {
  if (Call->doesNotAccessMemory(ArgIdx))
    return ModRefInfo::NoModRef;

  if (Call->onlyWritesMemory(ArgIdx))
    return ModRefInfo::Mod;

  if (Call->onlyReadsMemory(ArgIdx))
    return ModRefInfo::Ref;

  return ModRefInfo::ModRef;
}

static MemoryLocation getMemLocForArgument(const CallBase *Call,
                                           unsigned ArgIdx) {
  AAMDNodes AATags = Call->getAAMetadata();
  const Value *Arg = Call->getArgOperand(ArgIdx);
  const auto *II = cast<IntrinsicInst>(Call);

  auto GetMemLocation = [Call, Arg, &AATags](unsigned MemSizeArgIdx) {
    const auto *LenCI =
        dyn_cast<ConstantInt>(Call->getArgOperand(MemSizeArgIdx));
    if (LenCI && LenCI->getValue().getActiveBits() <= 64)
      return MemoryLocation(Arg, LocationSize::precise(LenCI->getZExtValue()),
                            AATags);
    return MemoryLocation::getAfter(Arg, AATags);
  };

  switch (II->getIntrinsicID()) {
  case Intrinsic::evm_return: {
    assert((ArgIdx == 0) && "Invalid argument index for return");
    return GetMemLocation(ArgIdx + 1);
  }
  case Intrinsic::evm_create:
  case Intrinsic::evm_create2: {
    assert((ArgIdx == 1) && "Invalid argument index for create/create2");
    return GetMemLocation(ArgIdx + 1);
  }
  case Intrinsic::evm_call:
  case Intrinsic::evm_callcode: {
    assert((ArgIdx == 3 || ArgIdx == 5) &&
           "Invalid argument index for call/callcode");
    return GetMemLocation(ArgIdx + 1);
  }
  case Intrinsic::evm_delegatecall:
  case Intrinsic::evm_staticcall: {
    assert((ArgIdx == 2 || ArgIdx == 4) &&
           "Invalid argument index for delegatecall/staticcall");
    return GetMemLocation(ArgIdx + 1);
  }
  default:
    llvm_unreachable("Unexpected intrinsic for EVM/EVM target");
    break;
  }
}

ModRefInfo EVMAAResult::getModRefInfo(const CallBase *Call,
                                      const MemoryLocation &Loc,
                                      AAQueryInfo &AAQI) {
  const auto *II = dyn_cast<IntrinsicInst>(Call);
  if (!II)
    return AAResultBase::getModRefInfo(Call, Loc, AAQI);

  unsigned AS = Loc.Ptr->getType()->getPointerAddressSpace();
  switch (II->getIntrinsicID()) {
  case Intrinsic::evm_gas:
    // TODO: #904: Ideally, we would add IntrInaccessibleMemOnly attribute to
    // gas intrinsic, but benchmark numbers showed that it is not profitable
    // to do that for heap address space.
    if (AS == EVMAS::AS_STORAGE || AS == EVMAS::AS_TSTORAGE)
      return ModRefInfo::NoModRef;
    return ModRefInfo::ModRef;
  case Intrinsic::evm_return:
    // RETURN commits the current call frame's state, so any prior store to
    // (transient) storage is observable and must be kept alive. Reporting Ref
    // on those address spaces makes such stores appear read by the RETURN and
    // prevents DSE from eliminating them. REVERT is deliberately handled
    // differently (it falls through to the default AA handling and does not
    // reference storage): it discards all state changes, so stores to storage
    // preceding a REVERT are dead and may be eliminated.
    if (AS == EVMAS::AS_STORAGE || AS == EVMAS::AS_TSTORAGE)
      return ModRefInfo::Ref;
    break;
  case Intrinsic::evm_staticcall:
    // A static call can overwrite return-data buffer.
    if (AS == EVMAS::AS_RETURN_DATA)
      return ModRefInfo::Mod;
    if (AS == EVMAS::AS_STORAGE || AS == EVMAS::AS_TSTORAGE)
      return ModRefInfo::Ref;
    break;
  case Intrinsic::evm_create:
  case Intrinsic::evm_create2:
  case Intrinsic::evm_call:
  case Intrinsic::evm_callcode:
  case Intrinsic::evm_delegatecall:
    // These calls can overwrite the return-data buffer.
    if (AS == EVMAS::AS_RETURN_DATA)
      return ModRefInfo::Mod;
    if (AS == EVMAS::AS_STORAGE || AS == EVMAS::AS_TSTORAGE)
      return ModRefInfo::ModRef;
    break;
  default:
    return AAResultBase::getModRefInfo(Call, Loc, AAQI);
  }

  ModRefInfo Result = ModRefInfo::NoModRef;
  for (const auto &I : llvm::enumerate(Call->args())) {
    const Value *Arg = I.value();
    if (!Arg->getType()->isPointerTy())
      continue;
    unsigned ArgIdx = I.index();
    MemoryLocation ArgLoc = getMemLocForArgument(Call, ArgIdx);
    AliasResult ArgAlias = alias(ArgLoc, Loc, AAQI, Call);
    LLVM_DEBUG({
      // NOLINTNEXTLINE(clang-analyzer-core.NonNullParamChecker)
      dbgs() << "  " << ArgAlias << ":\t" << *ArgLoc.Ptr << ", " << *Loc.Ptr
             << "\n";
    });
    if (ArgAlias != AliasResult::NoAlias)
      Result |= getArgModRefInfo(Call, ArgIdx);
  }

  return Result;
}

EVMAAWrapperPass::EVMAAWrapperPass() : ImmutablePass(ID) {
  initializeEVMAAWrapperPassPass(*PassRegistry::getPassRegistry());
}

void EVMAAWrapperPass::getAnalysisUsage(AnalysisUsage &AU) const {
  AU.setPreservesAll();
}

bool EVMAAWrapperPass::doInitialization(Module &M) {
  Result = std::make_unique<EVMAAResult>(M.getDataLayout());
  return false;
}

EVMAAResult EVMAA::run(Function &F, AnalysisManager<Function> &AM) {
  return EVMAAResult(F.getParent()->getDataLayout());
}
