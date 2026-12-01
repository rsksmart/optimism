// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { OptimismPortal2 } from "src/L1/OptimismPortal2.sol";

/// @custom:proxied true
/// @notice Rootstock portal with a temporary ceiling on native RBTC deposits.
contract RSKOptimismPortal2 is OptimismPortal2 {
    /// @notice Maximum native RBTC in the lockbox and L1 messenger after a new deposit.
    uint256 public nativeDepositCeiling;

    event NativeDepositCeilingChanged(uint256 ceiling);
    error OptimismPortal_DepositCeilingExceeded();
    error OptimismPortal_InvalidDepositCeiling();

    constructor(uint256 _proofMaturityDelaySeconds) OptimismPortal2(_proofMaturityDelaySeconds) { }

    /// @custom:semver 5.11.1
    function version() public pure override returns (string memory) {
        return "5.11.1";
    }

    /// @notice Activates the launch ceiling on upgrade or raises an active ceiling.
    function raiseNativeDepositCeiling(uint256 _ceiling) external {
        uint256 current = nativeDepositCeiling;
        if (current == 0) {
            // upgradeAndCall enters through the ProxyAdmin when activating an existing portal.
            _assertOnlyProxyAdminOrProxyAdminOwner();
            if (_ceiling != 10 ether) revert OptimismPortal_InvalidDepositCeiling();
            _assertValidLockboxState();
        } else {
            _assertOnlyProxyAdminOwner();
            if (_ceiling <= current) revert OptimismPortal_InvalidDepositCeiling();
        }
        nativeDepositCeiling = _ceiling;
        emit NativeDepositCeilingChanged(_ceiling);
    }

    function _onFirstInitialization() internal override {
        nativeDepositCeiling = 10 ether;
        emit NativeDepositCeilingChanged(nativeDepositCeiling);
    }

    function _checkDeposit() internal view override {
        uint256 ceiling = nativeDepositCeiling;
        if (address(ethLockbox).balance + systemConfig.l1CrossDomainMessenger().balance + msg.value > ceiling) {
            revert OptimismPortal_DepositCeilingExceeded();
        }
    }
}
