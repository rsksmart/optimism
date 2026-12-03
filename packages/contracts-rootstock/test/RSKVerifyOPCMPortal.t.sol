// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import {Test} from "forge-std/Test.sol";
import {VerifyOPCM} from "scripts/deploy/VerifyOPCM.s.sol";

contract RSKVerifyOPCMHarness is VerifyOPCM {
    function portalContractName() external view returns (string memory) {
        return _getContractNameFromFieldName("optimismPortalImpl");
    }
}

contract RSKVerifyOPCMPortalTest is Test {
    function test_portalSelectionFollowsL1ChainId() public {
        assertEq(_portalOnChain(31), "RSKOptimismPortal2");
        assertEq(_portalOnChain(31337), "OptimismPortal2");
    }

    function _portalOnChain(uint256 chainId) internal returns (string memory) {
        vm.chainId(chainId);
        RSKVerifyOPCMHarness verifier = new RSKVerifyOPCMHarness();
        verifier.setUp();
        return verifier.portalContractName();
    }
}
