// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { Test } from "forge-std/Test.sol";
import { Fork } from "scripts/libraries/Config.sol";
import { RSKL2Genesis } from "scripts/RSKL2Genesis.s.sol";
import { L2Genesis } from "scripts/L2Genesis.s.sol";
import { Predeploys } from "src/libraries/Predeploys.sol";
import { Types } from "src/libraries/Types.sol";
import { IFeeVault } from "interfaces/L2/IFeeVault.sol";
import { IRSKL2ToL1MessagePasser } from "interfaces/L2/IRSKL2ToL1MessagePasser.sol";

// Genesis loads these contracts by artifact name. Import them so Forge builds their bytecode.
import { DeployerWhitelist } from "src/legacy/DeployerWhitelist.sol";
import { GasPriceOracle } from "src/L2/GasPriceOracle.sol";
import { L1Block } from "src/L2/L1Block.sol";
import { L2ToL1MessagePasserCGT } from "src/L2/L2ToL1MessagePasserCGT.sol";
import { L1BlockNumber } from "src/legacy/L1BlockNumber.sol";
import { L2CrossDomainMessenger } from "src/L2/L2CrossDomainMessenger.sol";
import { L2DevFeatureFlags } from "src/L2/L2DevFeatureFlags.sol";
import { L2ERC721Bridge } from "src/L2/L2ERC721Bridge.sol";
import { L2ProxyAdmin } from "src/L2/L2ProxyAdmin.sol";
import { L2StandardBridge } from "src/L2/L2StandardBridge.sol";
import { LegacyMessagePasser } from "src/legacy/LegacyMessagePasser.sol";
import { OptimismMintableERC721Factory } from "src/L2/OptimismMintableERC721Factory.sol";
import { WETH } from "src/L2/WETH.sol";

contract RSKL2GenesisHarness is RSKL2Genesis {
    function setPasser(Input memory input) external {
        setL2ToL1MessagePasser(input.useCustomGasToken);
    }
}

contract StockL2GenesisHarness is L2Genesis {
    function setNativePasser() external {
        setL2ToL1MessagePasser(false);
    }
}

contract RSKL2GenesisTest is Test {
    address internal owner;
    address internal feeRecipient;

    function setUp() public {
        owner = makeAddr("proxyAdminOwner");
        feeRecipient = makeAddr("sequencerFeeRecipient");
        L2Genesis.Input memory input;
        input.l1ChainID = 31337;
        input.l2ChainID = 584;
        input.opChainProxyAdminOwner = owner;
        input.sequencerFeeVaultRecipient = feeRecipient;
        input.sequencerFeeVaultMinimumWithdrawalAmount = 10 ether;
        input.sequencerFeeVaultWithdrawalNetwork = uint256(Types.WithdrawalNetwork.L2);
        input.l1CrossDomainMessengerProxy = payable(makeAddr("l1Messenger"));
        input.l1StandardBridgeProxy = payable(makeAddr("l1Bridge"));
        input.l1ERC721BridgeProxy = payable(makeAddr("l1ERC721Bridge"));
        input.fork = uint256(Fork.JOVIAN);
        // Genesis writes the initial chain state outside a transaction.
        vm.pauseGasMetering();
        new RSKL2Genesis().run(input);
        vm.resumeGasMetering();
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

    function test_run_stockGenesisSelectsStockPasser_succeeds() external {
        new StockL2GenesisHarness().setNativePasser();
        address impl = Predeploys.predeployToCodeNamespace(Predeploys.L2_TO_L1_MESSAGE_PASSER);
        assertEq(impl.code, vm.getDeployedCode("L2ToL1MessagePasser"));
    }

    function test_run_customGasTokenSelectsMessagePasser_succeeds() external {
        L2Genesis.Input memory input;
        input.useCustomGasToken = true;
        new RSKL2GenesisHarness().setPasser(input);
        address impl = Predeploys.predeployToCodeNamespace(Predeploys.L2_TO_L1_MESSAGE_PASSER);
        assertEq(impl.code, vm.getDeployedCode("L2ToL1MessagePasserCGT"));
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
