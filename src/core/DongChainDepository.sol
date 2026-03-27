// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

import {IDepository} from "../interfaces/IDepository.sol";

/// @title DongChainDepository
/// @notice Non-upgradable cross-chain liquidity vault for Dong Chain
/// @dev No proxy patterns, no delegatecall to mutable targets, no selfdestruct.
///      Funds can only leave via execute() with a valid MPC Allocator EIP-712 signature.
contract DongChainDepository is IDepository {

    // ── EIP-712 ──────────────────────────────────────────────────────────────

    bytes32 private immutable _DOMAIN_SEPARATOR;

    bytes32 public constant CALL_REQUEST_TYPEHASH = keccak256(
        "CallRequest(address solver,address token,uint256 amount,bytes32 orderId,bytes32 nonce,uint256 deadline)"
    );

    // ── State ─────────────────────────────────────────────────────────────────

    /// @inheritdoc IDepository
    address public immutable MPC_ALLOCATOR;

    /// @inheritdoc IDepository
    mapping(bytes32 => bool) public usedNonces;

    // ── Constructor ───────────────────────────────────────────────────────────

    constructor(address mpcAllocator) {
        if (mpcAllocator == address(0)) revert ZeroAddress();
        MPC_ALLOCATOR = mpcAllocator;

        _DOMAIN_SEPARATOR = keccak256(abi.encode(
            keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
            keccak256("DongChainDepository"),
            keccak256("1"),
            block.chainid,
            address(this)
        ));
    }

    // ── Deposit ───────────────────────────────────────────────────────────────

    /// @inheritdoc IDepository
    function depositNative(
        address depositor,
        bytes32 orderId
    ) external payable override {
        if (msg.value == 0) revert ZeroAmount();
        emit OrderCreated(orderId, depositor, address(0), msg.value, 0);
    }

    /// @inheritdoc IDepository
    function depositErc20(
        address depositor,
        address token,
        uint256 amount,
        bytes32 orderId
    ) external override {
        if (amount == 0) revert ZeroAmount();

        // CEI: state change before external call
        emit OrderCreated(orderId, depositor, token, amount, 0);

        // Safe transfer: revert if token returns false or has no return value
        _safeTransferFrom(token, msg.sender, address(this), amount);
    }

    // ── Settlement ────────────────────────────────────────────────────────────

    /// @inheritdoc IDepository
    function execute(CallRequest calldata req) external override {
        // 1. Deadline
        if (block.timestamp > req.deadline) revert Expired(req.deadline);

        // 2. Replay protection
        if (usedNonces[req.nonce]) revert NonceUsed(req.nonce);

        // 3. EIP-712 hash
        bytes32 structHash = keccak256(abi.encode(
            CALL_REQUEST_TYPEHASH,
            req.solver,
            req.token,
            req.amount,
            req.orderId,
            req.nonce,
            req.deadline
        ));
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", _DOMAIN_SEPARATOR, structHash));

        // 4. Signature recovery
        address signer = ecrecover(digest, req.v, req.r, req.s);
        if (signer == address(0) || signer != MPC_ALLOCATOR) revert InvalidSignature();

        // 5. Mark nonce — CEI pattern
        usedNonces[req.nonce] = true;

        // 6. Release funds
        if (req.token == address(0)) {
            _safeTransferETH(req.solver, req.amount);
        } else {
            _safeTransfer(req.token, req.solver, req.amount);
        }

        emit OrderFilled(req.orderId, req.solver, req.token, req.amount);
    }

    // ── Internal helpers ──────────────────────────────────────────────────────

    function _safeTransferFrom(address token, address from, address to, uint256 amount) internal {
        (bool ok, bytes memory data) = token.call(
            abi.encodeWithSelector(0x23b872dd, from, to, amount)
        );
        require(ok && (data.length == 0 || abi.decode(data, (bool))), "TRANSFER_FROM_FAILED");
    }

    function _safeTransfer(address token, address to, uint256 amount) internal {
        (bool ok, bytes memory data) = token.call(
            abi.encodeWithSelector(0xa9059cbb, to, amount)
        );
        require(ok && (data.length == 0 || abi.decode(data, (bool))), "TRANSFER_FAILED");
    }

    function _safeTransferETH(address to, uint256 amount) internal {
        (bool ok,) = to.call{value: amount}("");
        require(ok, "ETH_TRANSFER_FAILED");
    }

    /// @notice Expose domain separator for off-chain signing
    function DOMAIN_SEPARATOR() external view returns (bytes32) {
        return _DOMAIN_SEPARATOR;
    }

    receive() external payable {}
}
