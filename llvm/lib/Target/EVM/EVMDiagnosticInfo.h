//===-- EVMDiagnosticInfo.h - EVM diagnostics -------------------*- C++ -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// This file declares the diagnostics the EVM backend reports to the front end.
//
//===----------------------------------------------------------------------===//

#ifndef LLVM_LIB_TARGET_EVM_EVMDIAGNOSTICINFO_H
#define LLVM_LIB_TARGET_EVM_EVMDIAGNOSTICINFO_H

#include "llvm/IR/DiagnosticInfo.h"

namespace llvm {

class Module;

/// The size of the spill area of an EVM module. A module without a memoryguard
/// has memory-unsafe assembly and no memory for the spill area, so for it the
/// diagnostic is an error.
class DiagnosticInfoEVMSpillArea : public DiagnosticInfo {
  const Module &M;
  uint64_t Size;

  static int getKindID();

public:
  DiagnosticInfoEVMSpillArea(const Module &M, uint64_t Size,
                             DiagnosticSeverity Severity)
      : DiagnosticInfo(getKindID(), Severity), M(M), Size(Size) {}

  uint64_t getSize() const { return Size; }

  void print(DiagnosticPrinter &DP) const override;

  static bool classof(const DiagnosticInfo *DI) {
    return DI->getKind() == getKindID();
  }
};

} // end namespace llvm

#endif // LLVM_LIB_TARGET_EVM_EVMDIAGNOSTICINFO_H
