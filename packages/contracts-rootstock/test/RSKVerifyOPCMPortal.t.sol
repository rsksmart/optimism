// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import {Test} from "forge-std/Test.sol";
import {RSKVerifyOPCM} from "scripts/deploy/RSKVerifyOPCM.s.sol";
import {VerifyOPCM} from "scripts/deploy/VerifyOPCM.s.sol";

contract RSKVerifyOPCMHarness is RSKVerifyOPCM {
    function portalContractName() external view returns (string memory) {
        return _getContractNameFromFieldName("optimismPortalImpl");
    }
}

contract StockVerifyOPCMHarness is VerifyOPCM {
    function portalContractName() external view returns (string memory) {
        return _getContractNameFromFieldName("optimismPortalImpl");
    }
}

contract RSKVerifyOPCMPortalTest is Test {
    function test_verify_portalSelectionAcrossL1ChainIds_succeeds() public {
        assertEq(_portalOnChain(31), "RSKOptimismPortal2");
        StockVerifyOPCMHarness stock = new StockVerifyOPCMHarness();
        stock.setUp();
        assertEq(stock.portalContractName(), "OptimismPortal2");
        assertEq(_portalOnChain(31337), "RSKOptimismPortal2");
    }

    function _portalOnChain(uint256 chainId) internal returns (string memory) {
        vm.chainId(chainId);
        RSKVerifyOPCMHarness verifier = new RSKVerifyOPCMHarness();
        verifier.setUp();
        return verifier.portalContractName();
    }
}
