// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import { IL2ToL1MessagePasser } from "interfaces/L2/IL2ToL1MessagePasser.sol";

interface IRSKL2ToL1MessagePasser is IL2ToL1MessagePasser {
    error RSKL2ToL1MessagePasser_WithdrawalBudgetExceeded();
    error RSKL2ToL1MessagePasser_InvalidWithdrawalBudget();
    error RSKL2ToL1MessagePasser_NotProxyAdminOwner();
    /// @notice Emitted after the owner changes the daily RBTC budget. A zero budget records permanent removal.
    event DailyWithdrawalBudgetChanged(uint256 budget);

    /// @notice Daily RBTC budget in wei. Returns zero after permanent removal.
    function dailyWithdrawalBudget() external view returns (uint256);
    /// @notice Returns remaining capacity and the daily budget in wei. Both are zero after permanent removal.
    function remainingWithdrawalCapacity() external view returns (uint256 remaining, uint256 budget);
    /// @notice The L2 ProxyAdmin owner can raise the budget or pass zero to remove it permanently.
    /// @param _budget New daily budget in wei. A raise preserves today's usage.
    function raiseDailyWithdrawalBudget(uint256 _budget) external;
}
