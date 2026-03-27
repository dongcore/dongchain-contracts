// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

/// @notice A single UserOperation from ERC-4337
struct UserOperation {
    address sender;
    uint256 nonce;
    bytes   initCode;
    bytes   callData;
    uint256 callGasLimit;
    uint256 verificationGasLimit;
    uint256 preVerificationGas;
    uint256 maxFeePerGas;
    uint256 maxPriorityFeePerGas;
    bytes   paymasterAndData;
    bytes   signature;
}

/// @title IAccount
/// @notice ERC-4337 Smart Account interface
interface IAccount {
    /// @notice Validate user's signature and nonce
    /// @return validationData 0 = success, 1 = fail, or packed expiry
    function validateUserOp(
        UserOperation calldata userOp,
        bytes32 userOpHash,
        uint256 missingAccountFunds
    ) external returns (uint256 validationData);
}
