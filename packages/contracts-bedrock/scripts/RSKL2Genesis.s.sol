// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { L2Genesis } from "scripts/L2Genesis.s.sol";
import { Predeploys } from "src/libraries/Predeploys.sol";
import { DeployUtils } from "scripts/libraries/DeployUtils.sol";

/// @notice Capped deployments require Rootstock L1 chain ID 30, 31, or 33.
/// On a custom L1 ID, the stock Karst bundle replaces the capped message passer,
/// removing the withdrawal budget at activation.
contract RSKL2Genesis is L2Genesis {
    function setNativeMessagePasser() internal override {
        address impl = Predeploys.predeployToCodeNamespace(Predeploys.L2_TO_L1_MESSAGE_PASSER);
        vm.etch(impl, DeployUtils.getDeployedCode("RSKL2ToL1MessagePasser"));
    }
}
