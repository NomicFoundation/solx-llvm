// RUN: mlir-translate --mlir-to-llvmir --split-input-file %s | FileCheck %s

// Every function carries the subtarget features of the module's evm version:
// the newest instruction-set level the version reaches. Istanbul, Berlin and
// Paris are the backend's floor and pass no feature, and Prague adds no
// non-EOF opcode over Cancun.

// CHECK: define void @__entry() #[[$ISTANBUL_ENTRY:[0-9]+]]
// CHECK: define private void @f() #[[$ISTANBUL_FN:[0-9]+]]
// CHECK: attributes #[[$ISTANBUL_ENTRY]] = { nofree null_pointer_is_valid "evm-entry-function" }
// CHECK: attributes #[[$ISTANBUL_FN]] = { nofree null_pointer_is_valid }
module attributes {sol.evm_version = #sol<EvmVersion Istanbul>} {
  yul.object @Istanbul {
    yul.func @__entry : () -> () {
      yul.stop
    }
    yul.func @f : () -> () {
      yul.func_return
    }
  }
}

// -----

// CHECK: define void @__entry() #[[$PARIS_ENTRY:[0-9]+]]
// CHECK: attributes #[[$PARIS_ENTRY]] = { nofree null_pointer_is_valid "evm-entry-function" "target-features"="+london" }
module attributes {sol.evm_version = #sol<EvmVersion Paris>} {
  yul.object @Paris {
    yul.func @__entry : () -> () {
      yul.stop
    }
  }
}

// -----

// CHECK: define void @__entry() #[[$SHANGHAI_ENTRY:[0-9]+]]
// CHECK: attributes #[[$SHANGHAI_ENTRY]] = { nofree null_pointer_is_valid "evm-entry-function" "target-features"="+shanghai" }
module attributes {sol.evm_version = #sol<EvmVersion Shanghai>} {
  yul.object @Shanghai {
    yul.func @__entry : () -> () {
      yul.stop
    }
  }
}

// -----

// CHECK: define void @__entry() #[[$CANCUN_ENTRY:[0-9]+]]
// CHECK: define private void @f() #[[$CANCUN_FN:[0-9]+]]
// CHECK: attributes #[[$CANCUN_ENTRY]] = { nofree null_pointer_is_valid "evm-entry-function" "target-features"="+cancun" }
// CHECK: attributes #[[$CANCUN_FN]] = { nofree null_pointer_is_valid "target-features"="+cancun" }
module attributes {sol.evm_version = #sol<EvmVersion Cancun>} {
  yul.object @Cancun {
    yul.func @__entry : () -> () {
      yul.stop
    }
    yul.func @f : () -> () {
      yul.func_return
    }
  }
}

// -----

// CHECK: define void @__entry() #[[$PRAGUE_ENTRY:[0-9]+]]
// CHECK: attributes #[[$PRAGUE_ENTRY]] = { nofree null_pointer_is_valid "evm-entry-function" "target-features"="+cancun" }
module attributes {sol.evm_version = #sol<EvmVersion Prague>} {
  yul.object @Prague {
    yul.func @__entry : () -> () {
      yul.stop
    }
  }
}

// -----

// CHECK: define void @__entry() #[[$OSAKA_ENTRY:[0-9]+]]
// CHECK: define private void @f() #[[$OSAKA_FN:[0-9]+]]
// CHECK: attributes #[[$OSAKA_ENTRY]] = { nofree null_pointer_is_valid "evm-entry-function" "target-features"="+osaka" }
// CHECK: attributes #[[$OSAKA_FN]] = { nofree null_pointer_is_valid "target-features"="+osaka" }
module attributes {sol.evm_version = #sol<EvmVersion Osaka>} {
  yul.object @Osaka {
    yul.func @__entry : () -> () {
      yul.stop
    }
    yul.func @f : () -> () {
      yul.func_return
    }
  }
}
