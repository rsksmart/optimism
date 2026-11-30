// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

library Rootstock {
    /// @notice Recognizes Rootstock mainnet, testnet and regtest by their L1 chain IDs.
    function isL1(uint256 _chainId) internal pure returns (bool) {
        return _chainId == 30 || _chainId == 31 || _chainId == 33;
    }
}
