// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { VerifyOPCM } from "scripts/deploy/VerifyOPCM.s.sol";

contract RSKVerifyOPCM is VerifyOPCM {
    function setUp() public override {
        super.setUp();
        fieldNameOverrides["optimismPortalImpl"] = "RSKOptimismPortal2";
    }
}
