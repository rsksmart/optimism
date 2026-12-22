// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import {DeployImplementations} from "scripts/deploy/DeployImplementations.s.sol";
import {IOptimismPortal2} from "interfaces/L1/IOptimismPortal2.sol";
import {IOPContractsManagerUtils} from "interfaces/L1/opcm/IOPContractsManagerUtils.sol";
import {IOPContractsManagerV2} from "interfaces/L1/opcm/IOPContractsManagerV2.sol";
import {Types} from "src/libraries/Types.sol";
import {Hashing} from "src/libraries/Hashing.sol";
import {Claim, GameTypes, GameStatus} from "src/dispute/lib/Types.sol";
import {IDisputeGame} from "interfaces/dispute/IDisputeGame.sol";
import {IDisputeGameFactory} from "interfaces/dispute/IDisputeGameFactory.sol";
import {IFaultDisputeGame} from "interfaces/dispute/IFaultDisputeGame.sol";
import {IRSKOptimismPortal2} from "interfaces/L1/IRSKOptimismPortal2.sol";
import {IProxyAdminOwnedBase} from "interfaces/universal/IProxyAdminOwnedBase.sol";
import {Encoding} from "src/libraries/Encoding.sol";
import {Predeploys} from "src/libraries/Predeploys.sol";
import {L2CrossDomainMessenger} from "src/L2/L2CrossDomainMessenger.sol";
import {RSKOPCTestBase} from "./helpers/RSKOPCTestBase.sol";

contract RSKDepositCeiling_Test is RSKOPCTestBase {
    event TransactionDeposited(address indexed from, address indexed to, uint256 indexed version, bytes opaqueData);

    IRSKOptimismPortal2 internal portal;
    address internal alice = makeAddr("alice");

    function setUp() public override {
        vm.chainId(33);
        super.setUp();
        chainContracts = _runSplitter();
        portal = IRSKOptimismPortal2(payable(address(chainContracts.optimismPortal)));
        vm.deal(alice, 20 ether);
    }

    function test_directAndStandardBridgeDepositsShareCeiling() public {
        assertEq(portal.nativeDepositCeiling(), 10 ether);
        vm.startPrank(alice, alice);
        portal.depositTransaction{value: 4 ether}(alice, 4 ether, 100_000, false, "");
        chainContracts.l1StandardBridge.depositETH{value: 6 ether}(100_000, "");
        assertEq(address(chainContracts.ethLockbox).balance, 10 ether);
        vm.expectRevert(IRSKOptimismPortal2.OptimismPortal_DepositCeilingExceeded.selector);
        chainContracts.l1StandardBridge.depositETH{value: 1}(100_000, "");
        // A forced transaction can spend an existing L2 balance at the ceiling.
        vm.expectEmit(true, true, true, true, address(portal));
        emit TransactionDeposited(
            alice, alice, 0, abi.encodePacked(uint256(0), uint256(1 ether), uint64(100_000), false, bytes(""))
        );
        portal.depositTransaction(alice, 1 ether, 100_000, false, "");
        vm.stopPrank();
    }

    function _proveAndResolve(Types.WithdrawalTransaction memory withdrawal) internal {
        vm.prank(alice, alice);
        portal.depositTransaction{value: 10 ether}(alice, 10 ether, 100_000, false, "");
        // A single RLP leaf proves sentMessages[withdrawalHash] = true at mapping slot zero.
        bytes32 slot = keccak256(abi.encode(Hashing.hashWithdrawal(withdrawal), uint256(0)));
        bytes[] memory withdrawalProof = new bytes[](1);
        withdrawalProof[0] = abi.encodePacked(hex"e3a120", keccak256(abi.encode(slot)), hex"01");
        Types.OutputRootProof memory proof;
        proof.messagePasserStorageRoot = keccak256(withdrawalProof[0]);
        IDisputeGameFactory factory = IDisputeGameFactory(chainContracts.disputeGameFactory);
        vm.warp(block.timestamp + 1);
        uint256 bond = factory.initBonds(GameTypes.PERMISSIONED_CANNON);
        vm.deal(proposer, bond);
        vm.prank(proposer, proposer);
        IDisputeGame game = factory.create{value: bond}(
            GameTypes.PERMISSIONED_CANNON, Claim.wrap(Hashing.hashOutputRootProof(proof)), abi.encode(uint256(1))
        );
        vm.warp(block.timestamp + 1);
        portal.proveWithdrawalTransaction(withdrawal, factory.gameCount() - 1, proof, withdrawalProof);
        vm.warp(block.timestamp + maxClockDuration.raw() + 1);
        IFaultDisputeGame(address(game)).resolveClaim(0, 0);
        game.resolve();
        assertEq(uint8(game.status()), uint8(GameStatus.DEFENDER_WINS));
        vm.warp(block.timestamp + 501);
    }

    function test_guardianPauseAndResumePreserveDepositCapacity() public {
        Types.WithdrawalTransaction memory withdrawal =
            Types.WithdrawalTransaction(0, address(0x11), address(0x22), 1 ether, 100_000, "");
        _proveAndResolve(withdrawal);
        address guardian = superchainConfig.guardian();
        vm.prank(guardian);
        superchainConfig.pause(address(0));
        vm.expectRevert(IOptimismPortal2.OptimismPortal_CallPaused.selector);
        portal.finalizeWithdrawalTransaction(withdrawal);
        assertEq(portal.remainingDepositCapacity(), 0);

        vm.prank(guardian);
        superchainConfig.unpause(address(0));
        portal.finalizeWithdrawalTransaction(withdrawal);
        assertTrue(portal.finalizedWithdrawals(Hashing.hashWithdrawal(withdrawal)));
        assertEq(address(0x22).balance, 1 ether);
        assertEq(portal.remainingDepositCapacity(), 1 ether);
    }

    function test_finalizeReservesGasOnlyForAnEmptyRecipient() public {
        address recipient = makeAddr("recipient");
        Types.WithdrawalTransaction memory withdrawal =
            Types.WithdrawalTransaction(0, alice, recipient, 1 ether, 100_000, "");
        _proveAndResolve(withdrawal);

        // 300k covers the call to a funded account but falls below the 325,188 gas
        // SafeCall requires at the call site for this withdrawal to an empty account.
        vm.expectRevert("SafeCall: Not enough gas");
        portal.finalizeWithdrawalTransaction{gas: 300_000}(withdrawal);
        assertEq(portal.remainingDepositCapacity(), 0);

        vm.deal(recipient, 1);
        portal.finalizeWithdrawalTransaction{gas: 300_000}(withdrawal);
        assertEq(recipient.balance, 1 ether + 1);
        assertEq(portal.remainingDepositCapacity(), 1 ether);
    }

    function test_messengerRevertPreservesCapacityUntilRetry() public {
        address messenger = address(chainContracts.l1CrossDomainMessenger);
        address recipient = makeAddr("recipient");
        bytes memory data =
            Encoding.encodeCrossDomainMessageV1(Encoding.encodeVersionedNonce(0, 1), alice, recipient, 1 ether, 0, "");
        uint64 gasLimit = new L2CrossDomainMessenger().baseGas("", 0);
        Types.WithdrawalTransaction memory withdrawal =
            Types.WithdrawalTransaction(0, Predeploys.L2_CROSS_DOMAIN_MESSENGER, messenger, 1 ether, gasLimit, data);
        _proveAndResolve(withdrawal);
        bytes32 withdrawalHash = Hashing.hashWithdrawal(withdrawal);

        vm.mockCallRevert(messenger, data, "");
        vm.expectRevert(IOptimismPortal2.OptimismPortal_L1CDMCallFailed.selector);
        portal.finalizeWithdrawalTransaction(withdrawal);
        assertFalse(portal.finalizedWithdrawals(withdrawalHash));
        assertEq(portal.remainingDepositCapacity(), 0);

        vm.clearMockedCalls();
        portal.finalizeWithdrawalTransaction(withdrawal);
        assertTrue(portal.finalizedWithdrawals(withdrawalHash));
        assertEq(recipient.balance, 1 ether);
        assertEq(portal.remainingDepositCapacity(), 1 ether);
    }

    function test_lockboxAndMessengerBalancesCountIncludingSurplus() public {
        vm.deal(address(chainContracts.ethLockbox), 7 ether);
        vm.deal(address(chainContracts.l1CrossDomainMessenger), 2 ether);
        vm.startPrank(alice, alice);
        vm.expectRevert(IRSKOptimismPortal2.OptimismPortal_DepositCeilingExceeded.selector);
        portal.depositTransaction{value: 1 ether + 1}(alice, 0, 100_000, false, "");
        (bool ok,) = address(portal).call{value: 1 ether}("");
        assertTrue(ok);
        assertEq(address(chainContracts.ethLockbox).balance, 8 ether);
        vm.stopPrank();
    }

    function test_onlyUpgradeControllerCanRaiseCeiling() public {
        vm.expectRevert(IProxyAdminOwnedBase.ProxyAdminOwnedBase_NotProxyAdminOwner.selector);
        portal.raiseNativeDepositCeiling(11 ether);
        vm.startPrank(proxyAdminOwner);
        vm.expectRevert(IRSKOptimismPortal2.OptimismPortal_InvalidDepositCeiling.selector);
        portal.raiseNativeDepositCeiling(9 ether);
        portal.raiseNativeDepositCeiling(12 ether);
        assertEq(portal.nativeDepositCeiling(), 12 ether);
        vm.expectRevert(IRSKOptimismPortal2.OptimismPortal_InvalidDepositCeiling.selector);
        portal.raiseNativeDepositCeiling(0);
        vm.stopPrank();
        assertEq(portal.nativeDepositCeiling(), 12 ether);
    }

    function test_remainingDepositCapacity_readsCustodyAndClampsSurplus_succeeds() public {
        vm.deal(address(chainContracts.ethLockbox), 7 ether);
        vm.deal(address(chainContracts.l1CrossDomainMessenger), 2 ether);
        assertEq(portal.remainingDepositCapacity(), 1 ether);
        vm.prank(alice, alice);
        portal.depositTransaction{value: 1 ether}(alice, 1 ether, 100_000, false, "");
        assertEq(portal.remainingDepositCapacity(), 0);
        vm.deal(address(chainContracts.ethLockbox), 10 ether);
        assertEq(portal.remainingDepositCapacity(), 0);
        vm.prank(proxyAdminOwner);
        portal.raiseNativeDepositCeiling(14 ether);
        assertEq(portal.remainingDepositCapacity(), 2 ether);
    }

    function test_upgrade_raisedCeiling_succeeds() public {
        vm.prank(proxyAdminOwner);
        portal.raiseNativeDepositCeiling(15 ether);
        IOPContractsManagerV2.UpgradeInput memory input = IOPContractsManagerV2.UpgradeInput({
            systemConfig: chainContracts.systemConfig,
            disputeGameConfigs: fullConfig.disputeGameConfigs,
            extraInstructions: new IOPContractsManagerUtils.ExtraInstruction[](0)
        });
        vm.etch(proxyAdminOwner, hex"00");
        vm.prank(proxyAdminOwner, true);
        (bool success, bytes memory reason) = address(implementationsOutput.opcmV2).delegatecall(
            abi.encodeCall(IOPContractsManagerV2.upgrade, (input))
        );
        assertTrue(success, vm.toString(reason));
        assertEq(portal.nativeDepositCeiling(), 15 ether);
    }

    function test_retryFreesCapacityOnlyWhenTheMessengerPays() public {
        uint256 nonce = Encoding.encodeVersionedNonce(0, 1);
        address recipient = makeAddr("recipient");
        vm.deal(address(chainContracts.ethLockbox), 9 ether);
        vm.deal(address(portal), 1 ether);
        vm.mockCall(
            address(portal), abi.encodeCall(portal.l2Sender, ()), abi.encode(Predeploys.L2_CROSS_DOMAIN_MESSENGER)
        );
        vm.mockCallRevert(recipient, bytes(hex"0102"), bytes(""));
        vm.prank(address(portal));
        chainContracts.l1CrossDomainMessenger.relayMessage{value: 1 ether}(
            nonce, alice, recipient, 1 ether, 0, hex"0102"
        );
        assertEq(address(chainContracts.l1CrossDomainMessenger).balance, 1 ether);
        vm.expectRevert(IRSKOptimismPortal2.OptimismPortal_DepositCeilingExceeded.selector);
        portal.depositTransaction{value: 1}(alice, 0, 100_000, false, "");
        vm.clearMockedCalls();
        chainContracts.l1CrossDomainMessenger.relayMessage(nonce, alice, recipient, 1 ether, 0, hex"0102");
        assertEq(recipient.balance, 1 ether);
        portal.depositTransaction{value: 1 ether}(alice, 0, 100_000, false, "");
        assertEq(address(chainContracts.ethLockbox).balance, 10 ether);
    }
}

// Use the stock deployment path to start with an initialized portal and existing custody.
contract RSKDepositCeilingUpgrade_Test is RSKOPCTestBase {
    function implementationScript() internal override returns (DeployImplementations) {
        return new DeployImplementations();
    }

    IRSKOptimismPortal2 internal portal;
    address internal implementation;
    address internal alice = makeAddr("alice");

    function setUp() public override {
        vm.chainId(33);
        super.setUp();
        chainContracts = _runSplitter();
        portal = IRSKOptimismPortal2(payable(address(chainContracts.optimismPortal)));
        (bool hasCap,) = address(portal).staticcall(abi.encodeCall(portal.nativeDepositCeiling, ()));
        assertFalse(hasCap, "stock deployment installed a capped portal");
        vm.deal(alice, 11 ether);
        vm.prank(alice, alice);
        portal.depositTransaction{value: 1 ether}(alice, 1 ether, 100_000, false, "");

        implementation = deployCode("RSKOptimismPortal2.sol:RSKOptimismPortal2", abi.encode(portal.proofMaturityDelaySeconds()));
    }

    function test_activateCeilingOnRunningPortal() public {
        bytes memory activate = abi.encodeCall(portal.raiseNativeDepositCeiling, (10 ether));
        vm.prank(proxyAdminOwner);
        chainContracts.proxyAdmin.upgradeAndCall(payable(address(portal)), implementation, activate);

        assertEq(portal.nativeDepositCeiling(), 10 ether);
        assertEq(address(portal.ethLockbox()), address(chainContracts.ethLockbox));
        assertEq(address(chainContracts.ethLockbox).balance, 1 ether);
        vm.startPrank(alice, alice);
        portal.depositTransaction{value: 9 ether}(alice, 9 ether, 100_000, false, "");
        vm.expectRevert(IRSKOptimismPortal2.OptimismPortal_DepositCeilingExceeded.selector);
        portal.depositTransaction{value: 1}(alice, 1, 100_000, false, "");
        vm.stopPrank();
    }

    function test_onlyOwnerCanActivateLaunchCeilingAfterUpgrade() public {
        vm.prank(proxyAdminOwner);
        chainContracts.proxyAdmin.upgrade(payable(address(portal)), implementation);
        assertEq(portal.nativeDepositCeiling(), 0);
        vm.prank(alice, alice);
        vm.expectRevert(IRSKOptimismPortal2.OptimismPortal_DepositCeilingExceeded.selector);
        portal.depositTransaction{value: 1}(alice, 1, 100_000, false, "");

        vm.expectRevert(IProxyAdminOwnedBase.ProxyAdminOwnedBase_NotProxyAdminOrProxyAdminOwner.selector);
        portal.raiseNativeDepositCeiling(10 ether);
        vm.startPrank(proxyAdminOwner);
        vm.expectRevert(IRSKOptimismPortal2.OptimismPortal_InvalidDepositCeiling.selector);
        portal.raiseNativeDepositCeiling(11 ether);
        portal.raiseNativeDepositCeiling(10 ether);
        vm.stopPrank();
        assertEq(portal.nativeDepositCeiling(), 10 ether);
    }

    function test_managerInitializesCeilingOnRunningPortal() public {
        _upgradePortalWithManager();
        assertEq(portal.nativeDepositCeiling(), 10 ether);
        assertEq(portal.remainingDepositCapacity(), 9 ether);
        vm.startPrank(alice, alice);
        portal.depositTransaction{value: 9 ether}(alice, 9 ether, 100_000, false, "");
        vm.expectRevert(IRSKOptimismPortal2.OptimismPortal_DepositCeilingExceeded.selector);
        portal.depositTransaction{value: 1}(alice, 1, 100_000, false, "");
        vm.stopPrank();
    }

    function test_upgrade_preservesRaisedCeiling_succeeds() public {
        _upgradePortalWithManager();
        vm.prank(proxyAdminOwner);
        portal.raiseNativeDepositCeiling(15 ether);
        _upgradePortalWithManager();
        assertEq(portal.nativeDepositCeiling(), 15 ether);
        assertEq(portal.remainingDepositCapacity(), 14 ether);
    }

    function _upgradePortalWithManager() internal {
        bytes memory initialize = abi.encodeCall(
            IOptimismPortal2.initialize,
            (chainContracts.systemConfig, chainContracts.anchorStateRegistry, chainContracts.ethLockbox)
        );
        // The manager delegates this upgrade step in the ProxyAdmin owner's context.
        vm.etch(proxyAdminOwner, hex"00");
        vm.prank(proxyAdminOwner, true);
        (bool success, bytes memory reason) = address(implementationsOutput.opcmUtils).delegatecall(
            abi.encodeCall(
                IOPContractsManagerUtils.upgrade,
                (chainContracts.proxyAdmin, address(portal), implementation, initialize, bytes32(0), 0)
            )
        );
        assertTrue(success, vm.toString(reason));
    }
}
