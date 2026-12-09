// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ArbiPerpRouter, IERC20Min} from "../src/ArbiPerpRouter.sol";
import {ArbiPerpGate, IPonsCurve} from "../src/ArbiPerpGate.sol";

interface IERC20X is IERC20Min {
    function approve(address s, uint256 a) external returns (bool);
    function totalSupply() external view returns (uint256);
}

/// Robinhood Chain mainnet fork. $ARBISTOCKS (a live ponsfamily coin on its launch curve) stands in for $ARBIPERP.
contract ArbiPerpGateForkTest is Test {
    address constant FACTORY = 0x1f7d7550B1b028f7571E69A784071F0205FD2EfA;
    address constant USDG = 0x5fc5360D0400a0Fd4f2af552ADD042D716F1d168;
    bytes32 constant CODEHASH = 0x6c1fdd40002dcb440c7fff6a84171404d279ccb057803b65826f7546acd65630;
    address constant NVDA = 0xd0601CE157Db5bdC3162BbaC2a2C8aF5320D9EEC;
    address constant NVDA_POOL = 0xd4EB21209C4D6093f80B5b84f5C45cc093EA14a3;
    address constant GME_POOL = 0xE9713f453aDB9245B19559790c96F470a18F2fDF;
    address constant COIN = 0x3d39a759dAf52edE9b9477F8f2799f58f64D0db4; // stand-in coin
    address constant COIN_CURVE = 0xD99Fa25Ca59A27FD92934bbe2361929866db023E;

    ArbiPerpGate gate;
    ArbiPerpRouter router;
    address owner = makeAddr("owner");
    address user = makeAddr("user");

    function setUp() public {
        if (block.chainid != 4663) vm.skip(true);
        gate = new ArbiPerpGate(owner);
        router = new ArbiPerpRouter(FACTORY, USDG, CODEHASH, owner, owner, 0, address(gate));
        vm.deal(user, 1 ether);
        vm.prank(GME_POOL);
        IERC20Min(USDG).transfer(user, 1_000e6);
        vm.startPrank(user);
        IERC20X(USDG).approve(address(router), type(uint256).max);
        IERC20X(NVDA).approve(address(router), type(uint256).max);
        vm.stopPrank();
    }

    function test_noPass_cannotOpen_butCanClose() public {
        vm.prank(user);
        vm.expectRevert(ArbiPerpRouter.NoPass.selector);
        router.open(NVDA_POOL, 100e6, 0, block.timestamp);
        // a holder of the stock can always sell, pass or not
        vm.prank(NVDA_POOL);
        IERC20Min(NVDA).transfer(user, 1e18);
        vm.prank(user);
        uint256 out = router.close(NVDA_POOL, 1e18, 0, block.timestamp);
        assertGt(out, 0);
    }

    function test_ethPass_beforeToken_holdsEth_opensRouter() public {
        vm.prank(user);
        gate.ethPass{value: 0.001 ether}();
        assertTrue(gate.hasPass(user));
        assertEq(address(gate).balance, 0.001 ether, "held until the coin exists");
        vm.prank(user);
        assertGt(router.open(NVDA_POOL, 100e6, 0, block.timestamp), 0);
        vm.warp(block.timestamp + 1 days + 1);
        assertFalse(gate.hasPass(user));
        vm.prank(user);
        vm.expectRevert(ArbiPerpRouter.NoPass.selector);
        router.open(NVDA_POOL, 100e6, 0, block.timestamp);
    }

    function test_ethPass_tooLittle() public {
        vm.prank(user);
        vm.expectRevert(ArbiPerpGate.TooLittle.selector);
        gate.ethPass{value: 0.0009 ether}();
    }

    function test_burnPass_closedBeforeToken() public {
        vm.prank(user);
        vm.expectRevert(ArbiPerpGate.NoToken.selector);
        gate.burnPass();
    }

    function test_setToken_rules() public {
        vm.expectRevert(ArbiPerpGate.NotOwner.selector);
        gate.setToken(COIN);
        vm.prank(owner);
        vm.expectRevert(); // USDG has no launch curve
        gate.setToken(USDG);
        vm.prank(owner);
        gate.setToken(COIN);
        assertEq(gate.curve(), COIN_CURVE);
        vm.prank(owner);
        vm.expectRevert(ArbiPerpGate.TokenAlreadySet.selector);
        gate.setToken(COIN);
    }

    function test_flush_buysAndBurns_heldEth() public {
        vm.prank(user);
        gate.ethPass{value: 0.001 ether}();
        vm.prank(owner);
        gate.setToken(COIN);
        uint256 supply0 = IERC20X(COIN).totalSupply();
        uint256 dead0 = IERC20Min(COIN).balanceOf(0x000000000000000000000000000000000000dEaD);
        vm.prank(owner);
        gate.flush(0, 1);
        assertEq(address(gate).balance, 0);
        assertGt(gate.totalBoughtBurned(), 0);
        assertEq(IERC20Min(COIN).balanceOf(address(gate)), 0);
        // gone from circulation: burned (supply down) or parked at the dead address
        uint256 removed = (supply0 - IERC20X(COIN).totalSupply()) + (IERC20Min(COIN).balanceOf(0x000000000000000000000000000000000000dEaD) - dead0);
        assertEq(removed, gate.totalBoughtBurned());
    }

    function test_ethPass_afterToken_buysAndBurnsAtOnce() public {
        vm.prank(owner);
        gate.setToken(COIN);
        vm.prank(user);
        gate.ethPass{value: 0.001 ether}();
        assertEq(address(gate).balance, 0, "spent at once");
        assertGt(gate.totalBoughtBurned(), 0);
        assertTrue(gate.hasPass(user));
    }

    function test_burnPass_burns10k_andStacks() public {
        vm.prank(owner);
        gate.setToken(COIN);
        // get the user 25,000 coins from the launch curve
        vm.prank(user);
        IPonsCurve(COIN_CURVE).buy{value: 0.2 ether}(0.2 ether, 0, user);
        assertGt(IERC20Min(COIN).balanceOf(user), 20_000e18);
        vm.prank(user);
        IERC20X(COIN).approve(address(gate), type(uint256).max);
        uint256 supply0 = IERC20X(COIN).totalSupply();
        uint256 dead0 = IERC20Min(COIN).balanceOf(0x000000000000000000000000000000000000dEaD);
        vm.prank(user);
        uint256 until1 = gate.burnPass();
        vm.prank(user);
        uint256 until2 = gate.burnPass();
        assertEq(until2, until1 + 1 days, "passes stack");
        uint256 removed = (supply0 - IERC20X(COIN).totalSupply()) + (IERC20Min(COIN).balanceOf(0x000000000000000000000000000000000000dEaD) - dead0);
        assertEq(removed, 20_000e18);
        assertEq(gate.totalTokenBurned(), 20_000e18);
        assertEq(IERC20Min(COIN).balanceOf(address(gate)), 0);
        vm.prank(user);
        assertGt(router.open(NVDA_POOL, 100e6, 0, block.timestamp), 0);
    }

    function test_burnPass_needsBalance() public {
        vm.prank(owner);
        gate.setToken(COIN);
        vm.prank(user);
        vm.expectRevert();
        gate.burnPass();
        assertFalse(gate.hasPass(user));
    }

    function test_terms_bounds_and_owner() public {
        vm.expectRevert(ArbiPerpGate.NotOwner.selector);
        gate.setTerms(1e18, 0.001 ether, 1 days);
        vm.startPrank(owner);
        vm.expectRevert(ArbiPerpGate.BadTerms.selector);
        gate.setTerms(1e18, 0.001 ether, 30 minutes);
        vm.expectRevert(ArbiPerpGate.BadTerms.selector);
        gate.setTerms(1e18, 1 ether, 1 days);
        gate.setTerms(5_000e18, 0.002 ether, 12 hours);
        vm.stopPrank();
        assertEq(gate.burnAmount(), 5_000e18);
        assertEq(gate.ethPrice(), 0.002 ether);
        assertEq(gate.passSeconds(), 12 hours);
    }

    function test_noWithdrawPath() public {
        vm.prank(user);
        gate.ethPass{value: 0.01 ether}();
        // the owner can only flush into a buy; with no coin set, even that refuses
        vm.prank(owner);
        vm.expectRevert(ArbiPerpGate.NoToken.selector);
        gate.flush(0, 0);
        assertEq(address(gate).balance, 0.01 ether);
    }

    function test_routerGate_ownerCanOpen() public {
        vm.prank(owner);
        router.setGate(address(0));
        vm.prank(user);
        assertGt(router.open(NVDA_POOL, 100e6, 0, block.timestamp), 0);
    }
}
