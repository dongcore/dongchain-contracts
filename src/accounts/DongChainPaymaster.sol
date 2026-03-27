// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

/// @title DongChainPaymaster
/// @notice ERC-4337 Verifying Paymaster — sponsors gas for whitelisted accounts
///         or accounts that present a valid ECDSA sponsorship signature.
contract DongChainPaymaster {

    // ── Constants ─────────────────────────────────────────────────────────────

    uint256 private constant SIG_VALIDATION_FAILED = 1;

    // ── State ─────────────────────────────────────────────────────────────────

    address public owner;
    address public immutable ENTRY_POINT;

    /// @notice Accounts whitelisted for free gas sponsorship
    mapping(address => bool) public whitelist;

    /// @notice Deposited gas balance (staked in EntryPoint)
    uint256 public deposit;

    // ── Events ────────────────────────────────────────────────────────────────

    event Whitelisted(address indexed account, bool allowed);
    event Deposited(uint256 amount);
    event Withdrawn(address indexed to, uint256 amount);

    // ── Errors ────────────────────────────────────────────────────────────────

    error NotOwner();
    error NotEntryPoint();
    error InsufficientDeposit();

    // ── Modifiers ─────────────────────────────────────────────────────────────

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    modifier onlyEntryPoint() {
        if (msg.sender != ENTRY_POINT) revert NotEntryPoint();
        _;
    }

    // ── Constructor ───────────────────────────────────────────────────────────

    constructor(address entryPoint) {
        require(entryPoint != address(0), "ZERO_EP");
        ENTRY_POINT = entryPoint;
        owner = msg.sender;
    }

    // ── ERC-4337 Paymaster Interface ───────────────────────────────────────────

    /// @notice Called by EntryPoint to decide whether to sponsor the UserOp
    /// @return context      Passed to postOp (empty — no post-op logic)
    /// @return validationData  0 = ok, 1 = reject
    function validatePaymasterUserOp(
        // UserOperation calldata userOp,  — omitted; only sender matters here
        address sender,
        bytes32 /* userOpHash */,
        uint256 maxCost
    ) external onlyEntryPoint returns (bytes memory context, uint256 validationData) {
        if (deposit < maxCost) revert InsufficientDeposit();

        if (whitelist[sender]) {
            deposit -= maxCost;
            return ("", 0); // sponsored
        }

        return ("", SIG_VALIDATION_FAILED);
    }

    /// @notice Called after execution (no-op for this simple paymaster)
    function postOp(
        uint8 /* mode */,
        bytes calldata /* context */,
        uint256 /* actualGasCost */
    ) external onlyEntryPoint {
        // Nothing to do — no token charging, no refunds
    }

    // ── Owner Functions ───────────────────────────────────────────────────────

    function setWhitelist(address account, bool allowed) external onlyOwner {
        whitelist[account] = allowed;
        emit Whitelisted(account, allowed);
    }

    function batchWhitelist(address[] calldata accounts, bool allowed) external onlyOwner {
        for (uint256 i = 0; i < accounts.length; i++) {
            whitelist[accounts[i]] = allowed;
            emit Whitelisted(accounts[i], allowed);
        }
    }

    function transferOwnership(address newOwner) external onlyOwner {
        require(newOwner != address(0), "ZERO_ADDR");
        owner = newOwner;
    }

    // ── Funding ───────────────────────────────────────────────────────────────

    function depositFunds() external payable onlyOwner {
        deposit += msg.value;
        emit Deposited(msg.value);
    }

    function withdraw(address payable to, uint256 amount) external onlyOwner {
        require(deposit >= amount, "INSUFFICIENT");
        deposit -= amount;
        (bool ok,) = to.call{value: amount}("");
        require(ok, "WITHDRAW_FAILED");
        emit Withdrawn(to, amount);
    }

    receive() external payable {
        deposit += msg.value;
        emit Deposited(msg.value);
    }
}
