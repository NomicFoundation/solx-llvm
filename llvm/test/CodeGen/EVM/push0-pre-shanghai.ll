; RUN: llc < %s | FileCheck %s --check-prefix=ISTANBUL
; RUN: llc -mattr=+london < %s | FileCheck %s --check-prefix=ISTANBUL
; RUN: llc -mattr=+shanghai < %s | FileCheck %s --check-prefix=SHANGHAI

; Pre-Shanghai targets have no PUSH0, so a zero constant assembles as
; PUSH1 0x00.

target datalayout = "E-p:256:256-i256:256:256-S256-a:256:256"
target triple = "evm"

define i256 @zero() nounwind {
; ISTANBUL-LABEL: zero:
; ISTANBUL: PUSH1 0x0
; ISTANBUL-NOT: PUSH0
; SHANGHAI-LABEL: zero:
; SHANGHAI: PUSH0
  ret i256 0
}
