// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { L2ToL1MessagePasser } from "src/L2/L2ToL1MessagePasser.sol";
import { Predeploys } from "src/libraries/Predeploys.sol";
import { IProxyAdmin } from "interfaces/universal/IProxyAdmin.sol";

/// @custom:proxied true
/// @custom:predeploy 0x4200000000000000000000000000000000000016
/// @notice Limits native RBTC accepted for withdrawal on ROOTstack.
contract RSKL2ToL1MessagePasser is L2ToL1MessagePasser {
    /// @custom:storage-location erc7201:rootstock.storage.WithdrawalBudget
    struct WithdrawalBudget {
        uint256 raisedBudget;
        uint256 lastWithdrawalDay;
        uint256 acceptedOnDay;
        bool budgetRemoved;
    }

    bytes32 internal constant WITHDRAWAL_BUDGET_SLOT =
        0xf2fc45dc23cd5a6fd242f6a0723cc09c8bb892a2da07d736004256549071be00;

    error RSKL2ToL1MessagePasser_WithdrawalBudgetExceeded();
    error RSKL2ToL1MessagePasser_InvalidWithdrawalBudget();
    error RSKL2ToL1MessagePasser_NotProxyAdminOwner();
    /// @notice Emitted after the owner changes the daily RBTC budget. A zero budget records permanent removal.
    event DailyWithdrawalBudgetChanged(uint256 budget);

    /// @custom:semver 1.3.0
    function version() public pure override returns (string memory) {
        return "1.3.0";
    }

    /// @notice Daily RBTC budget in wei. Zero means the L2 ProxyAdmin owner has permanently removed the cap.
    function dailyWithdrawalBudget() public view returns (uint256) {
        WithdrawalBudget storage state = _withdrawalBudgetStorage();
        if (state.budgetRemoved) return 0;
        return state.raisedBudget == 0 ? 1 ether : state.raisedBudget;
    }

    /// @notice Remaining native RBTC (in wei) for this UTC day. Both values are zero when the budget is removed.
    function remainingWithdrawalCapacity() public view returns (uint256 remaining, uint256 budget) {
        budget = dailyWithdrawalBudget();
        if (budget == 0) return (0, 0);
        WithdrawalBudget storage state = _withdrawalBudgetStorage();
        remaining = block.timestamp / 1 days == state.lastWithdrawalDay ? budget - state.acceptedOnDay : budget;
    }

    /// @notice The L2 ProxyAdmin owner can raise the budget or pass zero to remove it permanently.
    /// @param _budget New daily budget in wei. A raise preserves today's usage.
    function raiseDailyWithdrawalBudget(uint256 _budget) external {
        if (msg.sender != IProxyAdmin(Predeploys.PROXY_ADMIN).owner()) revert RSKL2ToL1MessagePasser_NotProxyAdminOwner();
        uint256 current = dailyWithdrawalBudget();
        if (current == 0 || (_budget != 0 && _budget <= current)) revert RSKL2ToL1MessagePasser_InvalidWithdrawalBudget();
        WithdrawalBudget storage state = _withdrawalBudgetStorage();
        state.raisedBudget = _budget;
        state.budgetRemoved = _budget == 0;
        emit DailyWithdrawalBudgetChanged(_budget);
    }

    function initiateWithdrawal(address _target, uint256 _gasLimit, bytes memory _data) public payable override {
        if (msg.value != 0) {
            (uint256 remaining, uint256 budget) = remainingWithdrawalCapacity();
            if (budget != 0) {
                if (msg.value > remaining) revert RSKL2ToL1MessagePasser_WithdrawalBudgetExceeded();
                WithdrawalBudget storage state = _withdrawalBudgetStorage();
                state.lastWithdrawalDay = block.timestamp / 1 days;
                state.acceptedOnDay = budget - remaining + msg.value;
            }
        }
        super.initiateWithdrawal(_target, _gasLimit, _data);
    }

    function _withdrawalBudgetStorage() private pure returns (WithdrawalBudget storage state_) {
        assembly {
            state_.slot := WITHDRAWAL_BUDGET_SLOT
        }
    }
}
