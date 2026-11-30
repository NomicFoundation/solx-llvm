// RUN: mlir-opt %s --split-input-file --convert-sol-to-yul | FileCheck %s

#Contract = #sol<ContractKind Contract>
#Pure = #sol<StateMutability Pure>
module {
  sol.contract @C {
    // CHECK-LABEL: yul.func @keccak
    // CHECK:         ^bb0(%[[PTR:.*]]: i256):
    // CHECK:         %[[LEN:.*]] = yul.mload %[[PTR]]
    // CHECK:         %[[C32:.*]] = yul.constant 32
    // CHECK:         %[[DATA:.*]] = yul.add %[[PTR]], %[[C32]]
    // CHECK:         %[[H:.*]] = yul.keccak256 %[[DATA]], %[[LEN]]
    // CHECK:         yul.func_return %[[H]]
    sol.func @keccak(%arg0: !sol.string<Memory>) -> !sol.fixedbytes<32> attributes {state_mutability = #Pure} {
      %0 = "sol.keccak256"(%arg0) : (!sol.string<Memory>) -> !sol.fixedbytes<32>
      sol.return %0 : !sol.fixedbytes<32>
    }
  } {kind = #Contract, runtime}
}

// -----

#Contract = #sol<ContractKind Contract>
#View = #sol<StateMutability View>
module {
  sol.contract @C {
    // CHECK-LABEL: yul.func @__sol.abi_encode_tuple.packed.inplace.struct$_$_ui256_$_string$_Storage_$_$_$_Storage_$ : (i256, i256) -> i256
    // CHECK-NEXT:    ^bb0(%{{.*}}: i256, %[[DST:.*]]: i256):
    // CHECK:         %[[W:.*]] = yul.sload
    // CHECK:         yul.mstore %[[DST]], %[[W]]
    // CHECK:         %[[LEN:.*]] = yul.func_call @__sol.storage_string_length
    // CHECK:         yul.func_call @__sol.copy_string_bytes.storage.memory(%{{.*}}, %{{.*}}, %[[LEN]], %{{.*}})
    // CHECK-LABEL: yul.func @keccakStorage : () -> i256
    // CHECK:         %[[BUF:.*]] = yul.mload
    // CHECK:         %[[END:.*]] = yul.func_call @__sol.abi_encode_tuple.packed.inplace.struct$_$_ui256_$_string$_Storage_$_$_$_Storage_$(%{{.*}}, %[[BUF]])
    // CHECK:         %[[SIZE:.*]] = yul.sub %[[END]], %[[BUF]]
    // CHECK:         %[[H:.*]] = yul.keccak256 %[[BUF]], %[[SIZE]]
    // CHECK:         yul.func_return %[[H]]
    sol.state_var @s slot 0 offset 0 : !sol.struct<(ui256, !sol.string<Storage>), Storage>
    sol.func @keccakStorage() -> !sol.fixedbytes<32> attributes {state_mutability = #View} {
      %0 = sol.addr_of @s : !sol.struct<(ui256, !sol.string<Storage>), Storage>
      %1 = "sol.keccak256"(%0) : (!sol.struct<(ui256, !sol.string<Storage>), Storage>) -> !sol.fixedbytes<32>
      sol.return %1 : !sol.fixedbytes<32>
    }
  } {kind = #Contract, runtime}
}

// -----

#Contract = #sol<ContractKind Contract>
#Pure = #sol<StateMutability Pure>
module {
  sol.contract @C {
    // CHECK-LABEL: yul.func @__sol.abi_encode_tuple.packed.inplace.array$_dyn_ui8_$_CallData_$ : (!llvm.struct<(i256, i256)>, i256) -> i256
    // CHECK:         body {
    // CHECK:           %[[E:.*]] = yul.calldataload
    // CHECK:           %[[C:.*]] = yul.and %[[E]],
    // CHECK:           yul.mstore %{{.*}}, %[[C]]
    // CHECK-LABEL: yul.func @keccakCalldata : (!llvm.struct<(i256, i256)>) -> i256
    // CHECK:         %[[BUF:.*]] = yul.mload
    // CHECK:         %[[END:.*]] = yul.func_call @__sol.abi_encode_tuple.packed.inplace.array$_dyn_ui8_$_CallData_$(%{{.*}}, %[[BUF]])
    // CHECK:         %[[SIZE:.*]] = yul.sub %[[END]], %[[BUF]]
    // CHECK:         %[[H:.*]] = yul.keccak256 %[[BUF]], %[[SIZE]]
    // CHECK:         yul.func_return %[[H]]
    sol.func @keccakCalldata(%arg0: !sol.array<? x ui8, CallData>) -> !sol.fixedbytes<32> attributes {state_mutability = #Pure} {
      %0 = "sol.keccak256"(%arg0) : (!sol.array<? x ui8, CallData>) -> !sol.fixedbytes<32>
      sol.return %0 : !sol.fixedbytes<32>
    }
  } {kind = #Contract, runtime}
}

// -----

#Contract = #sol<ContractKind Contract>
#Pure = #sol<StateMutability Pure>
module {
  sol.contract @C {
    // CHECK-LABEL: yul.func @sha
    // CHECK-NEXT:    ^bb0(%[[PTR:.*]]: i256):
    // CHECK:         %[[ZERO:.*]] = yul.constant 0{{$}}
    // CHECK:         %[[OUTSZ:.*]] = yul.constant 32{{$}}
    // CHECK:         %[[LEN:.*]] = yul.mload %[[PTR]]
    // CHECK:         %[[DATA:.*]] = yul.add %[[PTR]], %{{.*}}
    // CHECK:         %[[C2:.*]] = yul.constant 2{{$}}
    // CHECK:         %[[OK:.*]] = yul.static_call %{{.*}}, %[[C2]], %[[DATA]], %[[LEN]], %[[ZERO]], %[[OUTSZ]]
    // CHECK:         yul.cmp eq, %[[OK]], %[[ZERO]]
    // CHECK:         yul.revert
    // CHECK:         %[[H:.*]] = yul.mload %[[ZERO]]
    // CHECK:         yul.func_return %[[H]]
    sol.func @sha(%arg0: !sol.string<Memory>) -> !sol.fixedbytes<32> attributes {state_mutability = #Pure} {
      %0 = "sol.sha256"(%arg0) : (!sol.string<Memory>) -> !sol.fixedbytes<32>
      sol.return %0 : !sol.fixedbytes<32>
    }
  } {kind = #Contract, runtime}
}

// -----

#Contract = #sol<ContractKind Contract>
#Pure = #sol<StateMutability Pure>
module {
  sol.contract @C {
    // The 20-byte result is right-aligned in the output word.
    // CHECK-LABEL: yul.func @rip
    // CHECK-NEXT:    ^bb0(%[[PTR:.*]]: i256):
    // CHECK:         %[[ZERO:.*]] = yul.constant 0{{$}}
    // CHECK:         %[[OUTSZ:.*]] = yul.constant 32{{$}}
    // CHECK:         %[[LEN:.*]] = yul.mload %[[PTR]]
    // CHECK:         %[[DATA:.*]] = yul.add %[[PTR]], %{{.*}}
    // CHECK:         %[[C3:.*]] = yul.constant 3{{$}}
    // CHECK:         yul.static_call %{{.*}}, %[[C3]], %[[DATA]], %[[LEN]], %[[ZERO]], %[[OUTSZ]]
    // CHECK:         yul.revert
    // CHECK:         %[[W:.*]] = yul.mload %[[ZERO]]
    // CHECK:         %[[C96:.*]] = yul.constant 96
    // CHECK:         %[[H:.*]] = yul.shl %[[C96]], %[[W]]
    // CHECK:         yul.func_return %[[H]]
    sol.func @rip(%arg0: !sol.string<Memory>) -> !sol.fixedbytes<20> attributes {state_mutability = #Pure} {
      %0 = "sol.ripemd160"(%arg0) : (!sol.string<Memory>) -> !sol.fixedbytes<20>
      sol.return %0 : !sol.fixedbytes<20>
    }
  } {kind = #Contract, runtime}
}

// -----

#Contract = #sol<ContractKind Contract>
#Pure = #sol<StateMutability Pure>
module {
  sol.contract @C {
    // The four inputs are encoded by the tuple helper, with v cleaned to a
    // byte. The output word is cleared before the call: a failed recovery
    // writes nothing, and must read back as address(0).
    // CHECK-LABEL: yul.func @__sol.abi_encode_tuple.padded.tail.fixedbytes$_32_$.ui8.fixedbytes$_32_$.fixedbytes$_32_$ : (i256, i256, i256, i256, i256) -> i256
    // CHECK-NEXT:    ^bb0(%[[HASH:.*]]: i256, %[[V:.*]]: i256, %[[R:.*]]: i256, %[[S:.*]]: i256, %[[IN:.*]]: i256):
    // CHECK:         yul.mstore %[[IN]], %[[HASH]]
    // CHECK:         %[[C255:.*]] = yul.constant 255
    // CHECK:         %[[VC:.*]] = yul.and %[[V]], %[[C255]]
    // CHECK:         yul.mstore %{{.*}}, %[[VC]]
    // CHECK:         yul.mstore %{{.*}}, %[[R]]
    // CHECK:         yul.mstore %{{.*}}, %[[S]]
    // CHECK-LABEL: yul.func @recover
    // CHECK-NEXT:    ^bb0(%[[HASH:.*]]: i256, %[[V:.*]]: i256, %[[R:.*]]: i256, %[[S:.*]]: i256):
    // CHECK:         %[[ZERO:.*]] = yul.constant 0{{$}}
    // CHECK:         %[[OUTSZ:.*]] = yul.constant 32{{$}}
    // CHECK:         %[[IN:.*]] = yul.mload
    // CHECK:         %[[INSZ:.*]] = yul.constant 128{{$}}
    // CHECK:         yul.func_call @__sol.abi_encode_tuple.padded.tail.fixedbytes$_32_$.ui8.fixedbytes$_32_$.fixedbytes$_32_$(%[[HASH]], %[[V]], %[[R]], %[[S]], %[[IN]])
    // CHECK-NOT:     yul.mstore %c64_i256
    // CHECK:         yul.mstore %[[ZERO]], %[[ZERO]]
    // CHECK:         %[[C1:.*]] = yul.constant 1{{$}}
    // CHECK:         %[[OK:.*]] = yul.static_call %{{.*}}, %[[C1]], %[[IN]], %[[INSZ]], %[[ZERO]], %[[OUTSZ]]
    // CHECK:         yul.cmp eq, %[[OK]], %[[ZERO]]
    // CHECK:         yul.revert
    // CHECK:         %[[A:.*]] = yul.mload %[[ZERO]]
    // CHECK:         yul.func_return %[[A]]
    sol.func @recover(%arg0: !sol.fixedbytes<32>, %arg1: ui8, %arg2: !sol.fixedbytes<32>, %arg3: !sol.fixedbytes<32>) -> !sol.address attributes {state_mutability = #Pure} {
      %0 = "sol.ecrecover"(%arg0, %arg1, %arg2, %arg3) : (!sol.fixedbytes<32>, ui8, !sol.fixedbytes<32>, !sol.fixedbytes<32>) -> !sol.address
      sol.return %0 : !sol.address
    }
  } {kind = #Contract, runtime}
}

// -----

#Contract = #sol<ContractKind Contract>
#Pure = #sol<StateMutability Pure>
module {
  sol.contract @C {
    // The outer hash reads the decremented inner hash from scratch space.
    // CHECK-LABEL: yul.func @erc7201
    // CHECK-NEXT:    ^bb0(%[[PTR:.*]]: i256):
    // CHECK:         %[[LEN:.*]] = yul.mload %[[PTR]]
    // CHECK:         %[[DATA:.*]] = yul.add %[[PTR]], %{{.*}}
    // CHECK:         %[[INNER:.*]] = yul.keccak256 %[[DATA]], %[[LEN]]
    // CHECK:         %[[ONE:.*]] = yul.constant 1{{$}}
    // CHECK:         %[[DEC:.*]] = yul.sub %[[INNER]], %[[ONE]]
    // CHECK:         %[[ZERO:.*]] = yul.constant 0{{$}}
    // CHECK:         yul.mstore %[[ZERO]], %[[DEC]]
    // CHECK:         %[[C32:.*]] = yul.constant 32{{$}}
    // CHECK:         %[[OUTER:.*]] = yul.keccak256 %[[ZERO]], %[[C32]]
    // CHECK:         %[[LOW:.*]] = yul.constant 255{{$}}
    // CHECK:         %[[MASK:.*]] = yul.not %[[LOW]]
    // CHECK:         %[[SLOT:.*]] = yul.and %[[OUTER]], %[[MASK]]
    // CHECK:         yul.func_return %[[SLOT]]
    sol.func @erc7201(%arg0: !sol.string<Memory>) -> ui256 attributes {state_mutability = #Pure} {
      %0 = "sol.erc7201"(%arg0) : (!sol.string<Memory>) -> ui256
      sol.return %0 : ui256
    }
  } {kind = #Contract, runtime}
}
