// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

// Genesis loads these contracts by artifact name. Import them so Forge builds their bytecode.
import { BaseFeeVault } from "src/L2/BaseFeeVault.sol";
import { L1FeeVault } from "src/L2/L1FeeVault.sol";
import { OperatorFeeVault } from "src/L2/OperatorFeeVault.sol";
import { SequencerFeeVault } from "src/L2/SequencerFeeVault.sol";
