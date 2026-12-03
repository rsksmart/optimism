// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import {Test} from "forge-std/Test.sol";
import {ExecuteNUTBundle} from "scripts/upgrade/ExecuteNUTBundle.s.sol";
import {IProxyAdmin} from "interfaces/universal/IProxyAdmin.sol";
import {IRSKL2ToL1MessagePasser} from "interfaces/L2/IRSKL2ToL1MessagePasser.sol";
import {RSKL2ToL1MessagePasser} from "src/L2/RSKL2ToL1MessagePasser.sol";
import {Predeploys} from "src/libraries/Predeploys.sol";
import {Constants} from "src/libraries/Constants.sol";

contract RSKWithdrawalBudgetUpgradeTest is Test {
    IRSKL2ToL1MessagePasser internal passer = IRSKL2ToL1MessagePasser(payable(Predeploys.L2_TO_L1_MESSAGE_PASSER));
    IProxyAdmin internal admin = IProxyAdmin(Predeploys.PROXY_ADMIN);
    ExecuteNUTBundle internal executor;

    function setUp() external {
        vm.loadAllocs(string.concat(vm.projectRoot(), "/../../op-core/nuts/state/jovian_state.json"));
        // The frozen state omits empty proxy accounts that exist in the genesis allocation.
        bytes memory proxyCode = Predeploys.L2_STANDARD_BRIDGE.code;
        Predeploys.PredeployRecord[] memory records = Predeploys.getUpgradeableRecords();
        for (uint256 i; i < records.length; ++i) {
            address proxy = records[i].proxy;
            if (proxy.code.length == 0) {
                vm.etch(proxy, proxyCode);
                vm.store(proxy, Constants.PROXY_OWNER_ADDRESS, bytes32(uint256(uint160(Predeploys.PROXY_ADMIN))));
            }
        }
        executor = new ExecuteNUTBundle();
        vm.warp(2 days);
        vm.deal(address(this), 10 ether);
    }

    function _installCap() internal {
        address impl = address(new RSKL2ToL1MessagePasser());
        vm.prank(admin.owner());
        admin.upgrade(payable(address(passer)), impl);
    }

    function _activate(string memory fork) internal {
        executor.executePath(string.concat("../../op-core/nuts/bundles/rootstock/", fork, "_nut_bundle.json"));
    }

    function _checkBudget(uint256 remaining, uint256 budget) internal view {
        (uint256 available, uint256 configured) = passer.remainingWithdrawalCapacity();
        assertEq(available, remaining);
        assertEq(configured, budget);
    }

    function test_upgrade_preservesUsedWithdrawalBudget_succeeds() external {
        _installCap();
        passer.initiateWithdrawal{value: 0.4 ether}(address(this), 100_000, "");
        _activate("karst");
        _checkBudget(0.6 ether, 1 ether);
        _activate("lagoon");
        _checkBudget(0.6 ether, 1 ether);
        passer.initiateWithdrawal{value: 0.6 ether}(address(this), 100_000, "");
        vm.expectRevert(IRSKL2ToL1MessagePasser.RSKL2ToL1MessagePasser_WithdrawalBudgetExceeded.selector);
        passer.initiateWithdrawal{value: 1}(address(this), 100_000, "");
    }

    function test_upgrade_keepsWithdrawalBudgetRemoved_succeeds() external {
        _installCap();
        vm.prank(admin.owner());
        passer.raiseDailyWithdrawalBudget(0);
        _activate("karst");
        _checkBudget(0, 0);
        _activate("lagoon");
        _checkBudget(0, 0);
        passer.initiateWithdrawal{value: 2 ether}(address(this), 100_000, "");
    }

    function test_upgrade_preservesStockWithdrawalPath_succeeds() external {
        _activate("karst");
        address implementation = admin.getProxyImplementation(address(passer));
        assertEq(passer.version(), "1.2.0");
        _activate("lagoon");
        assertEq(admin.getProxyImplementation(address(passer)), implementation);
        (bool hasBudget,) = address(passer).staticcall(abi.encodeCall(passer.dailyWithdrawalBudget, ()));
        assertFalse(hasBudget);
        passer.initiateWithdrawal{value: 2 ether}(address(this), 100_000, "");
    }
}
