// RUN: mlir-opt %s --split-input-file --convert-sol-to-yul | FileCheck %s

#NonPayable = #sol<StateMutability NonPayable>
module attributes {sol.evm_version = #sol<EvmVersion Cancun>} {
  sol.contract @C {
    // revert E(a) goes through the error's helper, which stores the selector
    // and ABI-encodes the argument after it. The helper never returns, so its
    // call ends the caller's block.
    // CHECK-LABEL:     yul.func @__sol.revert.002ff067.ui256 : (i256) -> () {
    // CHECK:           ^bb0(%[[A:.*]]: i256):
    // CHECK:             %[[P:.*]] = yul.mload %c64_i256
    // CHECK:             yul.mstore %[[P]], %c84701008042320515315298174644417619374439393932350505483920050946320629760_i256
    // CHECK:             %[[OFF:.*]] = yul.add %[[P]], %c4_i256
    // CHECK:             yul.func_call @__sol.abi_encode_tuple.padded.tail.ui256(%[[A]], %[[OFF]])
    // CHECK:             yul.revert %[[P]], %{{.*}}
    // CHECK-NEXT:      }

    // CHECK-LABEL:     yul.func @revert_custom : (i256) -> () {
    // CHECK:           ^bb0(%[[A:.*]]: i256):
    // CHECK-NEXT:        yul.func_call @__sol.revert.002ff067.ui256(%[[A]]) : (i256) -> ()
    // CHECK-NEXT:        yul.unreachable
    // CHECK-NEXT:      }
    sol.func @revert_custom(%a: ui256) attributes {state_mutability = #NonPayable} {
      sol.revert "E(uint256)"(%a : ui256) {call}
    }
  } {kind = #sol<ContractKind Contract>, runtime}
}

// -----

#NonPayable = #sol<StateMutability NonPayable>
module attributes {sol.evm_version = #sol<EvmVersion Cancun>} {
  sol.contract @C {
    // revert("error message"): Error(string), length 13.
    // CHECK-LABEL:     yul.func @revert_msg : () -> () {
    // CHECK:             %[[P:.*]] = yul.mload %c64_i256
    // CHECK:             yul.mstore %[[P]], %c3963877391197344453575983046348115674221700746820753546331534351508065746944_i256
    // CHECK:             %[[OFF:.*]] = yul.add %[[P]], %c4_i256
    // CHECK:             yul.mstore %[[OFF]], %c32_i256
    // CHECK:             yul.mstore %{{.*}}, %c13_i256
    // CHECK:             yul.mstore %{{.*}}, %c45885808075951196297010052350408398216268308371140631434831267343051471716352_i256
    // CHECK:             yul.revert %[[P]], %{{.*}}
    // CHECK-NEXT:      }
    sol.func @revert_msg() attributes {state_mutability = #NonPayable} {
      sol.revert "error message"
    }
  } {kind = #sol<ContractKind Contract>, runtime}
}

// -----

#NonPayable = #sol<StateMutability NonPayable>
module attributes {sol.evm_version = #sol<EvmVersion Cancun>} {
  sol.contract @C {
    // revert("<65 bytes>"): Error(string), with the bytes codecopied and a zero
    // stored right after them, since they end inside a word.
    // CHECK-LABEL:     yul.func @revert_long_msg : () -> () {
    // CHECK:             yul.mstore %[[TAIL:.*]], %c65_i256
    // CHECK-NEXT:        %[[DATA:.*]] = yul.add %[[TAIL]], %{{.*}}
    // CHECK:             %[[SIZE:.*]] = yul.constant 65
    // CHECK-NEXT:        yul.codecopy %[[DATA]], %{{.*}}, %[[SIZE]]
    // CHECK-NEXT:        %[[OFFSET:.*]] = yul.constant 65
    // CHECK-NEXT:        %[[END:.*]] = yul.add %[[DATA]], %[[OFFSET]]
    // CHECK-NEXT:        %[[ZERO:.*]] = yul.constant 0
    // CHECK-NEXT:        yul.mstore %[[END]], %[[ZERO]]
    // CHECK:             yul.revert
    // CHECK-NEXT:      }
    sol.func @revert_long_msg() attributes {state_mutability = #NonPayable} {
      sol.revert "abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabc"
    }
  } {kind = #sol<ContractKind Contract>, runtime}
}

// -----

#NonPayable = #sol<StateMutability NonPayable>
module attributes {sol.evm_version = #sol<EvmVersion Cancun>} {
  sol.contract @C {
    // revert()
    // CHECK-LABEL:     yul.func @revert_empty : () -> () {
    // CHECK:             yul.revert %[[Z:.*]], %[[Z]]
    // CHECK-NEXT:      }
    sol.func @revert_empty() attributes {state_mutability = #NonPayable} {
      sol.revert
    }
  } {kind = #sol<ContractKind Contract>, runtime}
}

// -----

module attributes {sol.evm_version = #sol<EvmVersion Cancun>} {
  sol.contract @C {
    // require guards the same payloads with `cond == 0`. A runtime message is
    // ABI-encoded as Error(string) by its helper: offset 32, then the length,
    // then the bytes copied from memory.
    // CHECK-LABEL: yul.func @__sol.abi_encode_tuple.padded.tail.string$_Memory_$ : (i256, i256) -> i256 {
    // CHECK-NEXT:  ^bb0(%[[MSG:.*]]: i256, %[[HEAD:.*]]: i256):
    // CHECK:         %[[TAIL:.*]] = yul.add %[[HEAD]], %c32_i256
    // CHECK:         %[[OFF:.*]] = yul.sub %[[TAIL]], %[[HEAD]]
    // CHECK:         yul.mstore %[[HEAD]], %[[OFF]]
    // CHECK:         %[[LEN:.*]] = yul.mload %[[MSG]]
    // CHECK:         %[[SRC:.*]] = yul.add %[[MSG]], %c32_i256
    // CHECK:         yul.mcopy %{{.*}}, %[[SRC]], %[[LEN]]
    // CHECK:         yul.mstore %[[TAIL]], %[[LEN]]

    // CHECK-LABEL: yul.func @__sol.revert.08c379a0.string$_Memory_$ : (i256) -> () {
    // CHECK-NEXT:  ^bb0(%[[MSG:.*]]: i256):
    // CHECK:         %[[P:.*]] = yul.mload %c64_i256
    // CHECK:         yul.mstore %[[P]], %c3963877391197344453575983046348115674221700746820753546331534351508065746944_i256
    // CHECK:         %[[OFF:.*]] = yul.add %[[P]], %c4_i256
    // CHECK:         yul.func_call @__sol.abi_encode_tuple.padded.tail.string$_Memory_$(%[[MSG]], %[[OFF]])
    // CHECK:         yul.revert %[[P]], %{{.*}}

    // CHECK-LABEL: yul.func @__sol.revert.002ff067.ui256 : (i256) -> () {
    // CHECK:         yul.mstore %{{.*}}, %c84701008042320515315298174644417619374439393932350505483920050946320629760_i256

    // CHECK-LABEL: yul.func @require : (i256, i256, i256) -> () {
    // CHECK-NEXT:  ^bb0(%[[COND:.*]]: i256, %[[A:.*]]: i256, %[[MSG:.*]]: i256):

    // require(c)
    // CHECK:         %[[F:.*]] = yul.cmp eq, %[[COND]], %c0_i256
    // CHECK:         yul.if %[[F]] {
    // CHECK:           yul.revert %[[Z:.*]], %[[Z]]
    // CHECK:         }

    // require(c, "Foobar"): Error(string).
    // CHECK:         %[[F:.*]] = yul.cmp eq, %[[COND]], %c0_i256
    // CHECK:         yul.if %[[F]] {
    // CHECK:           %[[P:.*]] = yul.mload %c64_i256
    // CHECK:           yul.mstore %[[P]], %c3963877391197344453575983046348115674221700746820753546331534351508065746944_i256
    // CHECK:           yul.revert %[[P]], %{{.*}}
    // CHECK:         }

    // require(c, E(a))
    // CHECK:         %[[F:.*]] = yul.cmp eq, %[[COND]], %c0_i256
    // CHECK:         yul.if %[[F]] {
    // CHECK-NEXT:      yul.func_call @__sol.revert.002ff067.ui256(%[[A]]) : (i256) -> ()
    // CHECK-NEXT:      yul.unreachable
    // CHECK:         }

    // require(c, msg)
    // CHECK:         %[[F:.*]] = yul.cmp eq, %[[COND]], %c0_i256
    // CHECK:         yul.if %[[F]] {
    // CHECK-NEXT:      yul.func_call @__sol.revert.08c379a0.string$_Memory_$(%[[MSG]]) : (i256) -> ()
    // CHECK-NEXT:      yul.unreachable
    // CHECK:         }
    sol.func @require(%c: i1, %a: ui256, %msg: !sol.string<Memory>) {
      sol.require %c
      sol.require %c, "Foobar"
      sol.require %c, "E(uint256)"(%a : ui256) {call}
      sol.require %c, "Error(string)"(%msg : !sol.string<Memory>) {call}
      sol.return
    }
  } {kind = #sol<ContractKind Contract>, runtime}
}

// -----

#NonPayable = #sol<StateMutability NonPayable>
module attributes {sol.evm_version = #sol<EvmVersion Cancun>} {
  sol.contract @C {
    // A failed assert reverts with Panic(0x01) through the panic helper.
    // CHECK-LABEL: yul.func @__sol.panic : (i256) -> ()
    // CHECK:       ^bb0(%[[CODE:.*]]: i256):
    // CHECK:         %[[SEL:.*]] = yul.constant 35408467139433450592217433187231851964531694900788300625387963629091585785856
    // CHECK:         yul.mstore %{{.*}}, %[[SEL]]
    // CHECK:         %[[C4:.*]] = yul.constant 4
    // CHECK:         yul.mstore %[[C4]], %[[CODE]]
    // CHECK:         %[[C36:.*]] = yul.constant 36
    // CHECK:         yul.revert %{{.*}}, %[[C36]]
    // CHECK-LABEL: yul.func @assert : (i256) -> ()
    // CHECK:       ^bb0(%[[C:.*]]: i256):
    // CHECK:         %[[FAIL:.*]] = yul.cmp eq, %[[C]], %{{.*}}
    // CHECK:         yul.if %[[FAIL]] {
    // CHECK:           %[[ONE:.*]] = yul.constant 1{{$}}
    // CHECK:           yul.func_call @__sol.panic(%[[ONE]]) : (i256) -> ()
    // CHECK-NEXT:      yul.unreachable
    // CHECK:         yul.func_return
    sol.func @assert(%c: i1) attributes {state_mutability = #NonPayable} {
      sol.assert %c
      sol.return
    }
  } {kind = #sol<ContractKind Contract>, runtime}
}
