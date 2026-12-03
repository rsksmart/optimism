// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { L2Genesis } from "scripts/L2Genesis.s.sol";
import { Predeploys } from "src/libraries/Predeploys.sol";
import { DeployUtils } from "scripts/libraries/DeployUtils.sol";

contract RSKL2Genesis is L2Genesis {
    function setNativeMessagePasser() internal override {
        address impl = Predeploys.predeployToCodeNamespace(Predeploys.L2_TO_L1_MESSAGE_PASSER);
        vm.etch(impl, DeployUtils.getDeployedCode("RSKL2ToL1MessagePasser"));
    }
}
