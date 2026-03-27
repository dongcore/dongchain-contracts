// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

import {IAccount, UserOperation} from "../interfaces/IAccount.sol";

/// @title DongChainSmartAccount
/// @notice ERC-4337 Smart Account with ECDSA, session keys, and batch execution
contract DongChainSmartAccount is IAccount {

    // ── Constants ─────────────────────────────────────────────────────────────

    uint256 private constant SIG_VALIDATION_FAILED = 1;

    // ── State ─────────────────────────────────────────────────────────────────

    address public owner;
    address public immutable ENTRY_POINT;

    struct SessionKey {
        bool    active;
        uint256 validUntil;
        uint256 spendLimit;
        uint256 amountSpent;
    }

    /// @notice Registered session keys: key address => session data
    mapping(address => SessionKey) public sessionKeys;

    /// @notice Allowed function selectors per session key
    mapping(address => mapping(bytes4 => bool)) public allowedSelectors;

    /// @notice Allowed target contracts per session key
    mapping(address => mapping(address => bool)) public allowedTargets;

    // ── Events ────────────────────────────────────────────────────────────────

    event SessionKeyRegistered(address indexed key, uint256 validUntil, uint256 spendLimit);
    event SessionKeyRevoked(address indexed key);
    event Executed(address indexed target, uint256 value, bytes data);

    // ── Errors ────────────────────────────────────────────────────────────────

    error NotOwnerOrEntryPoint();
    error NotEntryPoint();
    error SessionExpired();
    error SpendLimitExceeded();
    error TargetNotAllowed();
    error SelectorNotAllowed();
    error SessionNotActive();

    // ── Modifiers ─────────────────────────────────────────────────────────────

    modifier onlyOwnerOrEntryPoint() {
        if (msg.sender != owner && msg.sender != ENTRY_POINT) revert NotOwnerOrEntryPoint();
        _;
    }

    modifier onlyEntryPoint() {
        if (msg.sender != ENTRY_POINT) revert NotEntryPoint();
        _;
    }

    // ── Constructor ───────────────────────────────────────────────────────────

    constructor(address _owner, address _entryPoint) {
        owner = _owner;
        ENTRY_POINT = _entryPoint;
    }

    // ── ERC-4337 ──────────────────────────────────────────────────────────────

    /// @inheritdoc IAccount
    function validateUserOp(
        UserOperation calldata userOp,
        bytes32 userOpHash,
        uint256 missingAccountFunds
    ) external override onlyEntryPoint returns (uint256 validationData) {
        // Prepay entry point if needed
        if (missingAccountFunds > 0) {
            (bool ok,) = payable(ENTRY_POINT).call{value: missingAccountFunds}("");
            (ok); // ignore return
        }

        // Recover signer from EIP-191 personal_sign hash
        bytes32 hash = _toEthSignedMessageHash(userOpHash);
        address signer = _recover(hash, userOp.signature);

        if (signer == owner) return 0; // valid

        // Check session key
        if (sessionKeys[signer].active) {
            SessionKey storage sk = sessionKeys[signer];
            if (block.timestamp > sk.validUntil) return SIG_VALIDATION_FAILED;
            return 0;
        }

        return SIG_VALIDATION_FAILED;
    }

    // ── Execution ─────────────────────────────────────────────────────────────

    /// @notice Execute a single call — called by EntryPoint after validation
    function execute(
        address target,
        uint256 value,
        bytes calldata data
    ) external onlyOwnerOrEntryPoint {
        _call(target, value, data);
        emit Executed(target, value, data);
    }

    /// @notice Execute multiple calls atomically
    function executeBatch(
        address[] calldata targets,
        uint256[] calldata values,
        bytes[] calldata datas
    ) external onlyOwnerOrEntryPoint {
        require(targets.length == values.length && targets.length == datas.length, "LENGTH_MISMATCH");
        for (uint256 i = 0; i < targets.length; i++) {
            _call(targets[i], values[i], datas[i]);
        }
    }

    /// @notice Execute via session key (bounded authorization)
    function executeViaSessionKey(
        address sessionKey,
        address target,
        uint256 value,
        bytes calldata data
    ) external {
        SessionKey storage sk = sessionKeys[sessionKey];
        if (!sk.active)                        revert SessionNotActive();
        if (block.timestamp > sk.validUntil)   revert SessionExpired();
        if (!allowedTargets[sessionKey][target]) revert TargetNotAllowed();

        bytes4 selector = data.length >= 4 ? bytes4(data[:4]) : bytes4(0);
        if (!allowedSelectors[sessionKey][selector]) revert SelectorNotAllowed();

        if (sk.amountSpent + value > sk.spendLimit) revert SpendLimitExceeded();
        sk.amountSpent += value;

        _call(target, value, data);
    }

    // ── Session Keys ──────────────────────────────────────────────────────────

    /// @notice Register a bounded session key for gaming/dApp use
    /// @param key          The temporary key address (generated client-side)
    /// @param validHours   Session duration in hours (max 168 = 7 days)
    /// @param selectors    Allowed function selectors
    /// @param spendLimit   Maximum native token spend for this session
    /// @param targets      Allowed contract addresses
    function registerSessionKey(
        address key,
        uint256 validHours,
        bytes4[] calldata selectors,
        uint256 spendLimit,
        address[] calldata targets
    ) external onlyOwnerOrEntryPoint {
        require(validHours <= 168, "MAX_7_DAYS");
        uint256 validUntil = block.timestamp + (validHours * 1 hours);

        sessionKeys[key] = SessionKey({
            active:      true,
            validUntil:  validUntil,
            spendLimit:  spendLimit,
            amountSpent: 0
        });

        for (uint256 i = 0; i < selectors.length; i++) {
            allowedSelectors[key][selectors[i]] = true;
        }
        for (uint256 i = 0; i < targets.length; i++) {
            allowedTargets[key][targets[i]] = true;
        }

        emit SessionKeyRegistered(key, validUntil, spendLimit);
    }

    /// @notice Revoke a session key immediately
    function revokeSessionKey(address key) external onlyOwnerOrEntryPoint {
        sessionKeys[key].active = false;
        emit SessionKeyRevoked(key);
    }

    // ── Ownership ─────────────────────────────────────────────────────────────

    function transferOwnership(address newOwner) external onlyOwnerOrEntryPoint {
        require(newOwner != address(0), "ZERO_ADDR");
        owner = newOwner;
    }

    // ── Internal ──────────────────────────────────────────────────────────────

    function _call(address target, uint256 value, bytes memory data) internal {
        (bool ok, bytes memory result) = target.call{value: value}(data);
        if (!ok) {
            assembly { revert(add(result, 32), mload(result)) }
        }
    }

    function _toEthSignedMessageHash(bytes32 hash) internal pure returns (bytes32) {
        return keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", hash));
    }

    function _recover(bytes32 hash, bytes memory sig) internal pure returns (address) {
        if (sig.length != 65) return address(0);
        bytes32 r; bytes32 s; uint8 v;
        assembly {
            r := mload(add(sig, 32))
            s := mload(add(sig, 64))
            v := byte(0, mload(add(sig, 96)))
        }
        return ecrecover(hash, v, r, s);
    }

    receive() external payable {}
}
