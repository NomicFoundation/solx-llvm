; RUN: opt -passes=instcombine -S < %s | FileCheck %s
; RUN: opt -passes=sccp -S < %s | FileCheck %s --check-prefix=SCCP

target datalayout = "E-p:256:256-i256:256:256-S256-a:256:256"
target triple = "evm-unknown-unknown"

declare i256 @llvm.evm.memoryguard(i256 immarg)

; memoryguard(128) lies in [128, 128 + 2^32).

; CHECK-LABEL: @below_bound(
; CHECK-NEXT: ret i1 true
; SCCP-LABEL: @below_bound(
; SCCP: ret i1 true
define i1 @below_bound() {
  %heap = call i256 @llvm.evm.memoryguard(i256 128)
  %cmp = icmp ult i256 %heap, 4294967424
  ret i1 %cmp
}

; A size past 2^32 bounds memoryguard just as well.

; CHECK-LABEL: @large_guard(
; CHECK-NEXT: ret i1 true
; SCCP-LABEL: @large_guard(
; SCCP: ret i1 true
define i1 @large_guard() {
  %heap = call i256 @llvm.evm.memoryguard(i256 8589934592)
  %cmp = icmp ult i256 %heap, 12884901888
  ret i1 %cmp
}

; CHECK-LABEL: @past_guard(
; CHECK-NEXT: ret i1 false
; SCCP-LABEL: @past_guard(
; SCCP: ret i1 false
define i1 @past_guard() {
  %heap = call i256 @llvm.evm.memoryguard(i256 128)
  %cmp = icmp ult i256 %heap, 128
  ret i1 %cmp
}

; CHECK-LABEL: @nonzero(
; CHECK-NEXT: ret i1 false
define i1 @nonzero() {
  %heap = call i256 @llvm.evm.memoryguard(i256 128)
  %cmp = icmp eq i256 %heap, 0
  ret i1 %cmp
}

; A size near 2^256 wraps with the spill area, so memoryguard may be zero.

; CHECK-LABEL: @nonzero_wrap(
; CHECK-NEXT: %heap = call i256 @llvm.evm.memoryguard(i256 -32)
; CHECK-NEXT: %cmp = icmp eq i256 %heap, 0
; CHECK-NEXT: ret i1 %cmp
define i1 @nonzero_wrap() {
  %heap = call i256 @llvm.evm.memoryguard(i256 -32)
  %cmp = icmp eq i256 %heap, 0
  ret i1 %cmp
}

; CHECK-LABEL: @nonzero_zero_size(
; CHECK-NEXT: %heap = call i256 @llvm.evm.memoryguard(i256 0)
; CHECK-NEXT: %cmp = icmp eq i256 %heap, 0
; CHECK-NEXT: ret i1 %cmp
define i1 @nonzero_zero_size() {
  %heap = call i256 @llvm.evm.memoryguard(i256 0)
  %cmp = icmp eq i256 %heap, 0
  ret i1 %cmp
}

; memoryguard(-2^32) ends at 2^256 without wrapping.

; CHECK-LABEL: @nonzero_last_size(
; CHECK-NEXT: ret i1 false
define i1 @nonzero_last_size() {
  %heap = call i256 @llvm.evm.memoryguard(i256 -4294967296)
  %cmp = icmp eq i256 %heap, 0
  ret i1 %cmp
}

; memoryguard(-2^32 + 32) wraps. A size past -2^32 with a low bit set never
; reaches zero, as the spill area keeps the low five bits.

; CHECK-LABEL: @nonzero_first_wrap(
; CHECK-NEXT: %heap = call i256 @llvm.evm.memoryguard(i256 -4294967264)
; CHECK-NEXT: %cmp = icmp eq i256 %heap, 0
; CHECK-NEXT: ret i1 %cmp
define i1 @nonzero_first_wrap() {
  %heap = call i256 @llvm.evm.memoryguard(i256 -4294967264)
  %cmp = icmp eq i256 %heap, 0
  ret i1 %cmp
}

; The spill area is a multiple of 32, so memoryguard keeps the low five bits of
; its size.

; CHECK-LABEL: @low_bits(
; CHECK-NEXT: ret i256 0
define i256 @low_bits() {
  %heap = call i256 @llvm.evm.memoryguard(i256 128)
  %low = and i256 %heap, 31
  ret i256 %low
}

; CHECK-LABEL: @low_bits_unaligned(
; CHECK-NEXT: ret i256 1
define i256 @low_bits_unaligned() {
  %heap = call i256 @llvm.evm.memoryguard(i256 129)
  %low = and i256 %heap, 31
  ret i256 %low
}
