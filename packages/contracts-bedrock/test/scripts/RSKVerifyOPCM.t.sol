// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { Test } from "forge-std/Test.sol";
import { VerifyOPCM } from "scripts/deploy/VerifyOPCM.s.sol";
import { RSKVerifyOPCM } from "scripts/deploy/RSKVerifyOPCM.s.sol";
import { IOptimismPortal2 } from "interfaces/L1/IOptimismPortal2.sol";
import { IOPContractsManagerV2 } from "interfaces/L1/opcm/IOPContractsManagerV2.sol";

contract RSKVerifyOPCM_Harness is RSKVerifyOPCM {
    function isMainnet() external view returns (bool) {
        return _isMainnet();
    }

    function validateDevFeatureBitmap(IOPContractsManagerV2 _opcm) external view {
        _validateDevFeatureBitmap(_opcm);
    }

    function verifyZeroOnMainnet(address _validator, string memory _getter) external view returns (bool) {
        return _verifyZeroOnMainnet(_validator, _getter);
    }
}

contract RSKVerifyOPCM_StockHarness is VerifyOPCM {
    function isMainnet() external view returns (bool) {
        return _isMainnet();
    }
}

contract RSKVerifyOPCMTest is Test {
    /// @notice An address that answers devFeatureBitmap() for the OPCM and the validator.
    address internal constant RSK_DEV_FEATURES = address(0xde5f);

    function test_runSingle_checksProofMaturityForBothPortals_succeeds() external {
        vm.chainId(33);
        VerifyOPCM verifier = new VerifyOPCM();
        _checkPortal(verifier, "OptimismPortal2");
        _checkPortal(verifier, "RSKOptimismPortal2");
    }

    function test_isMainnet_rootstockMainnet_succeeds() external {
        RSKVerifyOPCM_Harness rsk = new RSKVerifyOPCM_Harness();
        RSKVerifyOPCM_StockHarness stock = new RSKVerifyOPCM_StockHarness();

        vm.chainId(1);
        assertTrue(rsk.isMainnet());
        assertTrue(stock.isMainnet());

        vm.chainId(30);
        assertTrue(rsk.isMainnet());
        assertFalse(stock.isMainnet());

        vm.chainId(31);
        assertFalse(rsk.isMainnet());
        vm.chainId(33);
        assertFalse(rsk.isMainnet());
    }

    function test_validateDevFeatureBitmap_devFeaturesOnRootstockMainnet_reverts() external {
        RSKVerifyOPCM_Harness rsk = _rskWithDevFeatures(bytes32(uint256(1)));

        vm.chainId(30);
        vm.expectRevert(VerifyOPCM.VerifyOPCM_DevFeatureBitmapNotEmpty.selector);
        rsk.validateDevFeatureBitmap(IOPContractsManagerV2(RSK_DEV_FEATURES));
        assertFalse(rsk.verifyZeroOnMainnet(RSK_DEV_FEATURES, "devFeatureBitmap"));
    }

    function test_validateDevFeatureBitmap_noDevFeaturesOnRootstockMainnet_succeeds() external {
        RSKVerifyOPCM_Harness rsk = _rskWithDevFeatures(bytes32(0));

        vm.chainId(30);
        rsk.validateDevFeatureBitmap(IOPContractsManagerV2(RSK_DEV_FEATURES));
        assertTrue(rsk.verifyZeroOnMainnet(RSK_DEV_FEATURES, "devFeatureBitmap"));
    }

    function test_validateDevFeatureBitmap_devFeaturesOnRootstockTestnetAndRegtest_succeeds() external {
        RSKVerifyOPCM_Harness rsk = _rskWithDevFeatures(bytes32(uint256(1)));

        vm.chainId(31);
        rsk.validateDevFeatureBitmap(IOPContractsManagerV2(RSK_DEV_FEATURES));
        assertTrue(rsk.verifyZeroOnMainnet(RSK_DEV_FEATURES, "devFeatureBitmap"));

        vm.chainId(33);
        rsk.validateDevFeatureBitmap(IOPContractsManagerV2(RSK_DEV_FEATURES));
        assertTrue(rsk.verifyZeroOnMainnet(RSK_DEV_FEATURES, "devFeatureBitmap"));
    }

    function _rskWithDevFeatures(bytes32 _bitmap) internal returns (RSKVerifyOPCM_Harness) {
        vm.mockCall(RSK_DEV_FEATURES, abi.encodeCall(IOPContractsManagerV2.devFeatureBitmap, ()), abi.encode(_bitmap));
        return new RSKVerifyOPCM_Harness();
    }

    function _checkPortal(VerifyOPCM verifier, string memory name) internal {
        address portal = deployCode(string.concat(name, ".sol:", name), abi.encode(uint256(7 days)));
        vm.expectCall(portal, abi.encodeCall(IOptimismPortal2.proofMaturityDelaySeconds, ()));
        verifier.runSingle(name, portal, true);
    }
}
