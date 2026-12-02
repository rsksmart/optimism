// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import { IL2ToL1MessagePasser } from "interfaces/L2/IL2ToL1MessagePasser.sol";

interface IRSKL2ToL1MessagePasser is IL2ToL1MessagePasser {
    error WithdrawalBudgetExceeded();
    error InvalidWithdrawalBudget();
    error NotProxyAdminOwner();
    event DailyWithdrawalBudgetChanged(uint256 budget);

    function dailyWithdrawalBudget() external view returns (uint256);
    function remainingWithdrawalCapacity() external view returns (uint256 remaining, uint256 budget);
    function raiseDailyWithdrawalBudget(uint256 _budget) external;
}
