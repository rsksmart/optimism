// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { Test } from "forge-std/Test.sol";
import { VerifyOPCM } from "scripts/deploy/VerifyOPCM.s.sol";
import { IOptimismPortal2 } from "interfaces/L1/IOptimismPortal2.sol";

contract RSKVerifyOPCMTest is Test {
    function test_runSingle_checksProofMaturityForBothPortals_succeeds() external {
        vm.chainId(33);
        VerifyOPCM verifier = new VerifyOPCM();
        _checkPortal(verifier, "OptimismPortal2");
        _checkPortal(verifier, "RSKOptimismPortal2");
    }

    function _checkPortal(VerifyOPCM verifier, string memory name) internal {
        address portal = deployCode(string.concat(name, ".sol:", name), abi.encode(uint256(7 days)));
        vm.expectCall(portal, abi.encodeCall(IOptimismPortal2.proofMaturityDelaySeconds, ()));
        verifier.runSingle(name, portal, true);
    }
}
