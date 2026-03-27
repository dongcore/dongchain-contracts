// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

/// @title DongToken
/// @notice Native ERC-20 governance + utility token for Dong Chain
///         Features: capped supply, minter role, EIP-2612 permit, burn
contract DongToken {

    // ── ERC-20 Metadata ───────────────────────────────────────────────────────

    string  public constant name     = "Dong Token";
    string  public constant symbol   = "DONG";
    uint8   public constant decimals = 18;

    uint256 public constant MAX_SUPPLY = 1_000_000_000 * 1e18; // 1 billion DONG

    // ── EIP-2612 Permit ───────────────────────────────────────────────────────

    bytes32 public immutable DOMAIN_SEPARATOR;
    // keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)")
    bytes32 public constant PERMIT_TYPEHASH =
        0x6e71edae12b1b97f4d1f60370fef10105fa2faae0126114a169c64845d6126c9;

    mapping(address => uint256) public nonces;

    // ── State ─────────────────────────────────────────────────────────────────

    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    address public owner;
    mapping(address => bool) public minters;

    // ── Events ────────────────────────────────────────────────────────────────

    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Approval(address indexed owner_, address indexed spender, uint256 amount);
    event MinterSet(address indexed minter, bool enabled);

    // ── Errors ────────────────────────────────────────────────────────────────

    error NotOwner();
    error NotMinter();
    error CapExceeded();
    error InsufficientBalance();
    error InsufficientAllowance();
    error PermitExpired();
    error InvalidSig();
    error ZeroAddress();

    // ── Constructor ───────────────────────────────────────────────────────────

    constructor(address _owner) {
        require(_owner != address(0), "ZERO_ADDR");
        owner = _owner;

        DOMAIN_SEPARATOR = keccak256(abi.encode(
            keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
            keccak256(bytes("Dong Token")),
            keccak256(bytes("1")),
            block.chainid,
            address(this)
        ));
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

    // ── Mint / Burn ───────────────────────────────────────────────────────────

    function mint(address to, uint256 amount) external {
        if (!minters[msg.sender] && msg.sender != owner) revert NotMinter();
        if (totalSupply + amount > MAX_SUPPLY) revert CapExceeded();
        _mint(to, amount);
    }

    function burn(uint256 amount) external {
        _burn(msg.sender, amount);
    }

    function burnFrom(address from, uint256 amount) external {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            if (allowed < amount) revert InsufficientAllowance();
            allowance[from][msg.sender] = allowed - amount;
        }
        _burn(from, amount);
    }

    // ── EIP-2612 Permit ───────────────────────────────────────────────────────

    function permit(
        address owner_,
        address spender,
        uint256 value,
        uint256 deadline,
        uint8 v, bytes32 r, bytes32 s
    ) external {
        if (block.timestamp > deadline) revert PermitExpired();

        bytes32 digest = keccak256(abi.encodePacked(
            "\x19\x01",
            DOMAIN_SEPARATOR,
            keccak256(abi.encode(PERMIT_TYPEHASH, owner_, spender, value, nonces[owner_]++, deadline))
        ));

        address recovered = ecrecover(digest, v, r, s);
        if (recovered == address(0) || recovered != owner_) revert InvalidSig();

        allowance[owner_][spender] = value;
        emit Approval(owner_, spender, value);
    }

    // ── Owner Functions ───────────────────────────────────────────────────────

    function setMinter(address minter, bool enabled) external {
        if (msg.sender != owner) revert NotOwner();
        minters[minter] = enabled;
        emit MinterSet(minter, enabled);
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

    function _mint(address to, uint256 amount) internal {
        if (to == address(0)) revert ZeroAddress();
        unchecked {
            totalSupply     += amount;
            balanceOf[to]   += amount;
        }
        emit Transfer(address(0), to, amount);
    }

    function _burn(address from, uint256 amount) internal {
        if (balanceOf[from] < amount) revert InsufficientBalance();
        unchecked {
            balanceOf[from] -= amount;
            totalSupply     -= amount;
        }
        emit Transfer(from, address(0), amount);
    }
}
