// RUN: mlir-opt %s -canonicalize | FileCheck %s

sol.contract @C {
  // The hash of a literal is a constant, and the literal no longer used is
  // erased.
  // CHECK-LABEL: sol.func @literal(
  // CHECK-NEXT:    %[[HASH:.*]] = sol.constant 61678357398080765210293718086378416697372618187842506566286863523773954249005 : ui256
  // CHECK-NEXT:    %[[BYTES:.*]] = sol.bytes_cast %[[HASH]] : ui256 to !sol.fixedbytes<32>
  // CHECK-NEXT:    sol.return %[[BYTES]] : !sol.fixedbytes<32>
  sol.func @literal() -> !sol.fixedbytes<32> {
    %0 = sol.string_lit "hevm cheat code" -> !sol.string<Memory>
    %1 = "sol.keccak256"(%0) : (!sol.string<Memory>) -> !sol.fixedbytes<32>
    sol.return %1 : !sol.fixedbytes<32>
  }

  // CHECK-LABEL: sol.func @emptyLiteral(
  // CHECK-NEXT:    %[[HASH:.*]] = sol.constant 89477152217924674838424037953991966239322087453347756267410168184682657981552 : ui256
  // CHECK-NEXT:    %[[BYTES:.*]] = sol.bytes_cast %[[HASH]] : ui256 to !sol.fixedbytes<32>
  // CHECK-NEXT:    sol.return %[[BYTES]] : !sol.fixedbytes<32>
  sol.func @emptyLiteral() -> !sol.fixedbytes<32> {
    %0 = sol.string_lit "" -> !sol.string<Memory>
    %1 = "sol.keccak256"(%0) : (!sol.string<Memory>) -> !sol.fixedbytes<32>
    sol.return %1 : !sol.fixedbytes<32>
  }

  // CHECK-LABEL: sol.func @longLiteral(
  // CHECK-NEXT:    %[[HASH:.*]] = sol.constant 19388751928902909765299343656493465694177465148741363623896312979730877008019 : ui256
  // CHECK-NEXT:    %[[BYTES:.*]] = sol.bytes_cast %[[HASH]] : ui256 to !sol.fixedbytes<32>
  // CHECK-NEXT:    sol.return %[[BYTES]] : !sol.fixedbytes<32>
  sol.func @longLiteral() -> !sol.fixedbytes<32> {
    %0 = sol.string_lit "The quick brown fox jumps over the lazy dog, again." -> !sol.string<Memory>
    %1 = "sol.keccak256"(%0) : (!sol.string<Memory>) -> !sol.fixedbytes<32>
    sol.return %1 : !sol.fixedbytes<32>
  }

  // CHECK-LABEL: sol.func @binaryLiteral(
  // CHECK-NEXT:    %[[HASH:.*]] = sol.constant 142677944781355243449484197729476552576528029131510218358722598352270485208 : ui256
  // CHECK-NEXT:    %[[BYTES:.*]] = sol.bytes_cast %[[HASH]] : ui256 to !sol.fixedbytes<32>
  // CHECK-NEXT:    sol.return %[[BYTES]] : !sol.fixedbytes<32>
  sol.func @binaryLiteral() -> !sol.fixedbytes<32> {
    %0 = sol.string_lit "\00\FF" -> !sol.string<Memory>
    %1 = "sol.keccak256"(%0) : (!sol.string<Memory>) -> !sol.fixedbytes<32>
    sol.return %1 : !sol.fixedbytes<32>
  }

  // A literal with another use stays for it.
  // CHECK-LABEL: sol.func @usedLiteral(
  // CHECK-NEXT:    %[[HASH:.*]] = sol.constant 61678357398080765210293718086378416697372618187842506566286863523773954249005 : ui256
  // CHECK-NEXT:    %[[LITERAL:.*]] = sol.string_lit "hevm cheat code" -> !sol.string<Memory>
  // CHECK-NEXT:    %[[BYTES:.*]] = sol.bytes_cast %[[HASH]] : ui256 to !sol.fixedbytes<32>
  // CHECK-NEXT:    sol.return %[[BYTES]], %[[LITERAL]] : !sol.fixedbytes<32>, !sol.string<Memory>
  sol.func @usedLiteral() -> (!sol.fixedbytes<32>, !sol.string<Memory>) {
    %0 = sol.string_lit "hevm cheat code" -> !sol.string<Memory>
    %1 = "sol.keccak256"(%0) : (!sol.string<Memory>) -> !sol.fixedbytes<32>
    sol.return %1, %0 : !sol.fixedbytes<32>, !sol.string<Memory>
  }

  // CHECK-LABEL: sol.func @argument(
  // CHECK-SAME:    %[[STRING:.*]]: !sol.string<Memory>
  // CHECK-NEXT:    %[[HASH:.*]] = "sol.keccak256"(%[[STRING]]) : (!sol.string<Memory>) -> !sol.fixedbytes<32>
  // CHECK-NEXT:    sol.return %[[HASH]] : !sol.fixedbytes<32>
  sol.func @argument(%arg0: !sol.string<Memory>) -> !sol.fixedbytes<32> {
    %0 = "sol.keccak256"(%arg0) : (!sol.string<Memory>) -> !sol.fixedbytes<32>
    sol.return %0 : !sol.fixedbytes<32>
  }

  // CHECK-LABEL: sol.func @literalSignature(
  // CHECK-SAME:    %[[ARG:.*]]: ui256
  // CHECK-NEXT:    %[[WORD:.*]] = sol.constant 3017696395 : ui32
  // CHECK-NEXT:    %[[SELECTOR:.*]] = sol.bytes_cast %[[WORD]] : ui32 to !sol.fixedbytes<4>
  // CHECK-NEXT:    %[[ENC:.*]] = sol.encode selector(%[[SELECTOR]] : !sol.fixedbytes<4>) %[[ARG]] : (ui256) -> !sol.string<Memory>
  // CHECK-NEXT:    sol.return %[[ENC]] : !sol.string<Memory>
  sol.func @literalSignature(%arg0: ui256) -> !sol.string<Memory> {
    %0 = sol.string_lit "f(uint256)" -> !sol.string<Memory>
    %1 = sol.encode selector(%0 : !sol.string<Memory>) %arg0 : (ui256) -> !sol.string<Memory>
    sol.return %1 : !sol.string<Memory>
  }

  // CHECK-LABEL: sol.func @signatureArgument(
  // CHECK-SAME:    %[[SIG:.*]]: !sol.string<Memory>, %[[ARG:.*]]: ui256
  // CHECK-NEXT:    %[[ENC:.*]] = sol.encode selector(%[[SIG]] : !sol.string<Memory>) %[[ARG]] : (ui256) -> !sol.string<Memory>
  // CHECK-NEXT:    sol.return %[[ENC]] : !sol.string<Memory>
  sol.func @signatureArgument(%arg0: !sol.string<Memory>, %arg1: ui256) -> !sol.string<Memory> {
    %0 = sol.encode selector(%arg0 : !sol.string<Memory>) %arg1 : (ui256) -> !sol.string<Memory>
    sol.return %0 : !sol.string<Memory>
  }

  // CHECK-LABEL: sol.func @encodedAndHashed(
  // CHECK-NEXT:    %[[HASH:.*]] = sol.constant 35286403120855365962805127237049809881669876751651884979611909062921250761797 : ui256
  // CHECK-NEXT:    %[[LIT:.*]] = sol.constant_string "abc"
  // CHECK-NEXT:    %[[ENC:.*]] = sol.encode %[[LIT]], %[[LIT]] : (!sol.constant_string, !sol.constant_string) -> !sol.string<Memory>
  // CHECK-NEXT:    %[[BYTES:.*]] = sol.bytes_cast %[[HASH]] : ui256 to !sol.fixedbytes<32>
  // CHECK-NEXT:    sol.return %[[ENC]], %[[BYTES]] : !sol.string<Memory>, !sol.fixedbytes<32>
  sol.func @encodedAndHashed() -> (!sol.string<Memory>, !sol.fixedbytes<32>) {
    %0 = sol.string_lit "abc" -> !sol.string<Memory>
    %1 = sol.encode %0, %0 : (!sol.string<Memory>, !sol.string<Memory>) -> !sol.string<Memory>
    %2 = "sol.keccak256"(%0) : (!sol.string<Memory>) -> !sol.fixedbytes<32>
    sol.return %1, %2 : !sol.string<Memory>, !sol.fixedbytes<32>
  }

  sol.state_var @s slot 0 offset 0 : !sol.string<Storage>

  // A copy takes a constant string into a storage string, and not into a
  // memory one.
  // CHECK-LABEL: sol.func @copied(
  // CHECK:         %[[STORED:.*]] = sol.constant_string "abc"
  // CHECK:         sol.copy %[[STORED]], %{{.*}} : !sol.constant_string, !sol.string<Storage>
  // CHECK:         %[[COPIED:.*]] = sol.string_lit "abc" -> !sol.string<Memory>
  // CHECK:         sol.copy %[[COPIED]], %arg0 : !sol.string<Memory>, !sol.string<Memory>
  sol.func @copied(%arg0: !sol.string<Memory>) {
    %0 = sol.string_lit "abc" -> !sol.string<Memory>
    %1 = sol.addr_of @s : !sol.string<Storage>
    sol.copy %0, %1 : !sol.string<Memory>, !sol.string<Storage>
    %2 = sol.string_lit "abc" -> !sol.string<Memory>
    sol.copy %2, %arg0 : !sol.string<Memory>, !sol.string<Memory>
    sol.return
  }

  // CHECK-LABEL: sol.func @otherBlocks(
  // CHECK-NEXT:    %[[LIT:.*]] = sol.constant_string "abc"
  // CHECK-NEXT:    cf.cond_br %arg0, ^[[THEN:.*]], ^[[ELSE:.*]]
  // CHECK-NEXT:  ^[[THEN]]:
  // CHECK-NEXT:    sol.encode %[[LIT]] : (!sol.constant_string) -> !sol.string<Memory>
  // CHECK:       ^[[ELSE]]:
  // CHECK-NEXT:    sol.encode %[[LIT]], %[[LIT]] : (!sol.constant_string, !sol.constant_string) -> !sol.string<Memory>
  sol.func @otherBlocks(%arg0: i1) -> !sol.string<Memory> {
    %0 = sol.string_lit "abc" -> !sol.string<Memory>
    cf.cond_br %arg0, ^bb1, ^bb2
  ^bb1:
    %1 = sol.encode %0 : (!sol.string<Memory>) -> !sol.string<Memory>
    sol.return %1 : !sol.string<Memory>
  ^bb2:
    %2 = sol.encode %0, %0 : (!sol.string<Memory>, !sol.string<Memory>) -> !sol.string<Memory>
    sol.return %2 : !sol.string<Memory>
  }

  // CHECK-LABEL: sol.func @nestedRegion(
  // CHECK-NEXT:    %[[LIT:.*]] = sol.constant_string "abc"
  // CHECK-NEXT:    sol.if %arg0 {
  // CHECK-NEXT:      sol.emit "E(string)" non_indexed = [%[[LIT]]] : !sol.constant_string
  sol.func @nestedRegion(%arg0: i1) {
    %0 = sol.string_lit "abc" -> !sol.string<Memory>
    sol.if %arg0 {
      sol.emit "E(string)" non_indexed = [%0] : !sol.string<Memory>
      sol.yield
    } else {
    }
    sol.return
  }

  // A use in a nested region that takes no constant string keeps the memory.
  // CHECK-LABEL: sol.func @nestedCopy(
  // CHECK-NEXT:    %[[LIT:.*]] = sol.string_lit "abc" -> !sol.string<Memory>
  // CHECK:         sol.copy %[[LIT]], %arg1
  // CHECK:         sol.encode %[[LIT]]
  sol.func @nestedCopy(%arg0: i1, %arg1: !sol.string<Memory>) -> !sol.string<Memory> {
    %0 = sol.string_lit "abc" -> !sol.string<Memory>
    sol.if %arg0 {
      sol.copy %0, %arg1 : !sol.string<Memory>, !sol.string<Memory>
      sol.yield
    } else {
    }
    %1 = sol.encode %0 : (!sol.string<Memory>) -> !sol.string<Memory>
    sol.return %1 : !sol.string<Memory>
  }

  // Two equal constant strings merge into one.
  // CHECK-LABEL: sol.func @indexedTopic(
  // CHECK-NEXT:    %[[LIT:.*]] = sol.constant_string "abc"
  // CHECK-NEXT:    sol.emit "E(string,string)" indexed = [%[[LIT]]] non_indexed = [%[[LIT]]] : !sol.constant_string, !sol.constant_string
  sol.func @indexedTopic() {
    %0 = sol.string_lit "abc" -> !sol.string<Memory>
    %1 = sol.string_lit "abc" -> !sol.string<Memory>
    sol.emit "E(string,string)" indexed = [%0] non_indexed = [%1] : !sol.string<Memory>, !sol.string<Memory>
    sol.return
  }

  // CHECK-LABEL: sol.func @concatenated(
  // CHECK-NEXT:    %[[HASH:.*]] = sol.constant 35286403120855365962805127237049809881669876751651884979611909062921250761797 : ui256
  // CHECK-NEXT:    %[[LIT:.*]] = sol.string_lit "abc" -> !sol.string<Memory>
  // CHECK-NEXT:    %[[BYTES:.*]] = sol.bytes_cast %[[HASH]] : ui256 to !sol.fixedbytes<32>
  // CHECK-NEXT:    sol.return %[[LIT]], %[[BYTES]] : !sol.string<Memory>, !sol.fixedbytes<32>
  sol.func @concatenated() -> (!sol.string<Memory>, !sol.fixedbytes<32>) {
    %0 = sol.string_lit "a" -> !sol.string<Memory>
    %1 = sol.string_lit "bc" -> !sol.string<Memory>
    %2 = sol.concat %0, %1 : !sol.string<Memory>, !sol.string<Memory> -> !sol.string<Memory>
    %3 = sol.string_lit "a" -> !sol.string<Memory>
    %4 = sol.string_lit "bc" -> !sol.string<Memory>
    %5 = sol.concat %3, %4 : !sol.string<Memory>, !sol.string<Memory> -> !sol.string<Memory>
    %6 = "sol.keccak256"(%5) : (!sol.string<Memory>) -> !sol.fixedbytes<32>
    sol.return %2, %6 : !sol.string<Memory>, !sol.fixedbytes<32>
  }

  // CHECK-LABEL: sol.func @concatenatedWithValue(
  // CHECK-NEXT:    %[[LIT:.*]] = sol.constant_string "abc"
  // CHECK-NEXT:    sol.concat %[[LIT]], %arg0 : !sol.constant_string, !sol.string<Memory> -> <Memory>
  sol.func @concatenatedWithValue(%arg0: !sol.string<Memory>) -> !sol.string<Memory> {
    %0 = sol.string_lit "abc" -> !sol.string<Memory>
    %1 = sol.concat %0, %arg0 : !sol.string<Memory>, !sol.string<Memory> -> !sol.string<Memory>
    sol.return %1 : !sol.string<Memory>
  }

  // A packed encoding of constant strings is a literal of their bytes.
  // CHECK-LABEL: sol.func @encodedPacked(
  // CHECK-NEXT:    %[[LIT:.*]] = sol.string_lit "abc" -> !sol.string<Memory>
  // CHECK-NEXT:    sol.return %[[LIT]] : !sol.string<Memory>
  sol.func @encodedPacked() -> !sol.string<Memory> {
    %0 = sol.string_lit "a" -> !sol.string<Memory>
    %1 = sol.string_lit "bc" -> !sol.string<Memory>
    %2 = sol.encode %0, %1 : (!sol.string<Memory>, !sol.string<Memory>) -> !sol.string<Memory> {packed}
    sol.return %2 : !sol.string<Memory>
  }

  // CHECK-LABEL: sol.func @hashedPacked(
  // CHECK-NEXT:    %[[HASH:.*]] = sol.constant 35286403120855365962805127237049809881669876751651884979611909062921250761797 : ui256
  // CHECK-NEXT:    %[[BYTES:.*]] = sol.bytes_cast %[[HASH]] : ui256 to !sol.fixedbytes<32>
  // CHECK-NEXT:    sol.return %[[BYTES]] : !sol.fixedbytes<32>
  sol.func @hashedPacked() -> !sol.fixedbytes<32> {
    %0 = sol.string_lit "abc" -> !sol.string<Memory>
    %1 = sol.encode %0 : (!sol.string<Memory>) -> !sol.string<Memory> {packed}
    %2 = "sol.keccak256"(%1) : (!sol.string<Memory>) -> !sol.fixedbytes<32>
    sol.return %2 : !sol.fixedbytes<32>
  }

  // A packed encoding with a runtime value, and a standard encoding, stay.
  // CHECK-LABEL: sol.func @encodedWithValue(
  // CHECK:         sol.encode %{{.*}}, %arg0 : (!sol.constant_string, ui8) -> !sol.string<Memory> {packed}
  // CHECK:         sol.encode %{{.*}} : (!sol.constant_string) -> !sol.string<Memory>
  sol.func @encodedWithValue(%arg0: ui8) -> (!sol.string<Memory>, !sol.string<Memory>) {
    %0 = sol.string_lit "abc" -> !sol.string<Memory>
    %1 = sol.encode %0, %arg0 : (!sol.string<Memory>, ui8) -> !sol.string<Memory> {packed}
    %2 = sol.string_lit "abc" -> !sol.string<Memory>
    %3 = sol.encode %2 : (!sol.string<Memory>) -> !sol.string<Memory>
    sol.return %1, %3 : !sol.string<Memory>, !sol.string<Memory>
  }

  // The namespace slot of a literal is a constant: the ERC-7201 example.
  // CHECK-LABEL: sol.func @erc7201Literal(
  // CHECK-NEXT:    %[[SLOT:.*]] = sol.constant 10958655983261152271848436692291137275443024275653522991983264966744321209600 : ui256
  // CHECK-NEXT:    sol.return %[[SLOT]] : ui256
  sol.func @erc7201Literal() -> ui256 {
    %0 = sol.string_lit "example.main" -> !sol.string<Memory>
    %1 = "sol.erc7201"(%0) : (!sol.string<Memory>) -> ui256
    sol.return %1 : ui256
  }

  // CHECK-LABEL: sol.func @erc7201EmptyLiteral(
  // CHECK-NEXT:    %[[SLOT:.*]] = sol.constant 30348469548119976384149824193117947667795829812057172845188107037932402691072 : ui256
  // CHECK-NEXT:    sol.return %[[SLOT]] : ui256
  sol.func @erc7201EmptyLiteral() -> ui256 {
    %0 = sol.string_lit "" -> !sol.string<Memory>
    %1 = "sol.erc7201"(%0) : (!sol.string<Memory>) -> ui256
    sol.return %1 : ui256
  }

  // A literal with another use stays for it.
  // CHECK-LABEL: sol.func @erc7201UsedLiteral(
  // CHECK-NEXT:    %[[SLOT:.*]] = sol.constant 37439836327923360225337895871394760624280537466773280374265222508165906222592 : ui256
  // CHECK-NEXT:    %[[LITERAL:.*]] = sol.string_lit "openzeppelin.storage.ERC20" -> !sol.string<Memory>
  // CHECK-NEXT:    sol.return %[[SLOT]], %[[LITERAL]] : ui256, !sol.string<Memory>
  sol.func @erc7201UsedLiteral() -> (ui256, !sol.string<Memory>) {
    %0 = sol.string_lit "openzeppelin.storage.ERC20" -> !sol.string<Memory>
    %1 = "sol.erc7201"(%0) : (!sol.string<Memory>) -> ui256
    sol.return %1, %0 : ui256, !sol.string<Memory>
  }

  // CHECK-LABEL: sol.func @erc7201Argument(
  // CHECK-SAME:    %[[STRING:.*]]: !sol.string<Memory>
  // CHECK-NEXT:    %[[SLOT:.*]] = "sol.erc7201"(%[[STRING]]) : (!sol.string<Memory>) -> ui256
  // CHECK-NEXT:    sol.return %[[SLOT]] : ui256
  sol.func @erc7201Argument(%arg0: !sol.string<Memory>) -> ui256 {
    %0 = "sol.erc7201"(%arg0) : (!sol.string<Memory>) -> ui256
    sol.return %0 : ui256
  }

  // A narrowing or same-width cast of a constant stays: the lowering passes
  // the value through with its high bits, as the legacy code generator does.
  // CHECK-LABEL: sol.func @narrowUnsigned(
  // CHECK-NEXT:    %[[C:.*]] = sol.constant 511 : ui16
  // CHECK-NEXT:    %[[R:.*]] = sol.cast %[[C]] : ui16 to ui8
  // CHECK-NEXT:    sol.return %[[R]] : ui8
  sol.func @narrowUnsigned() -> ui8 {
    %0 = sol.constant 511 : ui16
    %1 = sol.cast %0 : ui16 to ui8
    sol.return %1 : ui8
  }

  // CHECK-LABEL: sol.func @narrowSigned(
  // CHECK-NEXT:    %[[C:.*]] = sol.constant -32768 : si16
  // CHECK-NEXT:    %[[R:.*]] = sol.cast %[[C]] : si16 to si8
  // CHECK-NEXT:    sol.return %[[R]] : si8
  sol.func @narrowSigned() -> si8 {
    %0 = sol.constant -32768 : si16
    %1 = sol.cast %0 : si16 to si8
    sol.return %1 : si8
  }

  // CHECK-LABEL: sol.func @signedToUnsigned(
  // CHECK-NEXT:    %[[C:.*]] = sol.constant -1 : si8
  // CHECK-NEXT:    %[[R:.*]] = sol.cast %[[C]] : si8 to ui8
  // CHECK-NEXT:    sol.return %[[R]] : ui8
  sol.func @signedToUnsigned() -> ui8 {
    %0 = sol.constant -1 : si8
    %1 = sol.cast %0 : si8 to ui8
    sol.return %1 : ui8
  }

  // CHECK-LABEL: sol.func @unsignedToSigned(
  // CHECK-NEXT:    %[[C:.*]] = sol.constant 255 : ui8
  // CHECK-NEXT:    %[[R:.*]] = sol.cast %[[C]] : ui8 to si8
  // CHECK-NEXT:    sol.return %[[R]] : si8
  sol.func @unsignedToSigned() -> si8 {
    %0 = sol.constant 255 : ui8
    %1 = sol.cast %0 : ui8 to si8
    sol.return %1 : si8
  }

  // A widening cast folds, zero-extended or sign-extended by the source type.
  // CHECK-LABEL: sol.func @widenUnsigned(
  // CHECK-NEXT:    %[[C:.*]] = sol.constant 255 : ui16
  // CHECK-NEXT:    sol.return %[[C]] : ui16
  sol.func @widenUnsigned() -> ui16 {
    %0 = sol.constant 255 : ui8
    %1 = sol.cast %0 : ui8 to ui16
    sol.return %1 : ui16
  }

  // CHECK-LABEL: sol.func @widenSigned(
  // CHECK-NEXT:    %[[C:.*]] = sol.constant -1 : si16
  // CHECK-NEXT:    sol.return %[[C]] : si16
  sol.func @widenSigned() -> si16 {
    %0 = sol.constant -1 : si8
    %1 = sol.cast %0 : si8 to si16
    sol.return %1 : si16
  }
} {kind = #sol<ContractKind Contract>, runtime}

// A checked division by a constant that is neither zero nor, for a signed
// type, minus one is the unchecked division.

// CHECK-LABEL: func @by_constant
// CHECK:         sol.div
// CHECK-NOT:     sol.cdiv
func.func @by_constant(%a: ui256) -> ui256 {
  %c = sol.constant 2 : ui256
  %0 = sol.cdiv %a, %c : ui256
  return %0 : ui256
}

// CHECK-LABEL: func @signed_by_constant
// CHECK:         sol.div
// CHECK-NOT:     sol.cdiv
func.func @signed_by_constant(%a: si8) -> si8 {
  %c = sol.constant -2 : si8
  %0 = sol.cdiv %a, %c : si8
  return %0 : si8
}

// CHECK-LABEL: func @unsigned_by_all_ones
// CHECK:         sol.div
// CHECK-NOT:     sol.cdiv
func.func @unsigned_by_all_ones(%a: ui8) -> ui8 {
  %c = sol.constant 255 : ui8
  %0 = sol.cdiv %a, %c : ui8
  return %0 : ui8
}

// CHECK-LABEL: func @by_zero
// CHECK:         sol.cdiv
func.func @by_zero(%a: ui256) -> ui256 {
  %c = sol.constant 0 : ui256
  %0 = sol.cdiv %a, %c : ui256
  return %0 : ui256
}

// CHECK-LABEL: func @signed_by_minus_one
// CHECK:         sol.cdiv
func.func @signed_by_minus_one(%a: si256) -> si256 {
  %c = sol.constant -1 : si256
  %0 = sol.cdiv %a, %c : si256
  return %0 : si256
}

// CHECK-LABEL: func @by_variable
// CHECK:         sol.cdiv
func.func @by_variable(%a: ui256, %b: ui256) -> ui256 {
  %0 = sol.cdiv %a, %b : ui256
  return %0 : ui256
}

// An unused division or modulo stays for its division-by-zero panic.

// CHECK-LABEL: func @unused_div_mod
// CHECK:         sol.div
// CHECK:         sol.mod
func.func @unused_div_mod(%a: ui256, %b: ui256) {
  %0 = sol.div %a, %b : ui256
  %1 = sol.mod %a, %b : ui256
  return
}

// An unused cleanup stays for its enum range-check panic.

// CHECK-LABEL: func @unused_cleanup
// CHECK:         sol.cleanup
func.func @unused_cleanup(%a: !sol.enum<1>) {
  %0 = sol.cleanup %a : !sol.enum<1>
  return
}

// An identity folds.

// CHECK-LABEL: func @identities
// CHECK-SAME:  (%[[A:.*]]: ui256)
// CHECK-NEXT:    %[[Z:.*]] = sol.constant 0 : ui256
// CHECK-NEXT:    return %[[A]], %[[A]], %[[Z]], %[[Z]], %[[A]], %[[A]]
func.func @identities(%a: ui256) -> (ui256, ui256, ui256, ui256, ui256, ui256) {
  %c0 = sol.constant 0 : ui256
  %c1 = sol.constant 1 : ui256
  %0 = sol.cadd %a, %c0 : ui256
  %1 = sol.csub %a, %c0 : ui256
  %2 = sol.csub %a, %a : ui256
  %3 = sol.cmul %a, %c0 : ui256
  %4 = sol.cmul %a, %c1 : ui256
  %5 = sol.cdiv %a, %c1 : ui256
  return %0, %1, %2, %3, %4, %5 : ui256, ui256, ui256, ui256, ui256, ui256
}

// A constant on the left of a commutative op moves right first.
// CHECK-LABEL: func @left_identity
// CHECK-SAME:  (%[[A:.*]]: ui256)
// CHECK-NEXT:    return %[[A]]
func.func @left_identity(%a: ui256) -> ui256 {
  %c0 = sol.constant 0 : ui256
  %0 = sol.cadd %c0, %a : ui256
  return %0 : ui256
}

// Two constants fold when the result fits the type.

// CHECK-LABEL: func @checked_in_range
// CHECK-NEXT:    %[[C255:.*]] = sol.constant 255 : ui8
// CHECK-NEXT:    %[[C240:.*]] = sol.constant 240 : ui8
// CHECK-NEXT:    %[[C50:.*]] = sol.constant 50 : ui8
// CHECK-NEXT:    %[[C25:.*]] = sol.constant 25 : ui8
// CHECK-NEXT:    %[[CM128:.*]] = sol.constant -128 : si8
// CHECK-NEXT:    return %[[C255]], %[[C240]], %[[C50]], %[[C25]], %[[CM128]]
func.func @checked_in_range() -> (ui8, ui8, ui8, ui8, si8) {
  %c250 = sol.constant 250 : ui8
  %c5 = sol.constant 5 : ui8
  %c10 = sol.constant 10 : ui8
  %c2 = sol.constant 2 : ui8
  %c64 = sol.constant 64 : si8
  %cm2 = sol.constant -2 : si8
  %0 = sol.cadd %c250, %c5 : ui8
  %1 = sol.csub %c250, %c10 : ui8
  %2 = sol.cmul %c5, %c10 : ui8
  %3 = sol.cdiv %c250, %c10 : ui8
  %4 = sol.cmul %c64, %cm2 : si8
  return %0, %1, %2, %3, %4 : ui8, ui8, ui8, ui8, si8
}

// A result out of range keeps the checked op, which panics.

// CHECK-LABEL: func @checked_out_of_range
// CHECK:         sol.cadd
// CHECK:         sol.csub
// CHECK:         sol.cmul
// CHECK:         sol.cmul
// CHECK:         sol.cdiv
// CHECK:         sol.cdiv
func.func @checked_out_of_range() -> (ui8, ui8, ui8, si8, si8, ui8) {
  %c250 = sol.constant 250 : ui8
  %c10 = sol.constant 10 : ui8
  %c0 = sol.constant 0 : ui8
  %cmin = sol.constant -128 : si8
  %cm1 = sol.constant -1 : si8
  %0 = sol.cadd %c250, %c10 : ui8
  %1 = sol.csub %c10, %c250 : ui8
  %2 = sol.cmul %c250, %c10 : ui8
  %3 = sol.cmul %cmin, %cm1 : si8
  %4 = sol.cdiv %cmin, %cm1 : si8
  %5 = sol.cdiv %c250, %c0 : ui8
  return %0, %1, %2, %3, %4, %5 : ui8, ui8, ui8, si8, si8, ui8
}
