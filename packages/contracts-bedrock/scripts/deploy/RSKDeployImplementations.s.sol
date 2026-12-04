// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { DeployImplementations } from "scripts/deploy/DeployImplementations.s.sol";

contract RSKDeployImplementations is DeployImplementations {
    function portalImplementationName() internal pure override returns (string memory) {
        return "RSKOptimismPortal2";
    }
}
