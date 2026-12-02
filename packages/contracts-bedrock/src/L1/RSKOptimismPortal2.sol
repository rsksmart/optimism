// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { Storage } from "src/libraries/Storage.sol";
import { OptimismPortal2 } from "src/L1/OptimismPortal2.sol";

/// @custom:proxied true
/// @notice Rootstock portal with a temporary ceiling on native RBTC deposits.
contract RSKOptimismPortal2 is OptimismPortal2 {
    // ERC-7201 root for rootstock.storage.DepositCap, outside the upstream portal layout.
    bytes32 internal constant DEPOSIT_CAP_SLOT = 0x4b27bcb6e6fe5388aee2ea6a24bd18e0e68de682d17dbc01cc86b3b159de8800;

    uint256 internal constant LAUNCH_CEILING = 10 ether;

    event NativeDepositCeilingChanged(uint256 ceiling);
    error OptimismPortal_DepositCeilingExceeded();
    error OptimismPortal_InvalidDepositCeiling();

    constructor(uint256 _proofMaturityDelaySeconds) OptimismPortal2(_proofMaturityDelaySeconds) { }

    /// @custom:semver 5.11.1
    function version() public pure override returns (string memory) {
        return "5.11.1";
    }

    /// @notice Maximum RBTC in the lockbox and L1 messenger after a deposit.
    function nativeDepositCeiling() public view returns (uint256) {
        return Storage.getUint(DEPOSIT_CAP_SLOT);
    }

    /// @notice Additional native RBTC (in wei) that the portal can accept at this block.
    function remainingDepositCapacity() public view returns (uint256) {
        uint256 ceiling = nativeDepositCeiling();
        uint256 held = address(ethLockbox).balance + systemConfig.l1CrossDomainMessenger().balance;
        return held < ceiling ? ceiling - held : 0;
    }

    /// @notice Activates the launch ceiling on upgrade or raises an active ceiling.
    function raiseNativeDepositCeiling(uint256 _ceiling) external {
        uint256 current = nativeDepositCeiling();
        if (current == 0) {
            // upgradeAndCall enters through the ProxyAdmin when activating an existing portal.
            _assertOnlyProxyAdminOrProxyAdminOwner();
            if (_ceiling != LAUNCH_CEILING) revert OptimismPortal_InvalidDepositCeiling();
            _assertValidLockboxState();
        } else {
            _assertOnlyProxyAdminOwner();
            if (_ceiling <= current) revert OptimismPortal_InvalidDepositCeiling();
        }
        Storage.setUint(DEPOSIT_CAP_SLOT, _ceiling);
        emit NativeDepositCeilingChanged(_ceiling);
    }

    function _onPortalInitialized() internal override {
        if (nativeDepositCeiling() == 0) {
            Storage.setUint(DEPOSIT_CAP_SLOT, LAUNCH_CEILING);
            emit NativeDepositCeilingChanged(LAUNCH_CEILING);
        }
    }

    function _checkDeposit() internal view override {
        if (msg.value > remainingDepositCapacity()) revert OptimismPortal_DepositCeilingExceeded();
    }
}
