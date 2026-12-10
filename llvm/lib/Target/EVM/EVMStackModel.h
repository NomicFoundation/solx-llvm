//===------------- EVMStackModel.h - Stack Model ----------------*- C++ -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// This file defines a representation used by the backwards propagation
// stackification algorithm. It consists of 'StackSlot' and 'Stack' entities.
// New stack representation is derived from Machine IR as following:
// MachineOperand -> StackSlot
// MI's defs/uses -> Stack (array of StackSlot)
//
//===----------------------------------------------------------------------===//

#ifndef LLVM_LIB_TARGET_EVM_EVMSTACKMODEL_H
#define LLVM_LIB_TARGET_EVM_EVMSTACKMODEL_H

#include "MCTargetDesc/EVMMCTargetDesc.h"
#include "llvm/ADT/DenseMap.h"
#include "llvm/ADT/STLExtras.h"
#include "llvm/ADT/SmallPtrSet.h"
#include "llvm/ADT/SmallSet.h"
#include "llvm/ADT/SmallVector.h"
#include "llvm/CodeGen/LiveIntervals.h"
#include "llvm/CodeGen/TargetInstrInfo.h"

namespace llvm {

class MachineFunction;
class MachineBasicBlock;
class MCSymbol;

class StackSlot {
public:
  enum SlotKind : uint8_t {
    SK_Literal,
    SK_Register,
    SK_Symbol,
    SK_HeapConst,
    SK_CallerReturn,
    SK_CalleeReturn,
    SK_CalleeSaved,
    SK_Unused,
    SK_Unknown
  };

private:
  const SlotKind KindID;

protected:
  explicit StackSlot(SlotKind KindID) : KindID(KindID) {}

public:
  virtual ~StackSlot() = default;

  unsigned getSlotKind() const { return KindID; }

  // 'isRematerializable()' returns true, if a slot always has a known value
  // at compile time and therefore can safely be removed from the stack at any
  // time and then regenerated later.
  virtual bool isRematerializable() const = 0;
  virtual std::string toString() const = 0;
};

/// A slot containing a literal value.
class LiteralSlot final : public StackSlot {
  APInt Value;

public:
  explicit LiteralSlot(const APInt &V) : StackSlot(SK_Literal), Value(V) {}
  const APInt &getValue() const { return Value; }

  bool isRematerializable() const override { return true; }
  std::string toString() const override {
    SmallString<64> S;
    Value.toStringSigned(S);
    return std::string(S.str());
  }
  static bool classof(const StackSlot *S) {
    return S->getSlotKind() == SK_Literal;
  }
};

/// A slot containing a register def.
class RegisterSlot final : public StackSlot {
  Register Reg;
  bool IsSpill = false;

public:
  explicit RegisterSlot(const Register &R) : StackSlot(SK_Register), Reg(R) {}
  const Register &getReg() const { return Reg; }

  void setIsSpill(bool Spill = true) { IsSpill = Spill; }
  bool isSpill() const { return IsSpill; }

  bool isRematerializable() const override { return false; }
  std::string toString() const override {
    SmallString<64> S;
    raw_svector_ostream OS(S);
    if (IsSpill)
      OS << "Spill[";
    OS << printReg(Reg, nullptr, 0, nullptr);
    if (IsSpill)
      OS << ']';
    return std::string(S.str());
  }
  static bool classof(const StackSlot *S) {
    return S->getSlotKind() == SK_Register;
  }
};

/// A slot containing a MCSymbol.
class SymbolSlot final : public StackSlot {
  MCSymbol *Symbol;
  const MachineInstr *MI = nullptr;

public:
  SymbolSlot(MCSymbol *S, const MachineInstr *MI)
      : StackSlot(SK_Symbol), Symbol(S), MI(MI) {}
  const MachineInstr *getMachineInstr() const { return MI; }
  MCSymbol *getSymbol() const { return Symbol; }

  bool isRematerializable() const override { return true; }
  std::string toString() const override;

  static bool classof(const StackSlot *S) {
    return S->getSlotKind() == SK_Symbol;
  }
};

/// A slot containing HEAP_CONST fixed, factor, which EVMFinalizeStackFrames
/// resolves to a constant.
class HeapConstSlot final : public StackSlot {
  APInt Fixed;
  APInt Factor;

public:
  HeapConstSlot(const APInt &Fixed, const APInt &Factor)
      : StackSlot(SK_HeapConst), Fixed(Fixed), Factor(Factor) {}
  const APInt &getFixed() const { return Fixed; }
  const APInt &getFactor() const { return Factor; }

  bool isRematerializable() const override { return true; }
  std::string toString() const override {
    SmallString<64> FixedStr, FactorStr;
    Fixed.toStringSigned(FixedStr);
    Factor.toStringSigned(FactorStr);
    return "heap_const(" + std::string(FixedStr.str()) + ", " +
           std::string(FactorStr.str()) + ")";
  }
  static bool classof(const StackSlot *S) {
    return S->getSlotKind() == SK_HeapConst;
  }
};

/// The label pushed as the return address seen from the caller.
class CallerReturnSlot final : public StackSlot {
  const MachineInstr *Call = nullptr;

public:
  explicit CallerReturnSlot(const MachineInstr *Call)
      : StackSlot(SK_CallerReturn), Call(Call) {}
  const MachineInstr *getCall() const { return Call; }

  bool isRematerializable() const override { return true; }
  std::string toString() const override;

  static bool classof(const StackSlot *S) {
    return S->getSlotKind() == SK_CallerReturn;
  }
};

/// The label pushed as the return address seen from the callee.
class CalleeReturnSlot final : public StackSlot {
  const MachineFunction *MF = nullptr;

public:
  explicit CalleeReturnSlot(const MachineFunction *MF)
      : StackSlot(SK_CalleeReturn), MF(MF) {}
  const MachineFunction *getMachineFunction() { return MF; }

  bool isRematerializable() const override { return false; }
  std::string toString() const override { return "RET"; }

  static bool classof(const StackSlot *S) {
    return S->getSlotKind() == SK_CalleeReturn;
  }
};

/// The previous contents of a spill slot of a recursive function.
/// The slot is not rematerializable. Once the spill slot has been
/// overwritten, the saved word exists only on the stack.
class CalleeSavedSlot final : public StackSlot {
  Register SpilledReg;

public:
  explicit CalleeSavedSlot(const Register &R)
      : StackSlot(SK_CalleeSaved), SpilledReg(R) {}
  const Register &getReg() const { return SpilledReg; }

  bool isRematerializable() const override { return false; }
  std::string toString() const override {
    SmallString<64> S;
    raw_svector_ostream OS(S);
    OS << "Saved[" << printReg(SpilledReg, nullptr, 0, nullptr) << ']';
    return std::string(S.str());
  }
  static bool classof(const StackSlot *S) {
    return S->getSlotKind() == SK_CalleeSaved;
  }
};

/// A slot containing an arbitrary value that is always eventually popped and
/// never used. Used to maintain stack balance on control flow joins.
class UnusedSlot final : public StackSlot {
public:
  UnusedSlot() : StackSlot(SK_Unused) {}

  bool isRematerializable() const override { return true; }
  std::string toString() const override { return "Unused"; }

  static bool classof(const StackSlot *S) {
    return S->getSlotKind() == SK_Unused;
  }
};

class UnknownSlot final : public StackSlot {
  size_t Index = 0;

public:
  explicit UnknownSlot(size_t Index) : StackSlot(SK_Unknown), Index(Index) {}

  size_t getIndex() const { return Index; }
  bool isRematerializable() const override { return true; }
  std::string toString() const override {
    return "UNKNOWN(" + std::to_string(Index) + ")";
  }

  static bool classof(const StackSlot *S) {
    return S->getSlotKind() == SK_Unknown;
  }
};

/// The stack top is the last element of the vector.
class Stack : public SmallVector<const StackSlot *> {
public:
  explicit Stack(const StackSlot **Start, const StackSlot **End)
      : SmallVector(Start, End) {}
  explicit Stack(size_t Size, const StackSlot *Value)
      : SmallVector(Size, Value) {}
  explicit Stack(SmallVector<const StackSlot *> &&Slots)
      : SmallVector(std::move(Slots)) {}
  // TODO: should it be explicit? If yes, fix all build errors.
  Stack(const SmallVector<const StackSlot *> &Slots) : SmallVector(Slots) {}
  Stack() = default;

  std::string toString() const {
    std::string Result("[ ");
    for (const auto *It : *this)
      Result += It->toString() + ' ';
    Result += ']';
    return Result;
  }
};

bool isPushOrDupLikeMI(const MachineInstr &MI);
bool isLinkerPseudoMI(const MachineInstr &MI);
bool isNoReturnCallMI(const MachineInstr &MI);

/// Returns true if the \p Slot is a spill register slot.
inline bool isSpillReg(const StackSlot *Slot) {
  const auto *RegSlot = dyn_cast<RegisterSlot>(Slot);
  return RegSlot && RegSlot->isSpill();
}

class EVMStackModel {
  MachineFunction &MF;
  const LiveIntervals &LIS;
  unsigned StackDepthLimit;
  // The function carries the "evm-recursive" attribute.
  const bool IsRecursive;
  // The function has an internal return.
  bool HasReturnBlock;
  // The function parameters, collected once from the ARGUMENT instructions.
  Stack FunctionParameters;

  // Storage for stack slots.
  mutable DenseMap<APInt, std::unique_ptr<LiteralSlot>> LiteralStorage;
  mutable DenseMap<Register, std::unique_ptr<RegisterSlot>> RegStorage;
  mutable DenseMap<std::pair<MCSymbol *, const MachineInstr *>,
                   std::unique_ptr<SymbolSlot>>
      SymbolStorage;
  mutable DenseMap<std::pair<APInt, APInt>, std::unique_ptr<HeapConstSlot>>
      HeapConstStorage;
  mutable DenseMap<const MachineInstr *, std::unique_ptr<CallerReturnSlot>>
      CallerReturnStorage;

  // There should be a single CalleeReturnSlot for the MF.
  mutable std::unique_ptr<CalleeReturnSlot> TheCalleeReturnSlot;

  mutable DenseMap<Register, std::unique_ptr<CalleeSavedSlot>>
      CalleeSavedStorage;
  // Callee-saved words for the spill slots in creation order.
  mutable SmallVector<const CalleeSavedSlot *, 8> CalleeSavedSlots;
  // Calls to recursive functions, collected in processMI.
  SmallPtrSet<const MachineInstr *, 4> RecursiveCalls;
  // Calls that may re-enter this function, i.e. calls into the same call
  // graph cycle. A subset of RecursiveCalls, collected in processMI.
  SmallPtrSet<const MachineInstr *, 4> ReentrantCalls;

  using MBBStackMap = DenseMap<const MachineBasicBlock *, Stack>;
  using InstStackMap = DenseMap<const MachineInstr *, Stack>;

  // Map MBB to its entry and exit stacks.
  MBBStackMap MBBEntryStackMap;
  // Note: For branches ending with a conditional jump, the exit stack
  // retains the jump condition slot, even though the jump consumes it.
  MBBStackMap MBBExitStackMap;

  // Map an MI to its entry stack.
  InstStackMap InstEntryStackMap;

  // Map an MI to its input slots.
  DenseMap<const MachineInstr *, Stack> MIInputMap;

  // Mutable getters for EVMStackSolver to manage the maps.
  MBBStackMap &getMBBEntryMap() { return MBBEntryStackMap; }
  MBBStackMap &getMBBExitMap() { return MBBExitStackMap; }
  InstStackMap &getInstEntryMap() { return InstEntryStackMap; }
  friend class EVMStackSolver;

public:
  EVMStackModel(MachineFunction &MF, const LiveIntervals &LIS,
                unsigned StackDepthLimit);
  const Stack &getFunctionParameters() const { return FunctionParameters; }
  /// The stack at function entry as the caller leaves it: the deploy
  /// address register, if the function starts with PUSHDEPLOYADDRESS, the
  /// return address, if the function returns, and the parameters with the
  /// first one on top. The solver derives the entry MBB's layout from it.
  Stack getFunctionEntryStack() const;
  Stack getReturnArguments(const MachineInstr &MI) const;

  const Stack &getMIInput(const MachineInstr &MI) const {
    return MIInputMap.at(&MI);
  }
  Stack getSlotsForInstructionDefs(const MachineInstr *MI) const {
    Stack Defs;
    for (const auto &MO : MI->defs())
      Defs.push_back(getRegisterSlot(MO.getReg()));
    return Defs;
  }

  // Mark the registers as spilled. For a recursive function with internal
  // returns, also create the callee-saved slot of each new spill.
  void addSpillRegs(const SmallSet<Register, 4> &SpillRegs) const;

  bool isRecursive() const { return IsRecursive; }

  // Return true if the spill slots of this function must be callee-saved.
  // Spill slots have fixed memory addresses, so every activation of a
  // recursive function reuses them. Without an internal return nothing can
  // observe the slot contents after this function, because all exits abort
  // the external call frame. In that case no saving is needed.
  bool spillsNeedCalleeSave() const { return IsRecursive && HasReturnBlock; }

  // The callee-saved words of this function's spill slots, in creation
  // order.
  ArrayRef<const CalleeSavedSlot *> getCalleeSavedSlots() const {
    return CalleeSavedSlots;
  }

  // Return true if \p Reg is live across a call that may re-enter this
  // function.
  bool crossesReentrantCall(const Register &Reg) const;

  // Return true if \p MI is a call to a recursive function.
  bool isCallToRecursiveFunction(const MachineInstr &MI) const {
    return RecursiveCalls.contains(&MI);
  }

  // Return true if a callee-saved slot exists for the spill slot of \p R.
  bool hasCalleeSavedSlot(const Register &R) const {
    return CalleeSavedStorage.contains(R);
  }

  /// Get or create the callee-saved slot for the spill slot of \p R.
  const CalleeSavedSlot *getCalleeSavedSlot(const Register &R) const {
    if (!CalleeSavedStorage.contains(R)) {
      CalleeSavedStorage[R] = std::make_unique<CalleeSavedSlot>(R);
      CalleeSavedSlots.push_back(CalleeSavedStorage[R].get());
    }
    return CalleeSavedStorage[R].get();
  }

  // Get or create a requested stack slot.
  StackSlot *getStackSlot(const MachineOperand &MO) const;
  LiteralSlot *getLiteralSlot(const APInt &V) const {
    if (!LiteralStorage.contains(V))
      LiteralStorage[V] = std::make_unique<LiteralSlot>(V);
    return LiteralStorage[V].get();
  }
  RegisterSlot *getRegisterSlot(const Register &R) const {
    if (!RegStorage.contains(R))
      RegStorage[R] = std::make_unique<RegisterSlot>(R);
    return RegStorage[R].get();
  }
  SymbolSlot *getSymbolSlot(MCSymbol *S, const MachineInstr *MI) const {
    auto Key = std::make_pair(S, MI);
    if (!SymbolStorage.contains(Key))
      SymbolStorage[Key] = std::make_unique<SymbolSlot>(S, MI);
    return SymbolStorage[Key].get();
  }
  HeapConstSlot *getHeapConstSlot(const APInt &Fixed,
                                  const APInt &Factor) const {
    auto Key = std::make_pair(Fixed, Factor);
    if (!HeapConstStorage.contains(Key))
      HeapConstStorage[Key] = std::make_unique<HeapConstSlot>(Fixed, Factor);
    return HeapConstStorage[Key].get();
  }
  CallerReturnSlot *getCallerReturnSlot(const MachineInstr *Call) const {
    if (!CallerReturnStorage.contains(Call))
      CallerReturnStorage[Call] = std::make_unique<CallerReturnSlot>(Call);
    return CallerReturnStorage[Call].get();
  }
  CalleeReturnSlot *getCalleeReturnSlot(const MachineFunction *MF) const {
    if (!TheCalleeReturnSlot)
      TheCalleeReturnSlot = std::make_unique<CalleeReturnSlot>(MF);
    assert(MF == TheCalleeReturnSlot->getMachineFunction());
    return TheCalleeReturnSlot.get();
  }
  // Unused is always the same slot.
  static UnusedSlot *getUnusedSlot() {
    static UnusedSlot TheUnusedSlot;
    return &TheUnusedSlot;
  }

  const Stack &getMBBEntryStack(const MachineBasicBlock *MBB) const {
    return MBBEntryStackMap.at(MBB);
  }
  const Stack &getMBBExitStack(const MachineBasicBlock *MBB) const {
    return MBBExitStackMap.at(MBB);
  }
  const Stack &getInstEntryStack(const MachineInstr *MI) const {
    return InstEntryStackMap.at(MI);
  }

  unsigned stackDepthLimit() const { return StackDepthLimit; }

private:
  Stack getSlotsForInstructionUses(const MachineInstr &MI) const;
  void processMI(const MachineInstr &MI);

public:
  bool skipMI(const MachineInstr &MI) const {
    if (MI.isDebugInstr())
      return true;

    auto Opc = MI.getOpcode();
    // If the virtual register has the only definition, ignore this instruction,
    // as we create literal slots from the immediate value at the register uses.
    if ((Opc == EVM::CONST_I256 || Opc == EVM::HEAP_CONST) &&
        LIS.getInterval(MI.getOperand(0).getReg()).containsOneValue())
      return true;
    return Opc == EVM::ARGUMENT || Opc == EVM::RET || Opc == EVM::JUMP ||
           Opc == EVM::JUMPI || Opc == EVM::PUSHDEPLOYADDRESS ||
           Opc == EVM::JUMP_UNLESS;
  }
  auto instructionsToProcess(const MachineBasicBlock *MBB) const {
    return make_filter_range(
        MBB->instrs(), [this](const MachineInstr &MI) { return !skipMI(MI); });
  }
  auto reverseInstructionsToProcess(const MachineBasicBlock *MBB) const {
    return make_filter_range(
        make_range(MBB->rbegin(), MBB->rend()),
        [this](const MachineInstr &MI) { return !skipMI(MI); });
  }
};
} // namespace llvm

#endif // LLVM_LIB_TARGET_EVM_EVMSTACKMODEL_H
