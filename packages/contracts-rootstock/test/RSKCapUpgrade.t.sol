// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import {RSKOPCTestBase} from "./helpers/RSKOPCTestBase.sol";
import {IRSKOptimismPortal2} from "interfaces/L1/IRSKOptimismPortal2.sol";
import {IProxyAdmin} from "interfaces/universal/IProxyAdmin.sol";
import {L2ToL1MessagePasser} from "src/L2/L2ToL1MessagePasser.sol";
import {RSKL2ToL1MessagePasser} from "src/L2/RSKL2ToL1MessagePasser.sol";
import {Hashing} from "src/libraries/Hashing.sol";
import {Predeploys} from "src/libraries/Predeploys.sol";
import {Types} from "src/libraries/Types.sol";

contract RSKCapUpgrade_Test is RSKOPCTestBase {
    function setUp() public override {
        vm.chainId(33);
        super.setUp();
        chainContracts = _runSplitter();
    }

    function test_capRemovalAndUpgradePreserveCustodyAndPendingWithdrawal() public {
        IRSKOptimismPortal2 portal = IRSKOptimismPortal2(payable(address(chainContracts.optimismPortal)));
        address alice = makeAddr("alice");
        vm.deal(alice, 2 ether);
        vm.prank(alice, alice);
        portal.depositTransaction{value: 1 ether}(alice, 1 ether, 100_000, false, "");
        assertEq(portal.nativeDepositCeiling(), 10 ether);
        assertEq(vm.load(address(portal), bytes32(uint256(64))), bytes32(0));

        deployCodeTo("ProxyAdmin.sol:ProxyAdmin", abi.encode(proxyAdminOwner), Predeploys.PROXY_ADMIN);
        deployCodeTo("Proxy.sol:Proxy", abi.encode(Predeploys.PROXY_ADMIN), Predeploys.L2_TO_L1_MESSAGE_PASSER);
        IProxyAdmin l2Admin = IProxyAdmin(Predeploys.PROXY_ADMIN);
        RSKL2ToL1MessagePasser passer = RSKL2ToL1MessagePasser(payable(Predeploys.L2_TO_L1_MESSAGE_PASSER));
        address cappedImpl = address(new RSKL2ToL1MessagePasser());
        vm.startPrank(proxyAdminOwner);
        l2Admin.upgrade(payable(address(passer)), cappedImpl);
        passer.raiseDailyWithdrawalBudget(2 ether);
        vm.stopPrank();

        Types.WithdrawalTransaction memory withdrawal =
            Types.WithdrawalTransaction(passer.messageNonce(), alice, alice, 1 ether, 100_000, "");
        vm.warp(2 days);
        vm.prank(alice);
        passer.initiateWithdrawal{value: withdrawal.value}(alice, withdrawal.gasLimit, withdrawal.data);
        bytes32 withdrawalHash = Hashing.hashWithdrawal(withdrawal);
        uint256 nextNonce = passer.messageNonce();

        vm.prank(proxyAdminOwner);
        passer.raiseDailyWithdrawalBudget(0);
        for (uint256 slot = 2; slot <= 5; slot++) {
            assertEq(vm.load(address(passer), bytes32(slot)), bytes32(0));
        }

        vm.deal(alice, 10 ether);
        vm.prank(alice, alice);
        vm.expectRevert(IRSKOptimismPortal2.OptimismPortal_DepositCeilingExceeded.selector);
        portal.depositTransaction{value: 10 ether}(alice, 10 ether, 100_000, false, "");

        address uncappedPortal =
            deployCode("OptimismPortal2.sol:OptimismPortal2", abi.encode(portal.proofMaturityDelaySeconds()));
        address uncappedPasser = address(new L2ToL1MessagePasser());
        vm.startPrank(proxyAdminOwner);
        chainContracts.proxyAdmin.upgrade(payable(address(portal)), uncappedPortal);
        l2Admin.upgrade(payable(address(passer)), uncappedPasser);
        vm.stopPrank();

        assertEq(address(portal.ethLockbox()), address(chainContracts.ethLockbox));
        assertEq(address(portal.systemConfig()), address(chainContracts.systemConfig));
        assertEq(address(chainContracts.ethLockbox).balance, 1 ether);
        vm.prank(alice, alice);
        portal.depositTransaction{value: 10 ether}(alice, 10 ether, 100_000, false, "");
        assertEq(address(chainContracts.ethLockbox).balance, 11 ether);
        assertTrue(passer.sentMessages(withdrawalHash));
        assertEq(passer.messageNonce(), nextNonce);
    }
}
