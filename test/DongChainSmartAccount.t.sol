// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {DongChainSmartAccount} from "../src/accounts/DongChainSmartAccount.sol";
import {DongChainAccountFactory} from "../src/accounts/DongChainAccountFactory.sol";
import {UserOperation} from "../src/interfaces/IAccount.sol";

contract DongChainSmartAccountTest is Test {

    DongChainSmartAccount  public account;
    DongChainAccountFactory public factory;

    uint256 constant OWNER_PK      = 0x1;
    uint256 constant SESSION_PK    = 0x2;
    uint256 constant STRANGER_PK   = 0x3;

    address owner;
    address sessionKey;
    address stranger;
    address entryPoint;

    // ── Simple counter target ─────────────────────────────────────────────────

    Counter public counter;

    function setUp() public {
        owner      = vm.addr(OWNER_PK);
        sessionKey = vm.addr(SESSION_PK);
        stranger   = vm.addr(STRANGER_PK);
        entryPoint = makeAddr("entryPoint");

        account  = new DongChainSmartAccount(owner, entryPoint);
        factory  = new DongChainAccountFactory(entryPoint);
        counter  = new Counter();

        // Fund account
        vm.deal(address(account), 10 ether);
    }

    // ── validateUserOp ────────────────────────────────────────────────────────

    function _makeUserOp(uint256 signerPk, bytes32 userOpHash) internal view
        returns (UserOperation memory op)
    {
        bytes32 ethHash = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", userOpHash));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(signerPk, ethHash);
        op.signature = abi.encodePacked(r, s, v);
        op.sender    = address(account);
    }

    function test_validateUserOp_ownerSignature() public {
        bytes32 hash = keccak256("test-op-hash");
        UserOperation memory op = _makeUserOp(OWNER_PK, hash);

        vm.prank(entryPoint);
        uint256 result = account.validateUserOp(op, hash, 0);
        assertEq(result, 0);
    }

    function test_validateUserOp_strangerFails() public {
        bytes32 hash = keccak256("test-op-hash-2");
        UserOperation memory op = _makeUserOp(STRANGER_PK, hash);

        vm.prank(entryPoint);
        uint256 result = account.validateUserOp(op, hash, 0);
        assertEq(result, 1); // SIG_VALIDATION_FAILED
    }

    function test_validateUserOp_sessionKeyValid() public {
        // Register session key
        bytes4[] memory selectors = new bytes4[](1);
        selectors[0] = Counter.increment.selector;
        address[] memory targets = new address[](1);
        targets[0] = address(counter);

        vm.prank(owner);
        account.registerSessionKey(sessionKey, 1, selectors, 1 ether, targets);

        bytes32 hash = keccak256("session-op-hash");
        UserOperation memory op = _makeUserOp(SESSION_PK, hash);

        vm.prank(entryPoint);
        uint256 result = account.validateUserOp(op, hash, 0);
        assertEq(result, 0);
    }

    function test_validateUserOp_sessionKeyExpired() public {
        bytes4[] memory selectors = new bytes4[](0);
        address[] memory targets  = new address[](0);

        vm.prank(owner);
        account.registerSessionKey(sessionKey, 1, selectors, 0, targets);

        // Advance past expiry
        vm.warp(block.timestamp + 2 hours);

        bytes32 hash = keccak256("expired-session-hash");
        UserOperation memory op = _makeUserOp(SESSION_PK, hash);

        vm.prank(entryPoint);
        uint256 result = account.validateUserOp(op, hash, 0);
        assertEq(result, 1);
    }

    function test_validateUserOp_onlyEntryPoint() public {
        bytes32 hash = keccak256("x");
        UserOperation memory op = _makeUserOp(OWNER_PK, hash);

        vm.expectRevert(DongChainSmartAccount.NotEntryPoint.selector);
        account.validateUserOp(op, hash, 0);
    }

    // ── execute ───────────────────────────────────────────────────────────────

    function test_execute_byOwner() public {
        bytes memory data = abi.encodeCall(Counter.increment, ());
        vm.prank(owner);
        account.execute(address(counter), 0, data);
        assertEq(counter.value(), 1);
    }

    function test_execute_byEntryPoint() public {
        bytes memory data = abi.encodeCall(Counter.increment, ());
        vm.prank(entryPoint);
        account.execute(address(counter), 0, data);
        assertEq(counter.value(), 1);
    }

    function test_execute_byStranger_reverts() public {
        bytes memory data = abi.encodeCall(Counter.increment, ());
        vm.prank(stranger);
        vm.expectRevert(DongChainSmartAccount.NotOwnerOrEntryPoint.selector);
        account.execute(address(counter), 0, data);
    }

    function test_execute_revertsOnFailedCall() public {
        bytes memory data = abi.encodeCall(Counter.fail, ());
        vm.prank(owner);
        vm.expectRevert("always fails");
        account.execute(address(counter), 0, data);
    }

    // ── executeBatch ──────────────────────────────────────────────────────────

    function test_executeBatch() public {
        address[] memory targets = new address[](3);
        uint256[] memory values  = new uint256[](3);
        bytes[]   memory datas   = new bytes[](3);

        for (uint256 i = 0; i < 3; i++) {
            targets[i] = address(counter);
            datas[i]   = abi.encodeCall(Counter.increment, ());
        }

        vm.prank(owner);
        account.executeBatch(targets, values, datas);
        assertEq(counter.value(), 3);
    }

    function test_executeBatch_lengthMismatch() public {
        address[] memory targets = new address[](2);
        uint256[] memory values  = new uint256[](1);
        bytes[]   memory datas   = new bytes[](2);

        vm.prank(owner);
        vm.expectRevert("LENGTH_MISMATCH");
        account.executeBatch(targets, values, datas);
    }

    // ── executeViaSessionKey ──────────────────────────────────────────────────

    function _registerSessionKey() internal {
        bytes4[] memory selectors = new bytes4[](1);
        selectors[0] = Counter.increment.selector;
        address[] memory targets = new address[](1);
        targets[0] = address(counter);

        vm.prank(owner);
        account.registerSessionKey(sessionKey, 2, selectors, 1 ether, targets);
    }

    function test_executeViaSessionKey_success() public {
        _registerSessionKey();
        bytes memory data = abi.encodeCall(Counter.increment, ());
        vm.prank(sessionKey);
        account.executeViaSessionKey(sessionKey, address(counter), 0, data);
        assertEq(counter.value(), 1);
    }

    function test_executeViaSessionKey_notActive() public {
        bytes memory data = abi.encodeCall(Counter.increment, ());
        vm.expectRevert(DongChainSmartAccount.SessionNotActive.selector);
        account.executeViaSessionKey(sessionKey, address(counter), 0, data);
    }

    function test_executeViaSessionKey_expired() public {
        _registerSessionKey();
        vm.warp(block.timestamp + 3 hours);
        bytes memory data = abi.encodeCall(Counter.increment, ());
        vm.expectRevert(DongChainSmartAccount.SessionExpired.selector);
        account.executeViaSessionKey(sessionKey, address(counter), 0, data);
    }

    function test_executeViaSessionKey_targetNotAllowed() public {
        _registerSessionKey();
        Counter other = new Counter();
        bytes memory data = abi.encodeCall(Counter.increment, ());
        vm.expectRevert(DongChainSmartAccount.TargetNotAllowed.selector);
        account.executeViaSessionKey(sessionKey, address(other), 0, data);
    }

    function test_executeViaSessionKey_selectorNotAllowed() public {
        _registerSessionKey();
        bytes memory data = abi.encodeCall(Counter.fail, ());
        vm.expectRevert(DongChainSmartAccount.SelectorNotAllowed.selector);
        account.executeViaSessionKey(sessionKey, address(counter), 0, data);
    }

    function test_executeViaSessionKey_spendLimitExceeded() public {
        _registerSessionKey(); // spendLimit = 1 ether
        bytes memory data = abi.encodeCall(Counter.increment, ());
        vm.expectRevert(DongChainSmartAccount.SpendLimitExceeded.selector);
        account.executeViaSessionKey(sessionKey, address(counter), 2 ether, data);
    }

    // ── Session Key Management ────────────────────────────────────────────────

    function test_registerSessionKey_maxDuration() public {
        bytes4[] memory selectors = new bytes4[](0);
        address[] memory targets  = new address[](0);

        vm.prank(owner);
        vm.expectRevert("MAX_7_DAYS");
        account.registerSessionKey(sessionKey, 169, selectors, 0, targets);
    }

    function test_revokeSessionKey() public {
        _registerSessionKey();
        vm.prank(owner);
        account.revokeSessionKey(sessionKey);

        (bool active,,,) = account.sessionKeys(sessionKey);
        assertFalse(active);
    }

    // ── Factory ───────────────────────────────────────────────────────────────

    function test_factory_deterministicAddress() public {
        address predicted = factory.getAddress(owner, 42);
        DongChainSmartAccount created = factory.createAccount(owner, 42);
        assertEq(address(created), predicted);
    }

    function test_factory_idempotent() public {
        DongChainSmartAccount a1 = factory.createAccount(owner, 1);
        DongChainSmartAccount a2 = factory.createAccount(owner, 1);
        assertEq(address(a1), address(a2));
    }

    // ── Ownership ────────────────────────────────────────────────────────────

    function test_transferOwnership() public {
        address newOwner = makeAddr("newOwner");
        vm.prank(owner);
        account.transferOwnership(newOwner);
        assertEq(account.owner(), newOwner);
    }

    function test_transferOwnership_zeroReverts() public {
        vm.prank(owner);
        vm.expectRevert("ZERO_ADDR");
        account.transferOwnership(address(0));
    }
}

/// @dev Simple counter contract used as a call target in tests
contract Counter {
    uint256 public value;

    function increment() external {
        value++;
    }

    function fail() external pure {
        revert("always fails");
    }
}
