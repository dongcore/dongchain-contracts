// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

/// @title GameCharacter
/// @notice ERC-721 NFT representing unique game characters on Dong Chain
///         Supports ERC-6551 token-bound accounts for on-chain inventory.
contract GameCharacter {

    // ── ERC-721 Metadata ──────────────────────────────────────────────────────

    string public name   = "Dong Chain Character";
    string public symbol = "DCHAR";

    // ── State ─────────────────────────────────────────────────────────────────

    uint256 public totalSupply;
    address public owner;
    mapping(address => bool) public minters;

    mapping(uint256 => address) public ownerOf;
    mapping(uint256 => address) public getApproved;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => bool)) public isApprovedForAll;
    mapping(uint256 => string)  private _tokenURI;

    // ── Character Attributes ──────────────────────────────────────────────────

    struct Attributes {
        uint8  level;
        uint16 power;
        uint16 defense;
        uint16 speed;
        uint8  rarity;   // 0=Common 1=Rare 2=Epic 3=Legendary
        string class;    // "Warrior","Mage","Rogue", etc.
    }

    mapping(uint256 => Attributes) public attributes;

    // ── ERC-6551 TBA Registry ─────────────────────────────────────────────────

    /// @notice ERC-6551 registry — set to enable token-bound accounts
    address public tbaRegistry;

    // ── Events ────────────────────────────────────────────────────────────────

    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);
    event Approval(address indexed owner_, address indexed approved, uint256 indexed tokenId);
    event ApprovalForAll(address indexed owner_, address indexed operator, bool approved);
    event CharacterMinted(uint256 indexed tokenId, address indexed to, uint8 rarity, string class_);
    event LevelUp(uint256 indexed tokenId, uint8 newLevel);

    // ── Errors ────────────────────────────────────────────────────────────────

    error NotOwner();
    error NotMinter();
    error NotAuthorized();
    error NonexistentToken();
    error AlreadyMinted();

    // ── Constructor ───────────────────────────────────────────────────────────

    constructor(address _owner) {
        require(_owner != address(0));
        owner = _owner;
    }

    // ── ERC-721 Core ──────────────────────────────────────────────────────────

    function tokenURI(uint256 tokenId) external view returns (string memory) {
        if (ownerOf[tokenId] == address(0)) revert NonexistentToken();
        return _tokenURI[tokenId];
    }

    function transferFrom(address from, address to, uint256 tokenId) public {
        if (ownerOf[tokenId] != from) revert NotAuthorized();
        if (!_isApprovedOrOwner(msg.sender, tokenId)) revert NotAuthorized();
        _transfer(from, to, tokenId);
    }

    function safeTransferFrom(address from, address to, uint256 tokenId) external {
        safeTransferFrom(from, to, tokenId, "");
    }

    function safeTransferFrom(address from, address to, uint256 tokenId, bytes memory data) public {
        transferFrom(from, to, tokenId);
        _checkOnERC721Received(from, to, tokenId, data);
    }

    function approve(address to, uint256 tokenId) external {
        address tokenOwner = ownerOf[tokenId];
        if (msg.sender != tokenOwner && !isApprovedForAll[tokenOwner][msg.sender])
            revert NotAuthorized();
        getApproved[tokenId] = to;
        emit Approval(tokenOwner, to, tokenId);
    }

    function setApprovalForAll(address operator, bool approved) external {
        isApprovedForAll[msg.sender][operator] = approved;
        emit ApprovalForAll(msg.sender, operator, approved);
    }

    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return
            interfaceId == 0x80ac58cd || // ERC721
            interfaceId == 0x5b5e139f || // ERC721Metadata
            interfaceId == 0x01ffc9a7;   // ERC165
    }

    // ── Mint ──────────────────────────────────────────────────────────────────

    function mint(
        address to,
        string calldata uri,
        uint8  level,
        uint16 power,
        uint16 defense,
        uint16 speed,
        uint8  rarity,
        string calldata class_
    ) external returns (uint256 tokenId) {
        if (!minters[msg.sender] && msg.sender != owner) revert NotMinter();

        tokenId = ++totalSupply;
        _mint(to, tokenId);

        _tokenURI[tokenId] = uri;
        attributes[tokenId] = Attributes(level, power, defense, speed, rarity, class_);

        emit CharacterMinted(tokenId, to, rarity, class_);
    }

    /// @notice Game contract can level-up a character
    function levelUp(uint256 tokenId, uint8 newLevel) external {
        if (!minters[msg.sender] && msg.sender != owner) revert NotMinter();
        if (ownerOf[tokenId] == address(0)) revert NonexistentToken();
        attributes[tokenId].level = newLevel;
        emit LevelUp(tokenId, newLevel);
    }

    // ── Owner Functions ───────────────────────────────────────────────────────

    function setMinter(address minter, bool enabled) external {
        if (msg.sender != owner) revert NotOwner();
        minters[minter] = enabled;
    }

    function setTBARegistry(address registry) external {
        if (msg.sender != owner) revert NotOwner();
        tbaRegistry = registry;
    }

    function transferOwnership(address newOwner) external {
        if (msg.sender != owner) revert NotOwner();
        require(newOwner != address(0));
        owner = newOwner;
    }

    // ── Internal ──────────────────────────────────────────────────────────────

    function _mint(address to, uint256 tokenId) internal {
        require(to != address(0));
        ownerOf[tokenId] = to;
        unchecked { balanceOf[to]++; }
        emit Transfer(address(0), to, tokenId);
    }

    function _transfer(address from, address to, uint256 tokenId) internal {
        require(to != address(0));
        unchecked {
            balanceOf[from]--;
            balanceOf[to]++;
        }
        delete getApproved[tokenId];
        ownerOf[tokenId] = to;
        emit Transfer(from, to, tokenId);
    }

    function _isApprovedOrOwner(address spender, uint256 tokenId) internal view returns (bool) {
        address tokenOwner = ownerOf[tokenId];
        return (
            spender == tokenOwner ||
            isApprovedForAll[tokenOwner][spender] ||
            getApproved[tokenId] == spender
        );
    }

    function _checkOnERC721Received(address from, address to, uint256 tokenId, bytes memory data) internal {
        if (to.code.length > 0) {
            try IERC721Receiver(to).onERC721Received(msg.sender, from, tokenId, data) returns (bytes4 retval) {
                require(retval == IERC721Receiver.onERC721Received.selector, "ERC721: transfer rejected");
            } catch {
                revert("ERC721: non-receiver");
            }
        }
    }
}

interface IERC721Receiver {
    function onERC721Received(address operator, address from, uint256 tokenId, bytes calldata data)
        external returns (bytes4);
}
