// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ArbiPerpRouter, IERC20Min} from "../src/ArbiPerpRouter.sol";
import {ArbiPerpGateV2} from "../src/ArbiPerpGateV2.sol";
import {ArbiPerpV4Buy} from "../src/ArbiPerpV4Buy.sol";

interface IERC20Y is IERC20Min {
    function approve(address s, uint256 a) external returns (bool);
    function totalSupply() external view returns (uint256);
}

/// Robinhood Chain mainnet fork with the real $ARBIPERP coin and its Pons v3 launch pool on Uniswap v4.
contract ArbiPerpGateV2ForkTest is Test {
    address constant PM = 0x8366a39CC670B4001A1121B8F6A443A643e40951;
    address constant TOKEN = 0x8E6cC54ed6fEda8650670900195C926028054900;
    address constant HOOKS = 0xB496109611aAFb4F4B3792fff19F7bc80e5D65Cc;
    address constant ROUTER = 0xCf4473f508336F27c6361a2111b14419a1306724; // live router v2
    address constant OWNER = 0xAcac431840CAC07644Fa2cA7465ecCcd23E38B95;
    address constant USDG = 0x5fc5360D0400a0Fd4f2af552ADD042D716F1d168;
    address constant NVDA = 0xd0601CE157Db5bdC3162BbaC2a2C8aF5320D9EEC;
    address constant NVDA_POOL = 0xd4EB21209C4D6093f80B5b84f5C45cc093EA14a3;
    address constant GME_POOL = 0xE9713f453aDB9245B19559790c96F470a18F2fDF;
    address constant DEAD = 0x000000000000000000000000000000000000dEaD;

    ArbiPerpGateV2 gate;
    ArbiPerpV4Buy buyer;
    address user = makeAddr("user");

    function setUp() public {
        if (block.chainid != 4663) vm.skip(true);
        gate = new ArbiPerpGateV2(OWNER);
        buyer = new ArbiPerpV4Buy(PM, TOKEN, 0, 200, HOOKS);
        vm.startPrank(OWNER);
        gate.setAdapter(address(buyer));
        gate.setToken(TOKEN);
        vm.stopPrank();
        vm.deal(user, 5 ether);
    }

    function _gone() internal view returns (uint256) {
        return IERC20Y(TOKEN).balanceOf(DEAD) + (1e27 - IERC20Y(TOKEN).totalSupply());
    }

    function test_adapterBuysAndHoldsNothing() public {
        vm.prank(user);
        uint256 out = buyer.buy{value: 0.001 ether}(TOKEN, 1, user);
        assertGt(out, 0);
        assertEq(IERC20Y(TOKEN).balanceOf(user), out);
        assertEq(address(buyer).balance, 0);
        assertEq(IERC20Y(TOKEN).balanceOf(address(buyer)), 0);
        emit log_named_decimal_uint("tokens per 0.001 ETH", out, 18);
    }

    function test_ethPass_buysBackAndBurns() public {
        uint256 gone0 = _gone();
        vm.prank(user);
        uint256 until = gate.ethPass{value: 0.001 ether}();
        assertEq(until, block.timestamp + 1 days);
        assertTrue(gate.hasPass(user));
        assertEq(address(gate).balance, 0, "no ETH left waiting");
        assertGt(gate.totalBoughtBurned(), 0);
        assertEq(gate.totalEthSpent(), 0.001 ether);
        assertEq(_gone() - gone0, gate.totalBoughtBurned(), "bought coins left circulation");
        assertEq(IERC20Y(TOKEN).balanceOf(address(gate)), 0);
    }

    function test_burnPass_burns10k() public {
        vm.startPrank(user);
        for (uint256 i; i < 40 && IERC20Y(TOKEN).balanceOf(user) < 10_000e18; i++) buyer.buy{value: 0.01 ether}(TOKEN, 0, user);
        uint256 bal = IERC20Y(TOKEN).balanceOf(user);
        assertGe(bal, 10_000e18);
        uint256 gone0 = _gone();
        IERC20Y(TOKEN).approve(address(gate), 10_000e18);
        gate.burnPass();
        vm.stopPrank();
        assertTrue(gate.hasPass(user));
        assertEq(IERC20Y(TOKEN).balanceOf(user), bal - 10_000e18);
        assertEq(_gone() - gone0, 10_000e18);
        assertEq(gate.totalTokenBurned(), 10_000e18);
        assertEq(gate.passesBurn(), 1);
    }

    function test_passesStack() public {
        vm.startPrank(user);
        gate.ethPass{value: 0.001 ether}();
        uint256 until = gate.ethPass{value: 0.001 ether}();
        vm.stopPrank();
        assertEq(until, block.timestamp + 2 days);
    }

    function test_liveRouter_opensOnlyWithPass() public {
        vm.prank(OWNER);
        ArbiPerpRouter(ROUTER).setGate(address(gate));
        vm.prank(GME_POOL);
        IERC20Min(USDG).transfer(user, 100e6);
        vm.startPrank(user);
        IERC20Y(USDG).approve(ROUTER, type(uint256).max);
        uint256 q = ArbiPerpRouter(ROUTER).quoteOpen(NVDA_POOL, 50e6);
        vm.expectRevert(ArbiPerpRouter.NoPass.selector);
        ArbiPerpRouter(ROUTER).open(NVDA_POOL, 50e6, q, block.timestamp);
        gate.ethPass{value: 0.001 ether}();
        uint256 out = ArbiPerpRouter(ROUTER).open(NVDA_POOL, 50e6, q, block.timestamp);
        vm.stopPrank();
        assertEq(out, q);
        assertEq(IERC20Y(NVDA).balanceOf(user), q);
    }

    function test_tokenOnce_ownerOnly() public {
        vm.prank(OWNER);
        vm.expectRevert(ArbiPerpGateV2.TokenAlreadySet.selector);
        gate.setToken(TOKEN);
        vm.prank(user);
        vm.expectRevert(ArbiPerpGateV2.NotOwner.selector);
        gate.setAdapter(user);
        vm.prank(user);
        vm.expectRevert(ArbiPerpGateV2.NotOwner.selector);
        gate.flush(0, 0);
    }

    function test_adapterRejectsOthers() public {
        vm.expectRevert(ArbiPerpV4Buy.WrongToken.selector);
        buyer.buy{value: 1}(USDG, 0, user);
        vm.expectRevert(ArbiPerpV4Buy.NotPoolManager.selector);
        buyer.unlockCallback(abi.encode(uint256(1), user));
    }

    function test_noAdapter_holdsThenFlushes() public {
        ArbiPerpGateV2 g = new ArbiPerpGateV2(OWNER);
        vm.prank(OWNER);
        g.setToken(TOKEN);
        vm.prank(user);
        g.ethPass{value: 0.001 ether}();
        assertTrue(g.hasPass(user));
        assertEq(address(g).balance, 0.001 ether);
        vm.startPrank(OWNER);
        g.setAdapter(address(buyer));
        g.flush(0, 1);
        vm.stopPrank();
        assertEq(address(g).balance, 0);
        assertGt(g.totalBoughtBurned(), 0);
    }
}
