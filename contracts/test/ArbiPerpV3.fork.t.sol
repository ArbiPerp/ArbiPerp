// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ArbiPerpRouter, IERC20Min} from "../src/ArbiPerpRouter.sol";
import {ArbiPerpGateV2} from "../src/ArbiPerpGateV2.sol";
import {ArbiPerpGateV3} from "../src/ArbiPerpGateV3.sol";
import {ArbiPerpV4Buy} from "../src/ArbiPerpV4Buy.sol";

interface IERC20Z is IERC20Min {
    function approve(address s, uint256 a) external returns (bool);
    function totalSupply() external view returns (uint256);
}

/// The v3 set exactly as DeployV3 builds it, from the new deployer, on a Robinhood Chain mainnet fork with the real coin.
contract ArbiPerpV3ForkTest is Test {
    address constant PM = 0x8366a39CC670B4001A1121B8F6A443A643e40951;
    address constant TOKEN = 0x8E6cC54ed6fEda8650670900195C926028054900;
    address constant HOOKS = 0xB496109611aAFb4F4B3792fff19F7bc80e5D65Cc;
    address constant FACTORY = 0x1f7d7550B1b028f7571E69A784071F0205FD2EfA;
    address constant USDG = 0x5fc5360D0400a0Fd4f2af552ADD042D716F1d168;
    bytes32 constant CODEHASH = 0x6c1fdd40002dcb440c7fff6a84171404d279ccb057803b65826f7546acd65630;
    address constant GATE_V2 = 0x5D80F4B572B358A65bBD90209655F05f83A8Df4a; // live, retired by v3
    address constant NEW_OWNER = 0x56625FC59d95C04428b79DE91B7C7B9B4F9a84ec;
    address constant NVDA = 0xd0601CE157Db5bdC3162BbaC2a2C8aF5320D9EEC;
    address constant NVDA_POOL = 0xd4EB21209C4D6093f80B5b84f5C45cc093EA14a3;
    address constant GME_POOL = 0xE9713f453aDB9245B19559790c96F470a18F2fDF;
    address constant DEAD = 0x000000000000000000000000000000000000dEaD;

    ArbiPerpV4Buy buyer;
    ArbiPerpGateV3 gate;
    ArbiPerpRouter router;
    address user = makeAddr("user");

    function setUp() public {
        if (block.chainid != 4663) vm.skip(true);
        vm.startPrank(NEW_OWNER);
        buyer = new ArbiPerpV4Buy(PM, TOKEN, 0, 200, HOOKS);
        gate = new ArbiPerpGateV3(NEW_OWNER, TOKEN, address(buyer), GATE_V2);
        router = new ArbiPerpRouter(FACTORY, USDG, CODEHASH, NEW_OWNER, NEW_OWNER, 0, address(gate));
        vm.stopPrank();
        vm.deal(user, 5 ether);
    }

    function _gone() internal view returns (uint256) {
        return IERC20Z(TOKEN).balanceOf(DEAD) + (1e27 - IERC20Z(TOKEN).totalSupply());
    }

    function test_wiring() public view {
        assertEq(gate.token(), TOKEN);
        assertEq(gate.adapter(), address(buyer));
        assertEq(gate.prior(), GATE_V2);
        assertEq(gate.owner(), NEW_OWNER);
        assertEq(router.owner(), NEW_OWNER);
        assertEq(router.treasury(), NEW_OWNER);
        assertEq(router.gate(), address(gate));
        assertEq(router.feeBps(), 0);
        assertEq(router.stockOf(NVDA_POOL), NVDA);
    }

    function test_noAdapterOrTokenSetter() public {
        (bool a,) = address(gate).call(abi.encodeWithSignature("setAdapter(address)", user));
        (bool t,) = address(gate).call(abi.encodeWithSignature("setToken(address)", user));
        vm.prank(NEW_OWNER);
        (bool a2,) = address(gate).call(abi.encodeWithSignature("setAdapter(address)", user));
        assertFalse(a || t || a2, "no way to repoint pass ETH");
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
        assertEq(IERC20Z(TOKEN).balanceOf(address(gate)), 0);
    }

    function test_burnPass_burns10k() public {
        vm.startPrank(user);
        for (uint256 i; i < 40 && IERC20Z(TOKEN).balanceOf(user) < 10_000e18; i++) buyer.buy{value: 0.01 ether}(TOKEN, 0, user);
        uint256 bal = IERC20Z(TOKEN).balanceOf(user);
        uint256 gone0 = _gone();
        IERC20Z(TOKEN).approve(address(gate), 10_000e18);
        gate.burnPass();
        vm.stopPrank();
        assertTrue(gate.hasPass(user));
        assertEq(IERC20Z(TOKEN).balanceOf(user), bal - 10_000e18);
        assertEq(_gone() - gone0, 10_000e18);
        assertEq(gate.passesBurn(), 1);
    }

    function test_passesStack() public {
        vm.startPrank(user);
        gate.ethPass{value: 0.001 ether}();
        uint256 until = gate.ethPass{value: 0.001 ether}();
        vm.stopPrank();
        assertEq(until, block.timestamp + 2 days);
    }

    function test_priorPassCarriesAndStacks() public {
        vm.prank(user);
        uint256 v2Until = ArbiPerpGateV2(payable(GATE_V2)).ethPass{value: 0.001 ether}();
        assertTrue(gate.hasPass(user), "v2 pass counts on v3");
        assertEq(gate.passUntil(user), v2Until);
        vm.prank(user);
        uint256 until = gate.ethPass{value: 0.001 ether}();
        assertEq(until, v2Until + 1 days, "new pass starts where the v2 pass ends");
        vm.warp(until + 1);
        assertFalse(gate.hasPass(user));
    }

    function test_router_opensOnlyWithPass() public {
        vm.prank(GME_POOL);
        IERC20Min(USDG).transfer(user, 100e6);
        vm.startPrank(user);
        IERC20Z(USDG).approve(address(router), type(uint256).max);
        uint256 q = router.quoteOpen(NVDA_POOL, 50e6);
        vm.expectRevert(ArbiPerpRouter.NoPass.selector);
        router.open(NVDA_POOL, 50e6, q, block.timestamp);
        gate.ethPass{value: 0.001 ether}();
        uint256 out = router.open(NVDA_POOL, 50e6, q, block.timestamp);
        vm.stopPrank();
        assertEq(out, q);
        assertEq(IERC20Z(NVDA).balanceOf(user), q);
    }

    function test_ownerOnly() public {
        vm.startPrank(user);
        vm.expectRevert(ArbiPerpGateV3.NotOwner.selector);
        gate.setTerms(1e18, 0.001 ether, 1 days);
        vm.expectRevert(ArbiPerpGateV3.NotOwner.selector);
        gate.flush(0, 0);
        vm.expectRevert(ArbiPerpGateV3.NotOwner.selector);
        gate.transferOwnership(user);
        vm.expectRevert(ArbiPerpRouter.NotOwner.selector);
        router.setGate(address(0));
        vm.stopPrank();
        vm.prank(NEW_OWNER);
        vm.expectRevert(ArbiPerpGateV3.BadTerms.selector);
        gate.setTerms(1e18, 1 ether, 1 days);
    }

    function test_constructorRejectsEOAs() public {
        vm.expectRevert(ArbiPerpGateV3.BadToken.selector);
        new ArbiPerpGateV3(NEW_OWNER, user, address(buyer), GATE_V2);
        vm.expectRevert(ArbiPerpGateV3.BadAdapter.selector);
        new ArbiPerpGateV3(NEW_OWNER, TOKEN, user, GATE_V2);
    }
}
