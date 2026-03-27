// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

/// @title RWAToken
/// @notice ERC-20 token representing fractional ownership of a Real World Asset
///         tokenized on Dong Chain via OmniCore Bitcoin Layer-0.
///         Transfers are restricted to KYC-verified addresses (compliance layer).
///         Dividends/yields can be distributed pro-rata via the distribute() function.
contract RWAToken {

    // ── ERC-20 Metadata ───────────────────────────────────────────────────────

    string  public name;
    string  public symbol;
    uint8   public constant decimals = 6; // USDC-style precision for RWA amounts

    // ── Asset Metadata ────────────────────────────────────────────────────────

    /// @notice Human-readable asset description (e.g. "Manhattan Office Tower A")
    string  public assetDescription;

    /// @notice Valuation in USD cents (set by issuer)
    uint256 public valuationUSDCents;

    /// @notice OmniCore Bitcoin property ID backing this token
    uint32  public immutable OMNI_PROPERTY_ID;

    /// @notice Total fractional shares
    uint256 public constant TOTAL_SHARES = 1_000_000 * 1e6; // 1M shares, 6 decimals

    // ── State ─────────────────────────────────────────────────────────────────

    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    address public owner;
    address public complianceOfficer;

    /// @notice KYC/AML whitelist — only verified addresses can hold/transfer
    mapping(address => bool) public verified;

    /// @notice Dividend tracking (wei per share, scaled by 1e18)
    uint256 public dividendPerShare;
    mapping(address => uint256) public dividendDebt;
    mapping(address => uint256) public pendingDividends;

    // ── Events ────────────────────────────────────────────────────────────────

    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Approval(address indexed owner_, address indexed spender, uint256 amount);
    event VerificationUpdated(address indexed account, bool verified_);
    event DividendDistributed(uint256 totalAmount, uint256 perShare);
    event DividendClaimed(address indexed account, uint256 amount);
    event ValuationUpdated(uint256 newValuationUSDCents);

    // ── Errors ────────────────────────────────────────────────────────────────

    error NotOwner();
    error NotCompliance();
    error NotVerified();
    error InsufficientBalance();
    error InsufficientAllowance();
    error ZeroAddress();
    error CapExceeded();
    error NoDividend();

    // ── Constructor ───────────────────────────────────────────────────────────

    constructor(
        string memory _name,
        string memory _symbol,
        string memory _assetDescription,
        uint256 _valuationUSDCents,
        uint32  _omniPropertyId,
        address _owner,
        address _complianceOfficer
    ) {
        require(_owner != address(0) && _complianceOfficer != address(0));
        name               = _name;
        symbol             = _symbol;
        assetDescription   = _assetDescription;
        valuationUSDCents  = _valuationUSDCents;
        OMNI_PROPERTY_ID   = _omniPropertyId;
        owner              = _owner;
        complianceOfficer  = _complianceOfficer;
    }

    // ── ERC-20 Core (compliance-gated) ────────────────────────────────────────

    function transfer(address to, uint256 amount) external returns (bool) {
        if (!verified[msg.sender] || !verified[to]) revert NotVerified();
        _transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        if (!verified[from] || !verified[to]) revert NotVerified();
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            if (allowed < amount) revert InsufficientAllowance();
            allowance[from][msg.sender] = allowed - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    // ── Issuance ──────────────────────────────────────────────────────────────

    /// @notice Issue RWA tokens to a verified investor
    function issue(address to, uint256 amount) external {
        if (msg.sender != owner) revert NotOwner();
        if (!verified[to]) revert NotVerified();
        if (totalSupply + amount > TOTAL_SHARES) revert CapExceeded();

        _settleDividend(to);
        unchecked {
            totalSupply   += amount;
            balanceOf[to] += amount;
        }
        dividendDebt[to] = dividendPerShare;
        emit Transfer(address(0), to, amount);
    }

    /// @notice Redeem tokens (regulatory buy-back or exit)
    function redeem(address from, uint256 amount) external {
        if (msg.sender != owner) revert NotOwner();
        if (balanceOf[from] < amount) revert InsufficientBalance();

        _settleDividend(from);
        unchecked {
            balanceOf[from] -= amount;
            totalSupply     -= amount;
        }
        emit Transfer(from, address(0), amount);
    }

    // ── Dividends ─────────────────────────────────────────────────────────────

    /// @notice Distribute native token yield pro-rata to all holders
    function distribute() external payable {
        require(msg.value > 0, "ZERO_VALUE");
        require(totalSupply > 0, "NO_SUPPLY");

        uint256 perShare = (msg.value * 1e18) / totalSupply;
        dividendPerShare += perShare;
        emit DividendDistributed(msg.value, perShare);
    }

    /// @notice Claim accrued dividends
    function claimDividend() external {
        _settleDividend(msg.sender);
        uint256 amount = pendingDividends[msg.sender];
        if (amount == 0) revert NoDividend();
        pendingDividends[msg.sender] = 0;

        (bool ok,) = payable(msg.sender).call{value: amount}("");
        require(ok, "DIVIDEND_TRANSFER_FAILED");
        emit DividendClaimed(msg.sender, amount);
    }

    /// @notice View pending dividends for an account
    function pendingDividend(address account) external view returns (uint256) {
        uint256 owed = ((dividendPerShare - dividendDebt[account]) * balanceOf[account]) / 1e18;
        return pendingDividends[account] + owed;
    }

    // ── Compliance ────────────────────────────────────────────────────────────

    function setVerified(address account, bool isVerified) external {
        if (msg.sender != complianceOfficer && msg.sender != owner) revert NotCompliance();
        verified[account] = isVerified;
        emit VerificationUpdated(account, isVerified);
    }

    function batchVerify(address[] calldata accounts, bool isVerified) external {
        if (msg.sender != complianceOfficer && msg.sender != owner) revert NotCompliance();
        for (uint256 i = 0; i < accounts.length; i++) {
            verified[accounts[i]] = isVerified;
            emit VerificationUpdated(accounts[i], isVerified);
        }
    }

    // ── Owner Functions ───────────────────────────────────────────────────────

    function updateValuation(uint256 newValuationUSDCents) external {
        if (msg.sender != owner) revert NotOwner();
        valuationUSDCents = newValuationUSDCents;
        emit ValuationUpdated(newValuationUSDCents);
    }

    function setComplianceOfficer(address newOfficer) external {
        if (msg.sender != owner) revert NotOwner();
        require(newOfficer != address(0));
        complianceOfficer = newOfficer;
    }

    function transferOwnership(address newOwner) external {
        if (msg.sender != owner) revert NotOwner();
        require(newOwner != address(0));
        owner = newOwner;
    }

    // ── Internal ──────────────────────────────────────────────────────────────

    function _transfer(address from, address to, uint256 amount) internal {
        if (to == address(0)) revert ZeroAddress();
        if (balanceOf[from] < amount) revert InsufficientBalance();

        _settleDividend(from);
        _settleDividend(to);

        unchecked {
            balanceOf[from] -= amount;
            balanceOf[to]   += amount;
        }

        dividendDebt[from] = dividendPerShare;
        dividendDebt[to]   = dividendPerShare;

        emit Transfer(from, to, amount);
    }

    function _settleDividend(address account) internal {
        if (balanceOf[account] > 0) {
            uint256 owed = ((dividendPerShare - dividendDebt[account]) * balanceOf[account]) / 1e18;
            pendingDividends[account] += owed;
        }
        dividendDebt[account] = dividendPerShare;
    }

    receive() external payable {
        // Accept ETH for dividend distribution
    }
}
