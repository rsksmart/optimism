// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { L2ToL1MessagePasser } from "src/L2/L2ToL1MessagePasser.sol";
import { Predeploys } from "src/libraries/Predeploys.sol";
import { IProxyAdmin } from "interfaces/universal/IProxyAdmin.sol";

/// @custom:proxied true
/// @custom:predeploy 0x4200000000000000000000000000000000000016
/// @notice Limits native RBTC accepted for withdrawal on ROOTstack.
contract RSKL2ToL1MessagePasser is L2ToL1MessagePasser {
    // The proxy starts with empty storage at genesis. The launch budget applies immediately.
    uint256 private raisedBudget;
    uint256 private lastWithdrawalDay;
    uint256 private acceptedOnDay;
    bool private budgetRemoved;

    error WithdrawalBudgetExceeded();
    error InvalidWithdrawalBudget();
    error NotProxyAdminOwner();
    event DailyWithdrawalBudgetChanged(uint256 budget);

    /// @custom:semver 1.3.0
    function version() public pure override returns (string memory) {
        return "1.3.0";
    }

    /// @notice Daily RBTC budget in wei. Zero means the upgrade controller has removed the cap.
    function dailyWithdrawalBudget() public view returns (uint256) {
        if (budgetRemoved) return 0;
        return raisedBudget == 0 ? 1 ether : raisedBudget;
    }

    /// @notice Raises the budget or removes it permanently. A raise preserves today's usage.
    function raiseDailyWithdrawalBudget(uint256 _budget) external {
        if (msg.sender != IProxyAdmin(Predeploys.PROXY_ADMIN).owner()) revert NotProxyAdminOwner();
        uint256 current = dailyWithdrawalBudget();
        if (current == 0 || (_budget != 0 && _budget <= current)) revert InvalidWithdrawalBudget();
        raisedBudget = _budget;
        budgetRemoved = _budget == 0;
        emit DailyWithdrawalBudgetChanged(_budget);
    }

    function initiateWithdrawal(address _target, uint256 _gasLimit, bytes memory _data) public payable override {
        if (msg.value != 0) {
            uint256 budget = dailyWithdrawalBudget();
            if (budget != 0) {
                uint256 day = block.timestamp / 1 days;
                uint256 total = (day == lastWithdrawalDay ? acceptedOnDay : 0) + msg.value;
                if (total > budget) revert WithdrawalBudgetExceeded();
                lastWithdrawalDay = day;
                acceptedOnDay = total;
            }
        }
        super.initiateWithdrawal(_target, _gasLimit, _data);
    }
}
