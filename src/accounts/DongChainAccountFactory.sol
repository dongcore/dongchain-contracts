// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

import {DongChainSmartAccount} from "./DongChainSmartAccount.sol";

/// @title DongChainAccountFactory
/// @notice CREATE2 factory for DongChainSmartAccount — deterministic addresses for ERC-4337
contract DongChainAccountFactory {

    address public immutable ENTRY_POINT;

    event AccountCreated(address indexed account, address indexed owner, uint256 salt);

    constructor(address entryPoint) {
        require(entryPoint != address(0), "ZERO_ENTRY_POINT");
        ENTRY_POINT = entryPoint;
    }

    /// @notice Deploy (or return existing) smart account for a given owner + salt
    /// @param owner  EOA that controls the account
    /// @param salt   Client-chosen salt for address derivation
    function createAccount(address owner, uint256 salt) external returns (DongChainSmartAccount account) {
        address predicted = getAddress(owner, salt);

        // If already deployed, return it
        if (predicted.code.length > 0) {
            return DongChainSmartAccount(payable(predicted));
        }

        account = new DongChainSmartAccount{salt: bytes32(salt)}(owner, ENTRY_POINT);
        emit AccountCreated(address(account), owner, salt);
    }

    /// @notice Predict the counterfactual address before deployment
    function getAddress(address owner, uint256 salt) public view returns (address) {
        bytes32 bytecodeHash = keccak256(
            abi.encodePacked(
                type(DongChainSmartAccount).creationCode,
                abi.encode(owner, ENTRY_POINT)
            )
        );
        return address(uint160(uint256(keccak256(
            abi.encodePacked(bytes1(0xff), address(this), bytes32(salt), bytecodeHash)
        ))));
    }
}
