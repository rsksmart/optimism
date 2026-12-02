// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import { IOptimismPortal2 } from "interfaces/L1/IOptimismPortal2.sol";

interface IRSKOptimismPortal2 is IOptimismPortal2 {
    error OptimismPortal_DepositCeilingExceeded();
    error OptimismPortal_InvalidDepositCeiling();
    event NativeDepositCeilingChanged(uint256 ceiling);

    function nativeDepositCeiling() external view returns (uint256);
    function remainingDepositCapacity() external view returns (uint256);
    function raiseNativeDepositCeiling(uint256 _ceiling) external;
}
