// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {DongToken}       from "../src/tokens/DongToken.sol";
import {WrappedOmniAsset} from "../src/tokens/WrappedOmniAsset.sol";
import {GameCharacter}   from "../src/tokens/GameCharacter.sol";
import {GameItems}       from "../src/tokens/GameItems.sol";
import {RWAToken}        from "../src/tokens/RWAToken.sol";

contract DongTokenTest is Test {

    DongToken token;
    address   owner   = makeAddr("owner");
    address   alice   = makeAddr("alice");
    address   bob     = makeAddr("bob");
    address   minter  = makeAddr("minter");

    function setUp() public {
        token = new DongToken(owner);
    }

    function test_metadata() public view {
        assertEq(token.name(),     "Dong Token");
        assertEq(token.symbol(),   "DONG");
        assertEq(token.decimals(), 18);
        assertEq(token.MAX_SUPPLY(), 1_000_000_000 * 1e18);
    }

    function test_ownerCanMint() public {
        vm.prank(owner);
        token.mint(alice, 1000e18);
        assertEq(token.balanceOf(alice), 1000e18);
        assertEq(token.totalSupply(),    1000e18);
    }

    function test_minterCanMint() public {
        vm.prank(owner);
        token.setMinter(minter, true);

        vm.prank(minter);
        token.mint(alice, 500e18);
        assertEq(token.balanceOf(alice), 500e18);
    }

    function test_strangerCannotMint() public {
        vm.prank(alice);
        vm.expectRevert(DongToken.NotMinter.selector);
        token.mint(alice, 1e18);
    }

    function test_capEnforced() public {
        uint256 cap = token.MAX_SUPPLY();
        vm.startPrank(owner);
        vm.expectRevert(DongToken.CapExceeded.selector);
        token.mint(alice, cap + 1);
        vm.stopPrank();
    }

    function test_transfer() public {
        vm.prank(owner);
        token.mint(alice, 100e18);

        vm.prank(alice);
        token.transfer(bob, 40e18);

        assertEq(token.balanceOf(alice), 60e18);
        assertEq(token.balanceOf(bob),   40e18);
    }

    function test_burn() public {
        vm.prank(owner);
        token.mint(alice, 100e18);

        vm.prank(alice);
        token.burn(30e18);
        assertEq(token.balanceOf(alice), 70e18);
        assertEq(token.totalSupply(),    70e18);
    }

    function test_permit() public {
        vm.prank(owner);
        token.mint(alice, 100e18);

        uint256 alicePk = 0xA11CE;
        address aliceAddr = vm.addr(alicePk);
        vm.prank(owner);
        token.mint(aliceAddr, 50e18);

        uint256 deadline = block.timestamp + 1 hours;
        bytes32 digest = keccak256(abi.encodePacked(
            "\x19\x01",
            token.DOMAIN_SEPARATOR(),
            keccak256(abi.encode(
                token.PERMIT_TYPEHASH(),
                aliceAddr, bob, uint256(50e18), token.nonces(aliceAddr), deadline
            ))
        ));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePk, digest);

        token.permit(aliceAddr, bob, 50e18, deadline, v, r, s);
        assertEq(token.allowance(aliceAddr, bob), 50e18);
    }

    function testFuzz_transferRoundtrip(uint96 amount) public {
        vm.assume(amount > 0 && amount <= token.MAX_SUPPLY());
        vm.prank(owner);
        token.mint(alice, amount);

        vm.prank(alice);
        token.transfer(bob, amount);
        assertEq(token.balanceOf(bob), amount);
    }
}

contract WrappedOmniAssetTest is Test {

    WrappedOmniAsset wrapped;
    address bridge = makeAddr("bridge");
    address alice  = makeAddr("alice");

    function setUp() public {
        wrapped = new WrappedOmniAsset("Wrapped USDT (OmniCore)", "wUSDT", 6, 31, bridge);
    }

    function test_pegIn() public {
        bytes32 btcTx = keccak256("btctx1");
        vm.prank(bridge);
        wrapped.pegIn(alice, 1000e6, btcTx);
        assertEq(wrapped.balanceOf(alice), 1000e6);
        assertEq(wrapped.totalSupply(),    1000e6);
    }

    function test_pegOut() public {
        bytes32 btcTx = keccak256("btctx2");
        vm.prank(bridge);
        wrapped.pegIn(alice, 500e6, btcTx);

        vm.prank(bridge);
        wrapped.pegOut(alice, 200e6, "bc1qexample");
        assertEq(wrapped.balanceOf(alice), 300e6);
        assertEq(wrapped.totalSupply(),    300e6);
    }

    function test_onlyBridgeCanPegIn() public {
        vm.expectRevert(WrappedOmniAsset.NotBridge.selector);
        wrapped.pegIn(alice, 1e6, bytes32(0));
    }
}

contract GameCharacterTest is Test {

    GameCharacter nft;
    address owner  = makeAddr("owner");
    address minter = makeAddr("minter");
    address alice  = makeAddr("alice");
    address bob    = makeAddr("bob");

    function setUp() public {
        nft = new GameCharacter(owner);
        vm.prank(owner);
        nft.setMinter(minter, true);
    }

    function test_mint() public {
        vm.prank(minter);
        uint256 id = nft.mint(alice, "ipfs://char1", 1, 100, 80, 90, 2, "Mage");

        assertEq(nft.ownerOf(id), alice);
        assertEq(nft.balanceOf(alice), 1);
        assertEq(nft.totalSupply(), 1);

        (uint8 level, uint16 power,,,,) = nft.attributes(id);
        assertEq(level, 1);
        assertEq(power, 100);
    }

    function test_transfer() public {
        vm.prank(minter);
        uint256 id = nft.mint(alice, "ipfs://char2", 1, 50, 50, 50, 0, "Warrior");

        vm.prank(alice);
        nft.transferFrom(alice, bob, id);
        assertEq(nft.ownerOf(id), bob);
    }

    function test_levelUp() public {
        vm.prank(minter);
        uint256 id = nft.mint(alice, "ipfs://char3", 1, 50, 50, 50, 0, "Rogue");

        vm.prank(minter);
        nft.levelUp(id, 5);

        (uint8 level,,,,,) = nft.attributes(id);
        assertEq(level, 5);
    }

    function test_unauthorizedTransfer() public {
        vm.prank(minter);
        uint256 id = nft.mint(alice, "ipfs://char4", 1, 50, 50, 50, 0, "Warrior");

        vm.prank(bob);
        vm.expectRevert(GameCharacter.NotAuthorized.selector);
        nft.transferFrom(alice, bob, id);
    }

    function test_supportsInterface() public view {
        assertTrue(nft.supportsInterface(0x80ac58cd)); // ERC721
        assertTrue(nft.supportsInterface(0x01ffc9a7)); // ERC165
    }
}

contract GameItemsTest is Test {

    GameItems items;
    address owner  = makeAddr("owner");
    address minter = makeAddr("minter");
    address alice  = makeAddr("alice");
    address bob    = makeAddr("bob");

    function setUp() public {
        items = new GameItems(owner, "https://api.dongchain.io/items/{id}");
        vm.prank(owner);
        items.setMinter(minter, true);

        // Define a potion (id=1, consumable)
        vm.prank(owner);
        items.defineItem(1, "Health Potion", 0, 10000, true);
    }

    function test_mint() public {
        vm.prank(minter);
        items.mint(alice, 1, 100);
        assertEq(items.balanceOf(1, alice), 100);
    }

    function test_mintBatch() public {
        uint256[] memory ids     = new uint256[](2);
        uint256[] memory amounts = new uint256[](2);
        ids[0] = 1; ids[1] = 2;
        amounts[0] = 50; amounts[1] = 30;

        vm.prank(minter);
        items.mintBatch(alice, ids, amounts);
        assertEq(items.balanceOf(1, alice), 50);
        assertEq(items.balanceOf(2, alice), 30);
    }

    function test_safeTransferFrom() public {
        vm.prank(minter);
        items.mint(alice, 1, 100);

        vm.prank(alice);
        items.safeTransferFrom(alice, bob, 1, 40, "");
        assertEq(items.balanceOf(1, alice), 60);
        assertEq(items.balanceOf(1, bob),   40);
    }

    function test_burn() public {
        vm.prank(minter);
        items.mint(alice, 1, 100);

        vm.prank(alice);
        items.burn(alice, 1, 25);
        assertEq(items.balanceOf(1, alice), 75);
    }

    function test_supportsInterface() public view {
        assertTrue(items.supportsInterface(0xd9b67a26)); // ERC1155
        assertTrue(items.supportsInterface(0x01ffc9a7)); // ERC165
    }
}

contract RWATokenTest is Test {

    RWAToken rwa;
    address owner      = makeAddr("owner");
    address compliance = makeAddr("compliance");
    address alice      = makeAddr("alice");
    address bob        = makeAddr("bob");

    function setUp() public {
        rwa = new RWAToken(
            "Dong Tower A Shares",
            "DTA",
            "Manhattan Office Tower A, 123 Wall St",
            50_000_000_00, // $500M in cents
            42,
            owner,
            compliance
        );

        // Verify alice and bob
        vm.prank(compliance);
        rwa.setVerified(alice, true);
        vm.prank(compliance);
        rwa.setVerified(bob, true);
    }

    function test_metadata() public view {
        assertEq(rwa.name(),   "Dong Tower A Shares");
        assertEq(rwa.symbol(), "DTA");
        assertEq(rwa.decimals(), 6);
        assertEq(rwa.OMNI_PROPERTY_ID(), 42);
    }

    function test_issueToVerified() public {
        vm.prank(owner);
        rwa.issue(alice, 1000e6);
        assertEq(rwa.balanceOf(alice), 1000e6);
    }

    function test_issueToUnverifiedReverts() public {
        address unverified = makeAddr("unverified");
        vm.prank(owner);
        vm.expectRevert(RWAToken.NotVerified.selector);
        rwa.issue(unverified, 100e6);
    }

    function test_transferBetweenVerified() public {
        vm.prank(owner);
        rwa.issue(alice, 1000e6);

        vm.prank(alice);
        rwa.transfer(bob, 300e6);
        assertEq(rwa.balanceOf(alice), 700e6);
        assertEq(rwa.balanceOf(bob),   300e6);
    }

    function test_transferToUnverifiedReverts() public {
        vm.prank(owner);
        rwa.issue(alice, 1000e6);

        address unverified = makeAddr("unverified");
        vm.prank(alice);
        vm.expectRevert(RWAToken.NotVerified.selector);
        rwa.transfer(unverified, 100e6);
    }

    function test_dividendDistributionAndClaim() public {
        vm.prank(owner);
        rwa.issue(alice, 500e6);
        vm.prank(owner);
        rwa.issue(bob,   500e6);

        // Distribute 1 ether
        vm.deal(address(this), 1 ether);
        rwa.distribute{value: 1 ether}();

        // Alice and Bob should each get ~0.5 ether
        uint256 alicePending = rwa.pendingDividend(alice);
        uint256 bobPending   = rwa.pendingDividend(bob);

        assertApproxEqAbs(alicePending, 0.5 ether, 1e9);
        assertApproxEqAbs(bobPending,   0.5 ether, 1e9);

        // Alice claims
        uint256 before = alice.balance;
        vm.prank(alice);
        rwa.claimDividend();
        assertApproxEqAbs(alice.balance - before, 0.5 ether, 1e9);
    }

    function test_capEnforced() public {
        uint256 totalShares = rwa.TOTAL_SHARES();
        vm.startPrank(owner);
        vm.expectRevert(RWAToken.CapExceeded.selector);
        rwa.issue(alice, totalShares + 1);
        vm.stopPrank();
    }

    function test_redeem() public {
        vm.prank(owner);
        rwa.issue(alice, 500e6);

        vm.prank(owner);
        rwa.redeem(alice, 200e6);
        assertEq(rwa.balanceOf(alice), 300e6);
    }
}
