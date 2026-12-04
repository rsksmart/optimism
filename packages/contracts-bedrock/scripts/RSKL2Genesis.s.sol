// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { L2Genesis } from "scripts/L2Genesis.s.sol";
import { Predeploys } from "src/libraries/Predeploys.sol";
import { DeployUtils } from "scripts/libraries/DeployUtils.sol";

/// @notice Installs the capped L2 message passer at genesis.
/// @dev The node must select the Rootstock Karst bundle.
/// The stock Karst upgrade reverts when it tries to
/// downgrade the message passer. The withdrawal cap stays active.
contract RSKL2Genesis is L2Genesis {
    function setNativeMessagePasser() internal override {
        address impl = Predeploys.predeployToCodeNamespace(Predeploys.L2_TO_L1_MESSAGE_PASSER);
        vm.etch(impl, DeployUtils.getDeployedCode("RSKL2ToL1MessagePasser"));
    }
}
