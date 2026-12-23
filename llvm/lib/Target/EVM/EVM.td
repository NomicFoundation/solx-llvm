//===---- EVM.td - Describe the EVM Target Machine -----*- tablegen -*-----===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// This is the top level entry point for the EVM target.
//
//===----------------------------------------------------------------------===//

//===----------------------------------------------------------------------===//
// Target-independent interfaces
//===----------------------------------------------------------------------===//

include "llvm/Target/Target.td"

//===----------------------------------------------------------------------===//
// EVM Versions
//===----------------------------------------------------------------------===//

// One feature per version that changed the non-EOF instruction set. Istanbul,
// Berlin and Paris share the floor instruction set (PREVRANDAO is DIFFICULTY's
// opcode renamed), and Prague adds no non-EOF opcode over Cancun, so neither
// needs a feature.
def FeatureLondon : SubtargetFeature<"london", "Version", "EVMVersion::London",
                                     "London release">;
def FeatureShanghai
    : SubtargetFeature<"shanghai", "Version", "EVMVersion::Shanghai",
                       "Shanghai release">;
def FeatureCancun : SubtargetFeature<"cancun", "Version", "EVMVersion::Cancun",
                                     "Cancun release">;
def FeatureOsaka : SubtargetFeature<"osaka", "Version", "EVMVersion::Osaka",
                                    "Osaka release">;

def HasBaseFee : Predicate<"Subtarget->hasBaseFee()">;
def HasPush0 : Predicate<"Subtarget->hasPush0()">;
def HasMcopy : Predicate<"Subtarget->hasMcopy()">;
def HasTransientStorage : Predicate<"Subtarget->hasTransientStorage()">;
def HasBlobHash : Predicate<"Subtarget->hasBlobHash()">;
def HasBlobBaseFee : Predicate<"Subtarget->hasBlobBaseFee()">;
def HasCLZ : Predicate<"Subtarget->hasCLZ()">;

//===----------------------------------------------------------------------===//
// Register File Description
//===----------------------------------------------------------------------===//

include "EVMRegisterInfo.td"


//===----------------------------------------------------------------------===//
// Instruction Descriptions
//===----------------------------------------------------------------------===//

include "EVMInstrInfo.td"

def EVMInstrInfo : InstrInfo;


//===----------------------------------------------------------------------===//
// Assembly Printers
//===----------------------------------------------------------------------===//

def EVMAsmWriter : AsmWriter {
  string AsmWriterClassName = "InstPrinter";
}


def : ProcessorModel<"evm", NoSchedModel, []>;

//===----------------------------------------------------------------------===//
// Target Declaration
//===----------------------------------------------------------------------===//

def EVM : Target {
  let InstructionSet = EVMInstrInfo;
  let AssemblyWriters = [EVMAsmWriter];
}
