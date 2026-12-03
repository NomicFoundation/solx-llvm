; RUN: opt -passes=aa-eval -aa-pipeline=evm-aa,basic-aa -print-all-alias-modref-info -disable-output < %s 2>&1 | FileCheck %s

target datalayout = "E-p:256:256-i256:256:256-S256-a:256:256"
target triple = "evm"

declare i256 @llvm.evm.memoryguard(i256 immarg)

; An access based on memoryguard(128) lies past the free memory pointer at 64.

; CHECK-LABEL: Function: past
; CHECK: NoAlias: i256 addrspace(1)* %fmp, i256 addrspace(1)* %heap
define void @past() {
  %start = call i256 @llvm.evm.memoryguard(i256 128)
  %add = add i256 %start, 32
  %heap = inttoptr i256 %add to ptr addrspace(1)
  %fmp = inttoptr i256 64 to ptr addrspace(1)
  store i256 1, ptr addrspace(1) %heap
  store i256 2, ptr addrspace(1) %fmp
  ret void
}

; A disjoint or adds its constant to memoryguard.

; CHECK-LABEL: Function: disjoint
; CHECK: NoAlias: i256 addrspace(1)* %fmp, i256 addrspace(1)* %heap
define void @disjoint() {
  %start = call i256 @llvm.evm.memoryguard(i256 128)
  %or = or disjoint i256 %start, 4
  %heap = inttoptr i256 %or to ptr addrspace(1)
  %fmp = inttoptr i256 64 to ptr addrspace(1)
  store i256 1, ptr addrspace(1) %heap
  store i256 2, ptr addrspace(1) %fmp
  ret void
}

; An add can have its constant first.

; CHECK-LABEL: Function: constant_first
; CHECK: NoAlias: i256 addrspace(1)* %fmp, i256 addrspace(1)* %heap
define void @constant_first() {
  %start = call i256 @llvm.evm.memoryguard(i256 128)
  %add = add i256 32, %start
  %heap = inttoptr i256 %add to ptr addrspace(1)
  %fmp = inttoptr i256 64 to ptr addrspace(1)
  store i256 1, ptr addrspace(1) %heap
  store i256 2, ptr addrspace(1) %fmp
  ret void
}

; Locations that start at the same address must alias, whatever their sizes.

; CHECK-LABEL: Function: same_start
; CHECK: MustAlias: i256 addrspace(1)* %inner, i512 addrspace(1)* %outer
define void @same_start() {
  %start = call i256 @llvm.evm.memoryguard(i256 128)
  %add = add i256 %start, 64
  %outer = inttoptr i256 %add to ptr addrspace(1)
  %inner = inttoptr i256 %add to ptr addrspace(1)
  store i512 1, ptr addrspace(1) %outer
  store i256 2, ptr addrspace(1) %inner
  ret void
}

; A location inside another one is at an offset from it.

; CHECK-LABEL: Function: nested
; CHECK: PartialAlias (off -32): i256 addrspace(1)* %inner, i512 addrspace(1)* %outer
define void @nested() {
  %start = call i256 @llvm.evm.memoryguard(i256 128)
  %add1 = add i256 %start, 64
  %add2 = add i256 %start, 96
  %outer = inttoptr i256 %add1 to ptr addrspace(1)
  %inner = inttoptr i256 %add2 to ptr addrspace(1)
  store i512 1, ptr addrspace(1) %outer
  store i256 2, ptr addrspace(1) %inner
  ret void
}

; Overlapping locations without one inside the other have no offset.

; CHECK-LABEL: Function: crossing
; CHECK: PartialAlias: i512 addrspace(1)* %first, i512 addrspace(1)* %second
define void @crossing() {
  %start = call i256 @llvm.evm.memoryguard(i256 128)
  %add1 = add i256 %start, 64
  %add2 = add i256 %start, 96
  %first = inttoptr i256 %add1 to ptr addrspace(1)
  %second = inttoptr i256 %add2 to ptr addrspace(1)
  store i512 1, ptr addrspace(1) %first
  store i512 2, ptr addrspace(1) %second
  ret void
}

; A negative offset reaches back to the free memory pointer.

; CHECK-LABEL: Function: before
; CHECK: MayAlias: i256 addrspace(1)* %fmp, i256 addrspace(1)* %heap
define void @before() {
  %start = call i256 @llvm.evm.memoryguard(i256 128)
  %sub = sub i256 %start, 64
  %heap = inttoptr i256 %sub to ptr addrspace(1)
  %fmp = inttoptr i256 64 to ptr addrspace(1)
  store i256 1, ptr addrspace(1) %heap
  store i256 2, ptr addrspace(1) %fmp
  ret void
}

; A constant access that ends past the memoryguard size may overlap.

; CHECK-LABEL: Function: overlap
; CHECK: MayAlias: i256 addrspace(1)* %fixed, i256 addrspace(1)* %heap
define void @overlap() {
  %start = call i256 @llvm.evm.memoryguard(i256 128)
  %heap = inttoptr i256 %start to ptr addrspace(1)
  %fixed = inttoptr i256 128 to ptr addrspace(1)
  store i256 1, ptr addrspace(1) %heap
  store i256 2, ptr addrspace(1) %fixed
  ret void
}

; Free memory pointers forwarded one allocation after another chain many adds
; to memoryguard.

; CHECK-LABEL: Function: chain
; CHECK: NoAlias: i256 addrspace(1)* %fmp, i256 addrspace(1)* %heap
define void @chain() {
  %start = call i256 @llvm.evm.memoryguard(i256 128)
  %add1 = add i256 %start, 32
  %add2 = add i256 %add1, 32
  %add3 = add i256 %add2, 32
  %add4 = add i256 %add3, 32
  %add5 = add i256 %add4, 32
  %add6 = add i256 %add5, 32
  %add7 = add i256 %add6, 32
  %heap = inttoptr i256 %add7 to ptr addrspace(1)
  %fmp = inttoptr i256 64 to ptr addrspace(1)
  store i256 1, ptr addrspace(1) %heap
  store i256 2, ptr addrspace(1) %fmp
  ret void
}

; A base without a known range may lie anywhere.

; CHECK-LABEL: Function: unknown
; CHECK: MayAlias: i256 addrspace(1)* %fmp, i256 addrspace(1)* %heap
define void @unknown(i256 %start) {
  %add = add i256 %start, 32
  %heap = inttoptr i256 %add to ptr addrspace(1)
  %fmp = inttoptr i256 64 to ptr addrspace(1)
  store i256 1, ptr addrspace(1) %heap
  store i256 2, ptr addrspace(1) %fmp
  ret void
}

; A storage key from a masked index plus 32 is never slot 0.

; CHECK-LABEL: Function: storage
; CHECK: NoAlias: i256 addrspace(5)* %key, i256 addrspace(5)* null
define void @storage(i256 %x) {
  %idx = and i256 %x, 255
  %add = add i256 %idx, 32
  %key = inttoptr i256 %add to ptr addrspace(5)
  store i256 1, ptr addrspace(5) null
  store i256 2, ptr addrspace(5) %key
  ret void
}

; inttoptr truncates an integer wider than the pointer, so (%x & 255) + 2^256 +
; 64 is address 64 when %x is zero.

; CHECK-LABEL: Function: wide
; CHECK: MayAlias: i256 addrspace(1)* %fmp, i256 addrspace(1)* %heap
define void @wide(i512 %x) {
  %low = and i512 %x, 255
  %add = add i512 %low, 115792089237316195423570985008687907853269984665640564039457584007913129640000
  %heap = inttoptr i512 %add to ptr addrspace(1)
  %fmp = inttoptr i512 64 to ptr addrspace(1)
  store i256 1, ptr addrspace(1) %heap
  store i256 2, ptr addrspace(1) %fmp
  ret void
}
