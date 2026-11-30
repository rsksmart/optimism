// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { Test } from "forge-std/Test.sol";
import { Fork } from "scripts/libraries/Config.sol";
import { L2Genesis } from "scripts/L2Genesis.s.sol";
import { Predeploys } from "src/libraries/Predeploys.sol";
import { IRSKL2ToL1MessagePasser } from "interfaces/L2/IRSKL2ToL1MessagePasser.sol";

contract RSKL2GenesisTest is Test {
    function test_run_rootstockWithdrawalBudgetAtGenesis_succeeds() external {
        L2Genesis.Input memory input;
        input.l1ChainID = 31;
        input.l2ChainID = 584;
        input.opChainProxyAdminOwner = makeAddr("proxyAdminOwner");
        input.l1CrossDomainMessengerProxy = payable(makeAddr("l1Messenger"));
        input.l1StandardBridgeProxy = payable(makeAddr("l1Bridge"));
        input.l1ERC721BridgeProxy = payable(makeAddr("l1ERC721Bridge"));
        input.fork = uint256(Fork.JOVIAN);
        new L2Genesis().run(input);
        IRSKL2ToL1MessagePasser passer = IRSKL2ToL1MessagePasser(payable(Predeploys.L2_TO_L1_MESSAGE_PASSER));
        assertEq(passer.dailyWithdrawalBudget(), 1 ether);
        vm.warp(1 days);
        vm.deal(address(this), 1 ether);
        // bridge-test sends empty calldata. Reserve the intrinsic gas from its transaction limit.
        vm.cool(address(passer));
        vm.cool(Predeploys.predeployToCodeNamespace(address(passer)));
        (bool accepted,) = address(passer).call{ value: 1 ether, gas: 150_000 - 21_000 }("");
        assertTrue(accepted, "ordinary withdrawal exceeds bridge-test gas limit");
        vm.prank(input.opChainProxyAdminOwner);
        passer.raiseDailyWithdrawalBudget(2 ether);
        assertEq(passer.dailyWithdrawalBudget(), 2 ether);
    }
}
