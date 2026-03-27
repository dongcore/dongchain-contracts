// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

/// @title IDepository
/// @notice Interface for the Dong Chain cross-chain liquidity vault
interface IDepository {
    // ── Events ──────────────────────────────────────────────────────────────

    /// @notice Emitted when assets are deposited for cross-chain transfer
    event OrderCreated(
        bytes32 indexed orderId,
        address indexed depositor,
        address token,       // address(0) = native DONG
        uint256 amount,
        uint256 destChainId
    );

    /// @notice Emitted when funds are released to a Solver
    event OrderFilled(
        bytes32 indexed orderId,
        address indexed solver,
        address token,
        uint256 amount
    );

    // ── Errors ───────────────────────────────────────────────────────────────

    error ZeroAmount();
    error InvalidSignature();
    error NonceUsed(bytes32 nonce);
    error Expired(uint256 deadline);
    error ZeroAddress();

    // ── Structs ──────────────────────────────────────────────────────────────

    struct CallRequest {
        address solver;
        address token;
        uint256 amount;
        bytes32 orderId;
        bytes32 nonce;
        uint256 deadline;
        uint8   v;
        bytes32 r;
        bytes32 s;
    }

    // ── Functions ─────────────────────────────────────────────────────────────

    function depositNative(address depositor, bytes32 orderId) external payable;

    function depositErc20(
        address depositor,
        address token,
        uint256 amount,
        bytes32 orderId
    ) external;

    function execute(CallRequest calldata request) external;

    function MPC_ALLOCATOR() external view returns (address);

    function usedNonces(bytes32 nonce) external view returns (bool);
}
