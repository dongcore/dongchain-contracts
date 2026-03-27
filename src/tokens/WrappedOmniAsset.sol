// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

/// @title WrappedOmniAsset
/// @notice ERC-20 wrapper for assets bridged from OmniCore (Bitcoin Layer-0)
///         Each instance represents one OmniCore property ID bridged via BitVM2.
///         Only the MPC Bridge can mint (peg-in) or burn (peg-out).
contract WrappedOmniAsset {

    // ── ERC-20 Metadata ───────────────────────────────────────────────────────

    string  public name;
    string  public symbol;
    uint8   public immutable decimals;

    /// @notice OmniCore property ID this token represents
    uint32  public immutable OMNI_PROPERTY_ID;

    // ── State ─────────────────────────────────────────────────────────────────

    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    /// @notice The BitVM2 bridge contract / MPC multisig allowed to mint/burn
    address public bridge;
    address public owner;

    // ── Events ────────────────────────────────────────────────────────────────

    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Approval(address indexed owner_, address indexed spender, uint256 amount);
    event PegIn(address indexed to, uint256 amount, bytes32 btcTxId);
    event PegOut(address indexed from, uint256 amount, string btcAddress);
    event BridgeUpdated(address indexed newBridge);

    // ── Errors ────────────────────────────────────────────────────────────────

    error NotBridge();
    error NotOwner();
    error InsufficientBalance();
    error InsufficientAllowance();
    error ZeroAddress();

    // ── Constructor ───────────────────────────────────────────────────────────

    constructor(
        string memory _name,
        string memory _symbol,
        uint8  _decimals,
        uint32 _omniPropertyId,
        address _bridge
    ) {
        require(_bridge != address(0), "ZERO_BRIDGE");
        name             = _name;
        symbol           = _symbol;
        decimals         = _decimals;
        OMNI_PROPERTY_ID = _omniPropertyId;
        bridge           = _bridge;
        owner            = msg.sender;
    }

    // ── Bridge Functions ──────────────────────────────────────────────────────

    /// @notice Mint wrapped tokens after a confirmed Bitcoin peg-in
    /// @param to       Recipient on Dong Chain
    /// @param amount   Amount to mint (in base units)
    /// @param btcTxId  Bitcoin transaction ID of the peg-in (for audit trail)
    function pegIn(address to, uint256 amount, bytes32 btcTxId) external {
        if (msg.sender != bridge) revert NotBridge();
        if (to == address(0)) revert ZeroAddress();
        unchecked {
            totalSupply   += amount;
            balanceOf[to] += amount;
        }
        emit Transfer(address(0), to, amount);
        emit PegIn(to, amount, btcTxId);
    }

    /// @notice Burn wrapped tokens to initiate a Bitcoin peg-out
    /// @param from       Token holder initiating the peg-out
    /// @param amount     Amount to burn
    /// @param btcAddress Bitcoin destination address (bech32 string)
    function pegOut(address from, uint256 amount, string calldata btcAddress) external {
        if (msg.sender != bridge) revert NotBridge();
        if (balanceOf[from] < amount) revert InsufficientBalance();
        unchecked {
            balanceOf[from] -= amount;
            totalSupply     -= amount;
        }
        emit Transfer(from, address(0), amount);
        emit PegOut(from, amount, btcAddress);
    }

    // ── ERC-20 Core ───────────────────────────────────────────────────────────

    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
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

    // ── Owner Functions ───────────────────────────────────────────────────────

    function setBridge(address newBridge) external {
        if (msg.sender != owner) revert NotOwner();
        require(newBridge != address(0), "ZERO_ADDR");
        bridge = newBridge;
        emit BridgeUpdated(newBridge);
    }

    function transferOwnership(address newOwner) external {
        if (msg.sender != owner) revert NotOwner();
        require(newOwner != address(0), "ZERO_ADDR");
        owner = newOwner;
    }

    // ── Internal ──────────────────────────────────────────────────────────────

    function _transfer(address from, address to, uint256 amount) internal {
        if (to == address(0)) revert ZeroAddress();
        if (balanceOf[from] < amount) revert InsufficientBalance();
        unchecked {
            balanceOf[from] -= amount;
            balanceOf[to]   += amount;
        }
        emit Transfer(from, to, amount);
    }
}
