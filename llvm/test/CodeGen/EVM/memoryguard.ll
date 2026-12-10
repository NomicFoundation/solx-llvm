; RUN: llc -O3 < %s | FileCheck %s --implicit-check-not=ADD

target datalayout = "E-p:256:256-i256:256:256-S256-a:256:256"
target triple = "evm-unknown-unknown"

declare i256 @llvm.evm.memoryguard(i256 immarg)
declare void @llvm.evm.return(ptr addrspace(1), i256)

; Nothing spills, so memoryguard is its size. Each block pushes memoryguard with
; the constant added to it.

; CHECK-LABEL: init:
; CHECK-DAG: PUSH1 0x80
; CHECK-DAG: PUSH1 0xA0
; CHECK-DAG: PUSH1 0xC0
define void @init(i1 %cond) {
  %heap = call i256 @llvm.evm.memoryguard(i256 128)
  store i256 %heap, ptr addrspace(1) inttoptr (i256 64 to ptr addrspace(1))
  br i1 %cond, label %first, label %second

first:
  %first.addr = add i256 %heap, 32
  %first.ptr = inttoptr i256 %first.addr to ptr addrspace(1)
  call void @llvm.evm.return(ptr addrspace(1) %first.ptr, i256 32)
  unreachable

second:
  %second.addr = add i256 %heap, 64
  %second.ptr = inttoptr i256 %second.addr to ptr addrspace(1)
  call void @llvm.evm.return(ptr addrspace(1) %second.ptr, i256 64)
  unreachable
}

; CodeGenPrepare sinks the address into the block that stores to it, and
; memoryguard folds there too.

; CHECK-LABEL: sunk:
; CHECK: PUSH1 0xA0
define void @sunk(i1 %cond) {
  %heap = call i256 @llvm.evm.memoryguard(i256 128)
  %addr = add i256 %heap, 32
  %ptr = inttoptr i256 %addr to ptr addrspace(1)
  br i1 %cond, label %use, label %done

use:
  store i256 1, ptr addrspace(1) %ptr
  br label %done

done:
  ret void
}

; An add of memoryguard reaches another block, and the add there folds into it
; too.

; CHECK-LABEL: chain:
; CHECK: PUSH1 0xC0
define void @chain(i1 %cond) {
  %heap = call i256 @llvm.evm.memoryguard(i256 128)
  %first = add i256 %heap, 32
  br i1 %cond, label %use, label %done

use:
  %second = add i256 %first, 32
  store i256 %second, ptr addrspace(1) inttoptr (i256 64 to ptr addrspace(1))
  br label %done

done:
  ret void
}

; A constant joined to memoryguard by a disjoint or folds into it as an added
; one does.

; CHECK-LABEL: disjoint:
; CHECK-NOT: {{[[:space:]]OR$}}
; CHECK: PUSH1 0x84
; CHECK-NOT: {{[[:space:]]OR$}}
define void @disjoint() {
  %heap = call i256 @llvm.evm.memoryguard(i256 128)
  %addr = or disjoint i256 %heap, 4
  %ptr = inttoptr i256 %addr to ptr addrspace(1)
  call void @llvm.evm.return(ptr addrspace(1) %ptr, i256 32)
  unreachable
}

!llvm.module.flags = !{!0}
!0 = !{i32 1, !"evm-memoryguard-size", i256 128}
