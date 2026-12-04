// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import {Test} from "forge-std/Test.sol";
import {RSKL2ToL1MessagePasser} from "src/L2/RSKL2ToL1MessagePasser.sol";
import {Predeploys} from "src/libraries/Predeploys.sol";
import {IProxyAdmin} from "interfaces/universal/IProxyAdmin.sol";
import {AddressAliasHelper} from "src/vendor/AddressAliasHelper.sol";
import {Hashing} from "src/libraries/Hashing.sol";
import {Types} from "src/libraries/Types.sol";

contract RSKWithdrawalBudget_Test is Test {
    RSKL2ToL1MessagePasser internal passer;
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    function setUp() public {
        passer = new RSKL2ToL1MessagePasser();
        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
    }

    function test_sharedBudgetAndUtcRollover() public {
        vm.warp(2 days - 1);
        vm.prank(alice);
        (bool ok,) = address(passer).call{value: 0.6 ether}("");
        assertTrue(ok);
        vm.prank(bob);
        passer.initiateWithdrawal{value: 0.4 ether}(bob, 100_000, "");
        uint256 nonce = passer.messageNonce();
        bytes32 rejected = Hashing.hashWithdrawal(Types.WithdrawalTransaction(nonce, bob, bob, 1, 100_000, ""));
        vm.expectRevert(RSKL2ToL1MessagePasser.RSKL2ToL1MessagePasser_WithdrawalBudgetExceeded.selector);
        vm.prank(bob);
        passer.initiateWithdrawal{value: 1}(bob, 100_000, "");
        assertEq(passer.messageNonce(), nonce);
        assertFalse(passer.sentMessages(rejected));
        assertEq(address(passer).balance, 1 ether);
        passer.initiateWithdrawal(bob, 100_000, "");
        vm.warp(2 days);
        vm.prank(bob);
        passer.initiateWithdrawal{value: 1 ether}(bob, 100_000, "");
        assertEq(address(passer).balance, 2 ether);
    }

    function test_raisePreservesUsageAndRemovalIsPermanent() public {
        vm.mockCall(Predeploys.PROXY_ADMIN, abi.encodeCall(IProxyAdmin.owner, ()), abi.encode(alice));
        vm.prank(alice);
        passer.initiateWithdrawal{value: 1 ether}(alice, 100_000, "");
        vm.prank(alice);
        passer.raiseDailyWithdrawalBudget(2 ether);
        vm.expectRevert(RSKL2ToL1MessagePasser.RSKL2ToL1MessagePasser_WithdrawalBudgetExceeded.selector);
        vm.prank(alice);
        passer.initiateWithdrawal{value: 1 ether + 1}(alice, 100_000, "");
        vm.startPrank(alice);
        passer.initiateWithdrawal{value: 1 ether}(alice, 100_000, "");
        vm.expectRevert(RSKL2ToL1MessagePasser.RSKL2ToL1MessagePasser_InvalidWithdrawalBudget.selector);
        passer.raiseDailyWithdrawalBudget(1 ether);
        passer.raiseDailyWithdrawalBudget(0);
        assertEq(passer.dailyWithdrawalBudget(), 0);
        passer.initiateWithdrawal{value: 3 ether}(alice, 100_000, "");
        vm.expectRevert(RSKL2ToL1MessagePasser.RSKL2ToL1MessagePasser_InvalidWithdrawalBudget.selector);
        passer.raiseDailyWithdrawalBudget(1 ether);
        vm.stopPrank();
    }

    function test_contractControllerUsesItsConfiguredL2Alias() public {
        address controller = AddressAliasHelper.applyL1ToL2Alias(alice);
        vm.mockCall(Predeploys.PROXY_ADMIN, abi.encodeCall(IProxyAdmin.owner, ()), abi.encode(controller));
        vm.prank(alice);
        vm.expectRevert(RSKL2ToL1MessagePasser.RSKL2ToL1MessagePasser_NotProxyAdminOwner.selector);
        passer.raiseDailyWithdrawalBudget(2 ether);
        vm.prank(controller);
        passer.raiseDailyWithdrawalBudget(2 ether);
        assertEq(passer.dailyWithdrawalBudget(), 2 ether);
    }

    function test_remainingCapacityAtMidnightAndAfterBudgetChanges() public {
        vm.mockCall(Predeploys.PROXY_ADMIN, abi.encodeCall(IProxyAdmin.owner, ()), abi.encode(alice));
        vm.warp(2 days - 1);
        vm.startPrank(alice);
        passer.initiateWithdrawal{value: 1 ether}(alice, 100_000, "");
        (uint256 remaining, uint256 budget) = passer.remainingWithdrawalCapacity();
        assertEq(remaining, 0);
        assertEq(budget, 1 ether);
        passer.raiseDailyWithdrawalBudget(3 ether);
        (remaining, budget) = passer.remainingWithdrawalCapacity();
        assertEq(remaining, 2 ether);
        assertEq(budget, 3 ether);
        vm.warp(2 days);
        (remaining, budget) = passer.remainingWithdrawalCapacity();
        assertEq(remaining, 3 ether);
        assertEq(budget, 3 ether);
        passer.raiseDailyWithdrawalBudget(0);
        (remaining, budget) = passer.remainingWithdrawalCapacity();
        assertEq(remaining, 0);
        assertEq(budget, 0);
        vm.stopPrank();
    }
}
