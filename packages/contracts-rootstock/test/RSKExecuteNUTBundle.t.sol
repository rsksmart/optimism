// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import {Test} from "forge-std/Test.sol";
import {ExecuteNUTBundle} from "scripts/upgrade/ExecuteNUTBundle.s.sol";
import {NetworkUpgradeTxns} from "src/libraries/NetworkUpgradeTxns.sol";

contract RSKExecuteNUTBundle_Test is Test {
    function test_executeSingle_measuresBodyGas() external {
        NetworkUpgradeTxns.NetworkUpgradeTxn memory txn;
        txn.from = makeAddr("sender");
        txn.to = makeAddr("target");
        txn.gasLimit = 100_000;
        // PUSH1 0, POP, STOP costs exactly five gas, independent of the Solidity optimizer.
        vm.etch(txn.to, hex"60005000");

        (bool success,, uint64 bodyGas, uint64 intrinsicGas) = new ExecuteNUTBundle().executeSingle(txn);
        assertTrue(success);
        assertEq(bodyGas, 5);
        assertEq(intrinsicGas, 21_000);
    }
}
