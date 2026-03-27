// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

/// @title GameItems
/// @notice ERC-1155 multi-token for fungible and non-fungible game items on Dong Chain
///         Token IDs 0–999: consumables (fungible)
///         Token IDs 1000+: unique equipment (semi-fungible)
contract GameItems {

    // ── State ─────────────────────────────────────────────────────────────────

    address public owner;
    mapping(address => bool) public minters;

    // id => owner => balance
    mapping(uint256 => mapping(address => uint256)) public balanceOf;
    // owner => operator => approved
    mapping(address => mapping(address => bool)) public isApprovedForAll;

    string private _uri; // base URI template: "{id}" replaced client-side

    // Item metadata stored on-chain (minimal)
    struct ItemMeta {
        string name;
        uint8  itemType; // 0=consumable 1=weapon 2=armor 3=accessory
        uint16 rarity;   // 0-10000 (basis points, 10000=guaranteed)
        bool   tradeable;
    }
    mapping(uint256 => ItemMeta) public items;
    uint256 public nextItemId = 1000; // for unique equipment

    // ── Events ────────────────────────────────────────────────────────────────

    event TransferSingle(address indexed operator, address indexed from, address indexed to, uint256 id, uint256 value);
    event TransferBatch(address indexed operator, address indexed from, address indexed to, uint256[] ids, uint256[] values);
    event ApprovalForAll(address indexed account, address indexed operator, bool approved);
    event URI(string value, uint256 indexed id);
    event ItemDefined(uint256 indexed id, string name, uint8 itemType);

    // ── Errors ────────────────────────────────────────────────────────────────

    error NotOwner();
    error NotMinter();
    error NotAuthorized();
    error LengthMismatch();
    error InsufficientBalance();
    error NonTradeable();

    // ── Constructor ───────────────────────────────────────────────────────────

    constructor(address _owner, string memory baseUri) {
        require(_owner != address(0));
        owner = _owner;
        _uri  = baseUri;
    }

    // ── ERC-1155 Core ─────────────────────────────────────────────────────────

    function uri(uint256 /* id */) external view returns (string memory) {
        return _uri;
    }

    function balanceOfBatch(
        address[] calldata accounts,
        uint256[] calldata ids
    ) external view returns (uint256[] memory bals) {
        if (accounts.length != ids.length) revert LengthMismatch();
        bals = new uint256[](accounts.length);
        for (uint256 i = 0; i < accounts.length; i++) {
            bals[i] = balanceOf[ids[i]][accounts[i]];
        }
    }

    function setApprovalForAll(address operator, bool approved) external {
        isApprovedForAll[msg.sender][operator] = approved;
        emit ApprovalForAll(msg.sender, operator, approved);
    }

    function safeTransferFrom(
        address from, address to, uint256 id, uint256 amount, bytes calldata data
    ) external {
        if (msg.sender != from && !isApprovedForAll[from][msg.sender]) revert NotAuthorized();
        if (!items[id].tradeable && items[id].itemType != 0) revert NonTradeable();
        _transfer(from, to, id, amount);
        _checkReceiver(msg.sender, from, to, id, amount, data);
        emit TransferSingle(msg.sender, from, to, id, amount);
    }

    function safeBatchTransferFrom(
        address from, address to,
        uint256[] calldata ids,
        uint256[] calldata amounts,
        bytes calldata data
    ) external {
        if (msg.sender != from && !isApprovedForAll[from][msg.sender]) revert NotAuthorized();
        if (ids.length != amounts.length) revert LengthMismatch();
        for (uint256 i = 0; i < ids.length; i++) {
            if (!items[ids[i]].tradeable && items[ids[i]].itemType != 0) revert NonTradeable();
            _transfer(from, to, ids[i], amounts[i]);
        }
        emit TransferBatch(msg.sender, from, to, ids, amounts);
        _checkBatchReceiver(msg.sender, from, to, ids, amounts, data);
    }

    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return
            interfaceId == 0xd9b67a26 || // ERC1155
            interfaceId == 0x0e89341c || // ERC1155MetadataURI
            interfaceId == 0x01ffc9a7;   // ERC165
    }

    // ── Mint ──────────────────────────────────────────────────────────────────

    function mint(address to, uint256 id, uint256 amount) external {
        if (!minters[msg.sender] && msg.sender != owner) revert NotMinter();
        _mint(to, id, amount);
    }

    function mintBatch(address to, uint256[] calldata ids, uint256[] calldata amounts) external {
        if (!minters[msg.sender] && msg.sender != owner) revert NotMinter();
        if (ids.length != amounts.length) revert LengthMismatch();
        for (uint256 i = 0; i < ids.length; i++) {
            _mint(to, ids[i], amounts[i]);
        }
        emit TransferBatch(msg.sender, address(0), to, ids, amounts);
    }

    function burn(address from, uint256 id, uint256 amount) external {
        if (msg.sender != from && !isApprovedForAll[from][msg.sender]) revert NotAuthorized();
        if (balanceOf[id][from] < amount) revert InsufficientBalance();
        unchecked { balanceOf[id][from] -= amount; }
        emit TransferSingle(msg.sender, from, address(0), id, amount);
    }

    // ── Item Registry ─────────────────────────────────────────────────────────

    /// @notice Define a new consumable item type (id 0–999 reserved, owner assigns)
    function defineItem(
        uint256 id,
        string calldata itemName,
        uint8  itemType,
        uint16 rarity,
        bool   tradeable
    ) external {
        if (msg.sender != owner) revert NotOwner();
        items[id] = ItemMeta(itemName, itemType, rarity, tradeable);
        emit ItemDefined(id, itemName, itemType);
    }

    // ── Owner Functions ───────────────────────────────────────────────────────

    function setMinter(address minter, bool enabled) external {
        if (msg.sender != owner) revert NotOwner();
        minters[minter] = enabled;
    }

    function setURI(string calldata newUri) external {
        if (msg.sender != owner) revert NotOwner();
        _uri = newUri;
    }

    function transferOwnership(address newOwner) external {
        if (msg.sender != owner) revert NotOwner();
        require(newOwner != address(0));
        owner = newOwner;
    }

    // ── Internal ──────────────────────────────────────────────────────────────

    function _mint(address to, uint256 id, uint256 amount) internal {
        require(to != address(0));
        unchecked { balanceOf[id][to] += amount; }
        emit TransferSingle(msg.sender, address(0), to, id, amount);
    }

    function _transfer(address from, address to, uint256 id, uint256 amount) internal {
        require(to != address(0));
        if (balanceOf[id][from] < amount) revert InsufficientBalance();
        unchecked {
            balanceOf[id][from] -= amount;
            balanceOf[id][to]   += amount;
        }
    }

    function _checkReceiver(
        address operator, address from, address to,
        uint256 id, uint256 amount, bytes memory data
    ) internal {
        if (to.code.length > 0) {
            try IERC1155Receiver(to).onERC1155Received(operator, from, id, amount, data)
                returns (bytes4 ret)
            {
                require(ret == IERC1155Receiver.onERC1155Received.selector, "ERC1155: rejected");
            } catch { revert("ERC1155: non-receiver"); }
        }
    }

    function _checkBatchReceiver(
        address operator, address from, address to,
        uint256[] memory ids, uint256[] memory amounts, bytes memory data
    ) internal {
        if (to.code.length > 0) {
            try IERC1155Receiver(to).onERC1155BatchReceived(operator, from, ids, amounts, data)
                returns (bytes4 ret)
            {
                require(ret == IERC1155Receiver.onERC1155BatchReceived.selector, "ERC1155: rejected");
            } catch { revert("ERC1155: non-receiver"); }
        }
    }
}

interface IERC1155Receiver {
    function onERC1155Received(address, address, uint256, uint256, bytes calldata) external returns (bytes4);
    function onERC1155BatchReceived(address, address, uint256[] calldata, uint256[] calldata, bytes calldata) external returns (bytes4);
}
