// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { Test } from "forge-std/Test.sol";
import { Fork } from "scripts/libraries/Config.sol";
import { L2Genesis } from "scripts/L2Genesis.s.sol";
import { Predeploys } from "src/libraries/Predeploys.sol";
import { Types } from "src/libraries/Types.sol";
import { IFeeVault } from "interfaces/L2/IFeeVault.sol";
import { IRSKL2ToL1MessagePasser } from "interfaces/L2/IRSKL2ToL1MessagePasser.sol";

contract RSKL2GenesisTest is Test {
    address internal owner;
    address internal feeRecipient;

    function setUp() public {
        owner = makeAddr("proxyAdminOwner");
        feeRecipient = makeAddr("sequencerFeeRecipient");
        L2Genesis.Input memory input;
        input.l1ChainID = 31;
        input.l2ChainID = 584;
        input.opChainProxyAdminOwner = owner;
        input.sequencerFeeVaultRecipient = feeRecipient;
        input.sequencerFeeVaultMinimumWithdrawalAmount = 10 ether;
        input.sequencerFeeVaultWithdrawalNetwork = uint256(Types.WithdrawalNetwork.L2);
        input.l1CrossDomainMessengerProxy = payable(makeAddr("l1Messenger"));
        input.l1StandardBridgeProxy = payable(makeAddr("l1Bridge"));
        input.l1ERC721BridgeProxy = payable(makeAddr("l1ERC721Bridge"));
        input.fork = uint256(Fork.JOVIAN);
        new L2Genesis().run(input);
    }

    function test_run_rootstockWithdrawalBudgetAtGenesis_succeeds() external {
        IRSKL2ToL1MessagePasser passer = IRSKL2ToL1MessagePasser(payable(Predeploys.L2_TO_L1_MESSAGE_PASSER));
        assertEq(passer.dailyWithdrawalBudget(), 1 ether);
        vm.warp(1 days);
        vm.deal(address(this), 1 ether);
        // bridge-test sends empty calldata. Reserve the intrinsic gas from its transaction limit.
        vm.cool(address(passer));
        vm.cool(Predeploys.predeployToCodeNamespace(address(passer)));
        (bool accepted,) = address(passer).call{ value: 1 ether, gas: 150_000 - 21_000 }("");
        assertTrue(accepted, "ordinary withdrawal exceeds bridge-test gas limit");
        vm.prank(owner);
        passer.raiseDailyWithdrawalBudget(2 ether);
        assertEq(passer.dailyWithdrawalBudget(), 2 ether);
    }

    function test_withdraw_sequencerFeeVaultPaysTenRbtcOnL2_succeeds() external {
        IFeeVault vault = IFeeVault(payable(Predeploys.SEQUENCER_FEE_WALLET));
        IRSKL2ToL1MessagePasser passer = IRSKL2ToL1MessagePasser(payable(Predeploys.L2_TO_L1_MESSAGE_PASSER));
        uint256 nonceBefore = passer.messageNonce();
        vm.deal(address(vault), 10 ether);

        assertEq(vault.withdraw(), 10 ether);
        assertEq(feeRecipient.balance, 10 ether);
        assertEq(passer.messageNonce(), nonceBefore);
    }
}
