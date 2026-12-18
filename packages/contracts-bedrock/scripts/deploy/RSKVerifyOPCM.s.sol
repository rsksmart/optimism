// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { VerifyOPCM } from "scripts/deploy/VerifyOPCM.s.sol";

contract RSKVerifyOPCM is VerifyOPCM {
    /// @notice Chain ID of Rootstock mainnet.
    uint256 internal constant ROOTSTOCK_MAINNET = 30;

    function setUp() public override {
        super.setUp();
        fieldNameOverrides["optimismPortalImpl"] = "RSKOptimismPortal2";
    }

    /// @notice Rootstock mainnet also needs an OPCM with no dev features.
    function _isMainnet() internal view override returns (bool) {
        return super._isMainnet() || block.chainid == ROOTSTOCK_MAINNET;
    }
}
