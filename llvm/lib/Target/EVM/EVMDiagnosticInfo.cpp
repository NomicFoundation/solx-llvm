//===-- EVMDiagnosticInfo.cpp - EVM diagnostics ---------------------------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// This file defines the diagnostics the EVM backend reports to the front end,
// and their C interface.
//
//===----------------------------------------------------------------------===//

#include "EVMDiagnosticInfo.h"
#include "llvm-c/EVMDiagnosticInfo.h"
#include "llvm/IR/DiagnosticPrinter.h"
#include "llvm/IR/LLVMContext.h"
#include "llvm/IR/Module.h"

using namespace llvm;

// DiagnosticKind lists only the diagnostics of LLVM itself, so a target takes
// the kinds of its own from the plugin range.
int DiagnosticInfoEVMSpillArea::getKindID() {
  static const int KindID = getNextAvailablePluginDiagnosticKind();
  return KindID;
}

void DiagnosticInfoEVMSpillArea::print(DiagnosticPrinter &DP) const {
  DP << "the spills of '" << M.getModuleIdentifier() << "' take " << Size
     << " bytes";
  if (getSeverity() == DS_Error)
    DP << ", but its memory-unsafe assembly leaves no memory for them";
}

LLVMBool LLVMGetEVMSpillAreaSize(LLVMDiagnosticInfoRef DI, uint64_t *Size) {
  const auto *SpillArea = dyn_cast<DiagnosticInfoEVMSpillArea>(unwrap(DI));
  if (!SpillArea)
    return false;

  *Size = SpillArea->getSize();
  return true;
}

namespace {
/// Passes only the spill area to the front end and leaves every other
/// diagnostic to the context, which exits on an error.
class EVMSpillAreaHandler final : public DiagnosticHandler {
  LLVMDiagnosticHandler Handler;

public:
  EVMSpillAreaHandler(LLVMDiagnosticHandler Handler, void *DiagnosticContext)
      : DiagnosticHandler(DiagnosticContext), Handler(Handler) {}

  bool handleDiagnostics(const DiagnosticInfo &DI) override {
    if (!isa<DiagnosticInfoEVMSpillArea>(DI))
      return false;

    Handler(wrap(&DI), DiagnosticContext);
    return true;
  }
};
} // end anonymous namespace

void LLVMContextSetEVMSpillAreaHandler(LLVMContextRef C,
                                       LLVMDiagnosticHandler Handler,
                                       void *DiagnosticContext) {
  unwrap(C)->setDiagnosticHandler(
      std::make_unique<EVMSpillAreaHandler>(Handler, DiagnosticContext));
}
