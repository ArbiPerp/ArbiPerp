// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ArbiPerpRouter, IERC20Min} from "../src/ArbiPerpRouter.sol";

interface IERC20Full is IERC20Min {
    function approve(address s, uint256 a) external returns (bool);
}

/// Runs against a fork of Robinhood Chain mainnet (real pools, real stock tokens, real USDG).
///   forge test --fork-url https://rpc.mainnet.chain.robinhood.com
contract ArbiPerpRouterForkTest is Test {
    address constant FACTORY = 0x1f7d7550B1b028f7571E69A784071F0205FD2EfA;
    address constant USDG = 0x5fc5360D0400a0Fd4f2af552ADD042D716F1d168;
    bytes32 constant CODEHASH = 0x6c1fdd40002dcb440c7fff6a84171404d279ccb057803b65826f7546acd65630;

    address constant NVDA = 0xd0601CE157Db5bdC3162BbaC2a2C8aF5320D9EEC;
    address constant NVDA_POOL = 0xd4EB21209C4D6093f80B5b84f5C45cc093EA14a3; // stock is token1
    address constant TSLA = 0x322F0929c4625eD5bAd873c95208D54E1c003b2d;
    address constant TSLA_POOL = 0xf4ACdAEEB7022862A763C9B1B885e11191c889E3; // stock is token0
    address constant GME_POOL = 0xE9713f453aDB9245B19559790c96F470a18F2fDF;
    address constant WETH_POOL = 0xC3c9F0171490Ef0F4536fe493F3b0EbB5ee0CB5e; // stock/WETH: not a USDG pool

    ArbiPerpRouter router;
    address user = makeAddr("user");
    address treasury = makeAddr("treasury");
    address owner = makeAddr("owner");

    function setUp() public {
        if (block.chainid != 4663) vm.skip(true);
        router = new ArbiPerpRouter(FACTORY, USDG, CODEHASH, owner, treasury, 0, address(0));
        // fund the user with real USDG out of a USDG pool's balance
        vm.prank(GME_POOL);
        IERC20Min(USDG).transfer(user, 5_000e6);
        vm.startPrank(user);
        IERC20Full(USDG).approve(address(router), type(uint256).max);
        IERC20Full(NVDA).approve(address(router), type(uint256).max);
        IERC20Full(TSLA).approve(address(router), type(uint256).max);
        vm.stopPrank();
    }

    function test_stockOf() public view {
        assertEq(router.stockOf(NVDA_POOL), NVDA);
        assertEq(router.stockOf(TSLA_POOL), TSLA);
    }

    function test_openClose_token1Stock() public { _roundTrip(NVDA_POOL, NVDA, 500e6); }

    function test_openClose_token0Stock() public { _roundTrip(TSLA_POOL, TSLA, 500e6); }

    function _roundTrip(address pool, address stock, uint256 usdgIn) internal {
        uint256 q = router.quoteOpen(pool, usdgIn);
        assertGt(q, 0);
        uint256 u0 = IERC20Min(USDG).balanceOf(user);
        vm.prank(user);
        uint256 out = router.open(pool, usdgIn, q, block.timestamp);
        assertEq(out, q, "quote == fill");
        assertEq(IERC20Min(stock).balanceOf(user), out);
        assertEq(IERC20Min(USDG).balanceOf(user), u0 - usdgIn);

        uint256 qc = router.quoteClose(pool, out);
        vm.prank(user);
        uint256 back = router.close(pool, out, qc, block.timestamp);
        assertEq(back, qc, "close quote == fill");
        assertEq(IERC20Min(stock).balanceOf(user), 0);
        // round trip costs only the pool fee twice plus price impact
        assertGt(back, (usdgIn * 97) / 100);
        assertLt(back, usdgIn);
        // the router keeps nothing
        assertEq(IERC20Min(USDG).balanceOf(address(router)), 0);
        assertEq(IERC20Min(stock).balanceOf(address(router)), 0);
    }

    function test_fee_goesToTreasury() public {
        vm.prank(owner);
        router.setFee(30);
        uint256 q = router.quoteOpen(NVDA_POOL, 1_000e6);
        vm.prank(user);
        router.open(NVDA_POOL, 1_000e6, q, block.timestamp);
        assertEq(IERC20Min(USDG).balanceOf(treasury), 3e6);
        uint256 bal = IERC20Min(NVDA).balanceOf(user);
        uint256 qc = router.quoteClose(NVDA_POOL, bal);
        uint256 t0 = IERC20Min(USDG).balanceOf(treasury);
        vm.prank(user);
        uint256 net = router.close(NVDA_POOL, bal, qc, block.timestamp);
        uint256 feeClose = IERC20Min(USDG).balanceOf(treasury) - t0;
        assertApproxEqAbs(feeClose, (net + feeClose) * 30 / 10_000, 1);
    }

    function test_revert_minOut() public {
        uint256 q = router.quoteOpen(NVDA_POOL, 100e6);
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(ArbiPerpRouter.TooLittleOut.selector, q, q + 1));
        router.open(NVDA_POOL, 100e6, q + 1, block.timestamp);
    }

    function test_revert_deadline() public {
        vm.prank(user);
        vm.expectRevert(ArbiPerpRouter.Expired.selector);
        router.open(NVDA_POOL, 100e6, 0, block.timestamp - 1);
    }

    function test_revert_nonUsdgPool() public {
        vm.expectRevert(ArbiPerpRouter.NotStockPool.selector);
        router.stockOf(WETH_POOL);
    }

    function test_revert_fakePool() public {
        FakePool f = new FakePool(USDG, NVDA);
        vm.expectRevert(ArbiPerpRouter.NotCanonical.selector);
        router.stockOf(address(f));
        vm.expectRevert(ArbiPerpRouter.NotCanonical.selector);
        router.stockOf(user);
    }

    function test_revert_strayCallback() public {
        vm.expectRevert(ArbiPerpRouter.UnexpectedCallback.selector);
        router.uniswapV3SwapCallback(1, -1, "");
        vm.prank(NVDA_POOL);
        vm.expectRevert(ArbiPerpRouter.UnexpectedCallback.selector);
        router.uniswapV3SwapCallback(1, -1, "");
    }

    function test_revert_quoteExactOnlySelf() public {
        vm.expectRevert(ArbiPerpRouter.UnexpectedCallback.selector);
        router.quoteExact(NVDA_POOL, USDG, NVDA, 1e6);
    }

    function test_revert_noAllowance() public {
        address bob = makeAddr("bob");
        vm.prank(GME_POOL);
        IERC20Min(USDG).transfer(bob, 100e6);
        vm.prank(bob);
        vm.expectRevert(ArbiPerpRouter.TransferFailed.selector);
        router.open(NVDA_POOL, 100e6, 0, block.timestamp);
    }

    function test_owner_only() public {
        vm.expectRevert(ArbiPerpRouter.NotOwner.selector);
        router.setFee(1);
        vm.prank(owner);
        vm.expectRevert(ArbiPerpRouter.FeeTooHigh.selector);
        router.setFee(31);
        vm.expectRevert(ArbiPerpRouter.NotOwner.selector);
        router.rescue(USDG, user, 1);
    }


    /// every pool the board routes through: canonical, a real stock, and a $50 buy + sell works
    function test_everyBoardPool() public {
        address[] memory pools = new address[](27);
        pools[0] = 0xc61284332117c3FB23A2A56cceFFD07F7aF60029; // SPCX
        pools[1] = 0xd4EB21209C4D6093f80B5b84f5C45cc093EA14a3; // NVDA
        pools[2] = 0x75aE79FD767A7cC410AB4EED13f8d3498e878d6A; // ANT
        pools[3] = 0xD9Ab4b7fAe6DC2f7020134Ec744A8F53Ef3E5E24; // TTWO
        pools[4] = 0xf4ACdAEEB7022862A763C9B1B885e11191c889E3; // TSLA
        pools[5] = 0x3a6eC0aa6C702323414d449B5F60f4B742A82dED; // COIN
        pools[6] = 0xE9713f453aDB9245B19559790c96F470a18F2fDF; // GME
        pools[7] = 0x107a7Cb40d8665360ba10E59471Af06150A50922; // META
        pools[8] = 0xAae0d815EE56e4092a5E5C2911E676Fea50B2d6D; // AAPL
        pools[9] = 0xC8C90d3a1c1a24967E773ac2aD0d456BA3E31F64; // HIMS
        pools[10] = 0x2ef5945cd5664876b6481FdacFaA2942995a4DA8; // RBLX
        pools[11] = 0x654E4143e82a5824445Ade0824351C2A9ACD95a8; // CRCL
        pools[12] = 0xB40196272A6d2EB5edF6d93bc4DC39856AD95E0E; // MRNA
        pools[13] = 0xF4274130137eeE20bAD928B593d992716516CEB9; // LLY
        pools[14] = 0x34D0dC122CF9A8Eb296fC5e0D3A233625D7d19b7; // GOOGL
        pools[15] = 0x48D284A2A4d3DC1b3Da08231Fe44317e7e7Aa51f; // AMD
        pools[16] = 0x17578C0e0D15da44f31677263114F71aE76653EA; // MSTR
        pools[17] = 0xd057B1Bc54917855BBee58eAd58647f47caB35E5; // MU
        pools[18] = 0xa8744E76aED23B05F0126335E7BD38f7935D19fe; // RDDT
        pools[19] = 0x851680416A4f4E1c463d45171d61ACDdBc8554c0; // PLTR
        pools[20] = 0x07e8Ea83D4C1340774c8965125e26e12bf943bf1; // TSM
        pools[21] = 0xA9Caebb1b2fB2b954F192572b309aEf1cAf6a330; // NET
        pools[22] = 0x1baD145C8F06444E0dF81c28257cd20231Bd1f16; // BE
        pools[23] = 0x8cD848ce18b829C5c769AFf27164078bB52e0E97; // IBM
        pools[24] = 0xb5E892F0fC6dAAdDA5b927266FE7907e623e4843; // MRVL
        pools[25] = 0xa57ab582b310dd6f9e934EA1EEEa152741545E6A; // BABA
        pools[26] = 0xc424e56e816F148a8B30ccbde2128e04d21f51e9; // BB
        for (uint256 i = 0; i < pools.length; i++) {
            address stock = router.stockOf(pools[i]);
            vm.prank(user);
            IERC20Full(stock).approve(address(router), type(uint256).max);
            uint256 q = router.quoteOpen(pools[i], 50e6);
            vm.prank(user);
            uint256 out = router.open(pools[i], 50e6, q, block.timestamp);
            uint256 qc = router.quoteClose(pools[i], out);
            vm.prank(user);
            uint256 back = router.close(pools[i], out, qc, block.timestamp);
            assertGt(back, 0);
            emit log_named_uint(vm.toString(stock), back);
        }
    }

    function testFuzz_open(uint256 amt) public {
        amt = bound(amt, 1e6, 2_000e6);
        uint256 q = router.quoteOpen(TSLA_POOL, amt);
        vm.prank(user);
        assertEq(router.open(TSLA_POOL, amt, q, block.timestamp), q);
    }
}

contract FakePool {
    address public token0;
    address public token1;
    uint24 public fee = 500;
    constructor(address a, address b) { (token0, token1) = a < b ? (a, b) : (b, a); }
}
