// RUN: mlir-opt %s --convert-sol-to-yul | FileCheck %s

// CHECK-LABEL: yul.func @function_reference : (i256) -> i256
// CHECK:         %[[P:.*]] = yul.and %arg0, %c18446744073709551615_i256
// CHECK:         yul.func_return %[[P]] : i256

// CHECK-LABEL: yul.func @byte : (i256) -> i256
// CHECK:         %[[Y:.*]] = yul.and %arg0, %c-452312848583266388373324160190187140051835877600158453279131187530910662656_i256
// CHECK:         yul.func_return %[[Y]] : i256

// CHECK-LABEL: yul.func @enumeration : (i256) -> i256
// CHECK:         %[[BAD:.*]] = yul.cmp ugt, %arg0, %c2_i256
// CHECK:         yul.if %[[BAD]] {
// CHECK:           yul.func_call @__sol.panic(%c33_i256)
// CHECK:         yul.func_return %arg0 : i256

// CHECK-LABEL: yul.func @contract : (i256) -> i256
// CHECK:         %[[C:.*]] = yul.and %arg0, %c1461501637330902918203684832716283019655932542975_i256
// CHECK:         yul.func_return %[[C]] : i256

// CHECK-LABEL: yul.func @fixed_bytes : (i256) -> i256
// CHECK:         %[[B:.*]] = yul.and %arg0, %c-6277101735386680763835789423207666416102355444464034512896_i256
// CHECK:         yul.func_return %[[B]] : i256

// CHECK-LABEL: yul.func @address : (i256) -> i256
// CHECK:         %[[A:.*]] = yul.and %arg0, %c1461501637330902918203684832716283019655932542975_i256
// CHECK:         yul.func_return %[[A]] : i256

// CHECK-LABEL: yul.func @boolean : (i256) -> i256
// CHECK:         %[[F:.*]] = yul.cmp ne, %arg0, %c0_i256
// CHECK:         yul.func_return %[[F]] : i256

// CHECK-LABEL: yul.func @signed : (i256) -> i256
// CHECK:         %[[S:.*]] = yul.signextend %c0_i256, %arg0
// CHECK:         yul.func_return %[[S]] : i256

// CHECK-LABEL: yul.func @unsigned : (i256) -> i256
// CHECK:         %[[U:.*]] = yul.and %arg0, %c255_i256
// CHECK:         yul.func_return %[[U]] : i256

#Contract = #sol<ContractKind Contract>
module {
  sol.contract @C {
    sol.func @unsigned(%arg0: ui8) -> ui8 {
      %0 = sol.cleanup %arg0 : ui8
      sol.return %0 : ui8
    }

    sol.func @signed(%arg0: si8) -> si8 {
      %0 = sol.cleanup %arg0 : si8
      sol.return %0 : si8
    }

    sol.func @boolean(%arg0: i1) -> i1 {
      %0 = sol.cleanup %arg0 : i1
      sol.return %0 : i1
    }

    sol.func @address(%arg0: !sol.address) -> !sol.address {
      %0 = sol.cleanup %arg0 : !sol.address
      sol.return %0 : !sol.address
    }

    sol.func @fixed_bytes(%arg0: !sol.fixedbytes<8>) -> !sol.fixedbytes<8> {
      %0 = sol.cleanup %arg0 : !sol.fixedbytes<8>
      sol.return %0 : !sol.fixedbytes<8>
    }

    sol.func @contract(%arg0: !sol.contract<"D">) -> !sol.contract<"D"> {
      %0 = sol.cleanup %arg0 : !sol.contract<"D">
      sol.return %0 : !sol.contract<"D">
    }

    sol.func @enumeration(%arg0: !sol.enum<2>) -> !sol.enum<2> {
      %0 = sol.cleanup %arg0 : !sol.enum<2>
      sol.return %0 : !sol.enum<2>
    }

    sol.func @byte(%arg0: !sol.byte) -> !sol.byte {
      %0 = sol.cleanup %arg0 : !sol.byte
      sol.return %0 : !sol.byte
    }

    sol.func @function_reference(%arg0: !sol.func_ref<() -> ()>) -> !sol.func_ref<() -> ()> {
      %0 = sol.cleanup %arg0 : !sol.func_ref<() -> ()>
      sol.return %0 : !sol.func_ref<() -> ()>
    }
  } {kind = #Contract, runtime}
}
