// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// Uniswap v4 types, as the PoolManager ABI encodes them.
struct PoolKey {
    address currency0;
    address currency1;
    uint24 fee;
    int24 tickSpacing;
    address hooks;
}

struct SwapParams {
    bool zeroForOne;
    int256 amountSpecified;
    uint160 sqrtPriceLimitX96;
}

interface IPoolManager {
    function unlock(bytes calldata data) external returns (bytes memory);
    function swap(PoolKey memory key, SwapParams memory params, bytes calldata hookData) external returns (int256 swapDelta);
    function settle() external payable returns (uint256 paid);
    function take(address currency, address to, uint256 amount) external;
}

/**
 * @title ArbiPerpV4Buy
 * @notice Buys one coin with native ETH in one fixed Uniswap v4 pool (ETH is currency0) and sends it to `to`.
 * Used by ArbiPerpGateV2 to buy back $ARBIPERP from its Pons v3 launch pool. Holds nothing between calls:
 * whatever ETH the pool does not take goes straight back to the caller.
 */
contract ArbiPerpV4Buy {
    uint160 constant MIN_SQRT_PRICE_LIMIT = 4295128740; // TickMath.MIN_SQRT_PRICE + 1

    IPoolManager public immutable poolManager;
    address public immutable token;
    uint24 public immutable fee;
    int24 public immutable tickSpacing;
    address public immutable hooks;

    event Bought(address indexed to, uint256 ethIn, uint256 tokensOut);

    error NotPoolManager();
    error WrongToken();
    error NoValue();
    error TooLittleOut();
    error BadDelta();
    error RefundFailed();

    constructor(address poolManager_, address token_, uint24 fee_, int24 tickSpacing_, address hooks_) {
        poolManager = IPoolManager(poolManager_);
        token = token_;
        fee = fee_;
        tickSpacing = tickSpacing_;
        hooks = hooks_;
    }

    function poolKey() public view returns (PoolKey memory) {
        return PoolKey(address(0), token, fee, tickSpacing, hooks);
    }

    /// @notice Spend msg.value on `token_` in the pool; tokens go to `to`, unspent ETH back to the caller.
    function buy(address token_, uint256 minTokensOut, address to) external payable returns (uint256 tokensOut) {
        if (token_ != token) revert WrongToken();
        if (msg.value == 0) revert NoValue();
        (uint256 spent, uint256 out) = abi.decode(poolManager.unlock(abi.encode(msg.value, to)), (uint256, uint256));
        if (out < minTokensOut) revert TooLittleOut();
        uint256 left = msg.value - spent;
        if (left != 0) {
            (bool ok,) = msg.sender.call{value: left}("");
            if (!ok) revert RefundFailed();
        }
        emit Bought(to, spent, out);
        return out;
    }

    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        if (msg.sender != address(poolManager)) revert NotPoolManager();
        (uint256 amountIn, address to) = abi.decode(data, (uint256, address));
        int256 d = poolManager.swap(poolKey(), SwapParams(true, -int256(amountIn), MIN_SQRT_PRICE_LIMIT), "");
        int128 a0 = int128(d >> 128); // ETH: negative, what this contract owes
        int128 a1 = int128(d); // coin: positive, what it may take
        if (a0 > 0 || a1 < 0 || uint256(uint128(-a0)) > amountIn) revert BadDelta();
        uint256 spent = uint256(uint128(-a0));
        uint256 out = uint256(uint128(a1));
        poolManager.settle{value: spent}();
        poolManager.take(token, to, out);
        return abi.encode(spent, out);
    }
}
