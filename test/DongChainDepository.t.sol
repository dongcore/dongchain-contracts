// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {DongChainDepository} from "../src/core/DongChainDepository.sol";
import {IDepository} from "../src/interfaces/IDepository.sol";

/// @dev Minimal ERC-20 for testing
contract MockERC20 {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 amount) external { balanceOf[to] += amount; }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        allowance[from][msg.sender] -= amount;
        balanceOf[from] -= amount;
        balanceOf[to]   += amount;
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        balanceOf[msg.sender] -= amount;
        balanceOf[to]         += amount;
        return true;
    }
}

contract DongChainDepositoryTest is Test {

    DongChainDepository public depository;
    MockERC20           public token;

    // MPC Allocator key
    uint256 constant MPC_PK   = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
    address          mpcAddr;

    address solver    = makeAddr("solver");
    address depositor = makeAddr("depositor");

    function setUp() public {
        mpcAddr    = vm.addr(MPC_PK);
        depository = new DongChainDepository(mpcAddr);
        token      = new MockERC20();
    }

    // ── Constructor ──────────────────────────────────────────────────────────

    function test_constructor_setsAllocator() public view {
        assertEq(depository.MPC_ALLOCATOR(), mpcAddr);
    }

    function test_constructor_rejectsZeroAddress() public {
        vm.expectRevert(IDepository.ZeroAddress.selector);
        new DongChainDepository(address(0));
    }

    // ── depositNative ────────────────────────────────────────────────────────

    function test_depositNative_emitsEvent() public {
        bytes32 orderId = keccak256("order-1");
        vm.expectEmit(true, true, false, true);
        emit IDepository.OrderCreated(orderId, depositor, address(0), 1 ether, 0);

        depository.depositNative{value: 1 ether}(depositor, orderId);
    }

    function test_depositNative_rejectsZero() public {
        vm.expectRevert(IDepository.ZeroAmount.selector);
        depository.depositNative{value: 0}(depositor, bytes32(0));
    }

    function test_depositNative_accumulatesBalance() public {
        depository.depositNative{value: 5 ether}(depositor, keccak256("o1"));
        assertEq(address(depository).balance, 5 ether);
    }

    // ── depositErc20 ────────────────────────────────────────────────────────

    function test_depositErc20_transfersTokens() public {
        uint256 amount = 1_000e18;
        token.mint(depositor, amount);
        vm.startPrank(depositor);
        token.approve(address(depository), amount);

        bytes32 orderId = keccak256("erc20-1");
        vm.expectEmit(true, true, false, true);
        emit IDepository.OrderCreated(orderId, depositor, address(token), amount, 0);

        depository.depositErc20(depositor, address(token), amount, orderId);
        vm.stopPrank();

        assertEq(token.balanceOf(address(depository)), amount);
    }

    function test_depositErc20_rejectsZero() public {
        vm.expectRevert(IDepository.ZeroAmount.selector);
        depository.depositErc20(depositor, address(token), 0, bytes32(0));
    }

    // ── execute ──────────────────────────────────────────────────────────────

    function _sign(IDepository.CallRequest memory req) internal view returns (IDepository.CallRequest memory) {
        bytes32 structHash = keccak256(abi.encode(
            depository.CALL_REQUEST_TYPEHASH(),
            req.solver, req.token, req.amount, req.orderId, req.nonce, req.deadline
        ));
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", depository.DOMAIN_SEPARATOR(), structHash));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(MPC_PK, digest);
        req.v = v; req.r = r; req.s = s;
        return req;
    }

    function test_execute_releasesNative() public {
        // Fund depository
        depository.depositNative{value: 10 ether}(depositor, keccak256("o1"));

        IDepository.CallRequest memory req = _sign(IDepository.CallRequest({
            solver:   solver,
            token:    address(0),
            amount:   3 ether,
            orderId:  keccak256("o1"),
            nonce:    keccak256("n1"),
            deadline: block.timestamp + 1 hours,
            v: 0, r: bytes32(0), s: bytes32(0)
        }));

        uint256 before = solver.balance;
        depository.execute(req);
        assertEq(solver.balance - before, 3 ether);
    }

    function test_execute_releasesErc20() public {
        uint256 amount = 500e18;
        token.mint(depositor, amount);
        vm.prank(depositor);
        token.approve(address(depository), amount);
        vm.prank(depositor);
        depository.depositErc20(depositor, address(token), amount, keccak256("o2"));

        IDepository.CallRequest memory req = _sign(IDepository.CallRequest({
            solver:   solver,
            token:    address(token),
            amount:   amount,
            orderId:  keccak256("o2"),
            nonce:    keccak256("n2"),
            deadline: block.timestamp + 1 hours,
            v: 0, r: bytes32(0), s: bytes32(0)
        }));

        depository.execute(req);
        assertEq(token.balanceOf(solver), amount);
    }

    function test_execute_rejectsExpired() public {
        depository.depositNative{value: 1 ether}(depositor, keccak256("o3"));

        IDepository.CallRequest memory req = _sign(IDepository.CallRequest({
            solver:   solver,
            token:    address(0),
            amount:   1 ether,
            orderId:  keccak256("o3"),
            nonce:    keccak256("n3"),
            deadline: block.timestamp - 1,
            v: 0, r: bytes32(0), s: bytes32(0)
        }));

        vm.expectRevert(abi.encodeWithSelector(IDepository.Expired.selector, req.deadline));
        depository.execute(req);
    }

    function test_execute_rejectsReplay() public {
        depository.depositNative{value: 10 ether}(depositor, keccak256("o4"));

        IDepository.CallRequest memory req = _sign(IDepository.CallRequest({
            solver:   solver,
            token:    address(0),
            amount:   1 ether,
            orderId:  keccak256("o4"),
            nonce:    keccak256("n4"),
            deadline: block.timestamp + 1 hours,
            v: 0, r: bytes32(0), s: bytes32(0)
        }));

        depository.execute(req);

        vm.expectRevert(abi.encodeWithSelector(IDepository.NonceUsed.selector, req.nonce));
        depository.execute(req);
    }

    function test_execute_rejectsBadSignature() public {
        depository.depositNative{value: 1 ether}(depositor, keccak256("o5"));

        IDepository.CallRequest memory req = IDepository.CallRequest({
            solver:   solver,
            token:    address(0),
            amount:   1 ether,
            orderId:  keccak256("o5"),
            nonce:    keccak256("n5"),
            deadline: block.timestamp + 1 hours,
            v: 27, r: bytes32(0), s: bytes32(0) // invalid sig
        });

        vm.expectRevert(IDepository.InvalidSignature.selector);
        depository.execute(req);
    }

    // ── Fuzz ─────────────────────────────────────────────────────────────────

    function testFuzz_depositNative(uint96 amount) public {
        vm.assume(amount > 0);
        depository.depositNative{value: amount}(depositor, keccak256(abi.encode(amount)));
        assertEq(address(depository).balance, amount);
    }
}
