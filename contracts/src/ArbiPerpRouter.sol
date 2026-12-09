// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

interface IERC20Min {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}

interface IUniswapV3PoolMin {
    function token0() external view returns (address);
    function token1() external view returns (address);
    function fee() external view returns (uint24);
    function swap(address recipient, bool zeroForOne, int256 amountSpecified, uint160 sqrtPriceLimitX96, bytes calldata data)
        external
        returns (int256 amount0, int256 amount1);
}

interface IArbiPerpGate {
    function hasPass(address user) external view returns (bool);
}

interface IUniswapV3FactoryMin {
    function getPool(address tokenA, address tokenB, uint24 fee) external view returns (address);
}

/**
 * @title ArbiPerpRouter
 * @notice The spot leg of an ArbiPerp carry trade on Robinhood Chain: buy a Robinhood stock token with USDG
 *         (open) or sell it back to USDG (close), in one exact-input swap through a canonical Uniswap v3 pool.
 *         The perp leg is placed on the perp venue by the user's own agent key; this contract never sees it.
 *
 * Safety:
 *  - Only canonical pools: factory.getPool(token0, token1, fee) must return the pool itself.
 *  - Only real Robinhood stock tokens: every one is the same beacon proxy, so its runtime code hash must equal
 *    STOCK_CODEHASH. A memecoin wearing a stock ticker is refused.
 *  - Exact input, fully filled, with the caller's own minimum out and deadline. No partial fills.
 *  - Holds nothing between transactions. Tokens move user -> pool -> user in the same call.
 *  - The swap callback only pays the pool this call is swapping on, at most the amount the user signed for.
 *  - Fee is in USDG, capped on chain at MAX_FEE_BPS.
 *  - quoteOpen / quoteClose run the real swap and revert with the result (use them through eth_call).
 *  - Opening needs a pass from the ArbiPerpGate (burn $ARBIPERP or pay ETH that buys and burns it).
 *    Closing never does: nobody can be locked into a position.
 */
contract ArbiPerpRouter {
    uint160 internal constant MIN_SQRT_RATIO_PLUS_1 = 4295128740;
    uint160 internal constant MAX_SQRT_RATIO_MINUS_1 = 1461446703485210103287273052203988822378723970341;
    uint16 public constant MAX_FEE_BPS = 30;

    address public immutable factory;
    address public immutable usdg;
    bytes32 public immutable stockCodehash;

    address public owner;
    address public treasury;
    uint16 public feeBps;
    address public gate; // ArbiPerpGate; zero = open to all

    // swap in flight (cleared by the callback)
    address private _pool;
    address private _payer;
    address private _payToken;
    uint256 private _maxIn;
    bool private _quoting;

    event CarryOpened(address indexed user, address indexed stock, address indexed pool, uint256 usdgIn, uint256 stockOut, uint256 fee);
    event CarryClosed(address indexed user, address indexed stock, address indexed pool, uint256 stockIn, uint256 usdgOut, uint256 fee);
    event FeeSet(uint16 feeBps);
    event TreasurySet(address treasury);
    event OwnerSet(address owner);
    event GateSet(address gate);

    error Expired();
    error NotCanonical();
    error NotStockPool();
    error NotStock();
    error ZeroAmount();
    error ZeroAddress();
    error TooLittleOut(uint256 out, uint256 minOut);
    error NotFilled(uint256 used, uint256 wanted);
    error UnexpectedCallback();
    error Overpay();
    error Busy();
    error TransferFailed();
    error NotOwner();
    error FeeTooHigh();
    error Quoted(uint256 amountOut);
    error NoPass();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(address factory_, address usdg_, bytes32 stockCodehash_, address owner_, address treasury_, uint16 feeBps_, address gate_) {
        if (factory_ == address(0) || usdg_ == address(0) || owner_ == address(0) || treasury_ == address(0)) revert ZeroAddress();
        if (feeBps_ > MAX_FEE_BPS) revert FeeTooHigh();
        factory = factory_;
        usdg = usdg_;
        stockCodehash = stockCodehash_;
        owner = owner_;
        treasury = treasury_;
        feeBps = feeBps_;
        gate = gate_;
        emit GateSet(gate_);
        emit OwnerSet(owner_);
        emit TreasurySet(treasury_);
        emit FeeSet(feeBps_);
    }

    // ===================================================================== trade

    /// @notice Buy the pool's stock token with `usdgIn` USDG (fee included). Approve USDG to this contract first.
    function open(address pool, uint256 usdgIn, uint256 minStockOut, uint256 deadline) external returns (uint256 stockOut) {
        if (block.timestamp > deadline) revert Expired();
        if (usdgIn == 0) revert ZeroAmount();
        address g = gate;
        if (g != address(0) && !IArbiPerpGate(g).hasPass(msg.sender)) revert NoPass();
        address stock = stockOf(pool);
        uint256 fee = (usdgIn * feeBps) / 10_000;
        if (fee > 0) _pull(usdg, msg.sender, treasury, fee);
        stockOut = _swap(pool, usdg, stock, usdgIn - fee, msg.sender, msg.sender, false);
        if (stockOut < minStockOut) revert TooLittleOut(stockOut, minStockOut);
        emit CarryOpened(msg.sender, stock, pool, usdgIn, stockOut, fee);
    }

    /// @notice Sell `stockIn` of the pool's stock token for USDG (fee taken from the USDG). Approve the stock first.
    function close(address pool, uint256 stockIn, uint256 minUsdgOut, uint256 deadline) external returns (uint256 usdgOut) {
        if (block.timestamp > deadline) revert Expired();
        if (stockIn == 0) revert ZeroAmount();
        address stock = stockOf(pool);
        uint256 gross = _swap(pool, stock, usdg, stockIn, msg.sender, address(this), false);
        uint256 fee = (gross * feeBps) / 10_000;
        usdgOut = gross - fee;
        if (usdgOut < minUsdgOut) revert TooLittleOut(usdgOut, minUsdgOut);
        if (fee > 0) _send(usdg, treasury, fee);
        _send(usdg, msg.sender, usdgOut);
        emit CarryClosed(msg.sender, stock, pool, stockIn, usdgOut, fee);
    }

    // ===================================================================== quotes (eth_call)

    /// @notice Stock out for `usdgIn` USDG in, after the fee. Runs the real swap and reverts it.
    function quoteOpen(address pool, uint256 usdgIn) external returns (uint256 stockOut) {
        address stock = stockOf(pool);
        uint256 fee = (usdgIn * feeBps) / 10_000;
        return _quote(pool, usdg, stock, usdgIn - fee);
    }

    /// @notice USDG out for `stockIn` stock in, after the fee. Runs the real swap and reverts it.
    function quoteClose(address pool, uint256 stockIn) external returns (uint256 usdgOut) {
        address stock = stockOf(pool);
        uint256 gross = _quote(pool, stock, usdg, stockIn);
        return gross - (gross * feeBps) / 10_000;
    }

    function _quote(address pool, address tokenIn, address tokenOut, uint256 amountIn) internal returns (uint256) {
        if (amountIn == 0) revert ZeroAmount();
        try this.quoteExact(pool, tokenIn, tokenOut, amountIn) {
            revert UnexpectedCallback();
        } catch (bytes memory r) {
            if (r.length == 36 && bytes4(r) == Quoted.selector) {
                uint256 out;
                assembly {
                    out := mload(add(r, 36))
                }
                return out;
            }
            assembly {
                revert(add(r, 32), mload(r))
            }
        }
    }

    /// @dev Self-call only: swaps with nothing paid, so the pool reverts back out through Quoted.
    function quoteExact(address pool, address tokenIn, address tokenOut, uint256 amountIn) external {
        if (msg.sender != address(this)) revert UnexpectedCallback();
        _swap(pool, tokenIn, tokenOut, amountIn, address(0), address(this), true);
    }

    // ===================================================================== views

    /// @notice The stock token a pool trades against USDG, after every safety check. Reverts if refused.
    function stockOf(address pool) public view returns (address stock) {
        if (pool.code.length == 0) revert NotCanonical();
        address t0 = IUniswapV3PoolMin(pool).token0();
        address t1 = IUniswapV3PoolMin(pool).token1();
        uint24 fee = IUniswapV3PoolMin(pool).fee();
        if (IUniswapV3FactoryMin(factory).getPool(t0, t1, fee) != pool) revert NotCanonical();
        if (t0 == usdg) stock = t1;
        else if (t1 == usdg) stock = t0;
        else revert NotStockPool();
        if (stock.codehash != stockCodehash) revert NotStock();
    }

    // ===================================================================== swap core

    function _swap(address pool, address tokenIn, address tokenOut, uint256 amountIn, address payer, address recipient, bool quoting)
        internal
        returns (uint256 amountOut)
    {
        if (_pool != address(0)) revert Busy();
        if (amountIn > uint256(type(int256).max)) revert Overpay();
        bool zeroForOne = tokenIn < tokenOut;
        _pool = pool;
        _payer = payer;
        _payToken = tokenIn;
        _maxIn = amountIn;
        _quoting = quoting;
        (int256 a0, int256 a1) = IUniswapV3PoolMin(pool).swap(
            recipient, zeroForOne, int256(amountIn), zeroForOne ? MIN_SQRT_RATIO_PLUS_1 : MAX_SQRT_RATIO_MINUS_1, ""
        );
        if (_pool != address(0)) revert UnexpectedCallback(); // the pool never called back
        int256 used = zeroForOne ? a0 : a1;
        int256 got = zeroForOne ? a1 : a0;
        if (used != int256(amountIn)) revert NotFilled(used < 0 ? 0 : uint256(used), amountIn);
        amountOut = uint256(-got);
    }

    function uniswapV3SwapCallback(int256 amount0Delta, int256 amount1Delta, bytes calldata) external {
        address pool = _pool;
        if (pool == address(0) || msg.sender != pool) revert UnexpectedCallback();
        _pool = address(0);
        int256 owed = amount0Delta > 0 ? amount0Delta : amount1Delta;
        int256 out = amount0Delta > 0 ? amount1Delta : amount0Delta;
        if (_quoting) revert Quoted(out < 0 ? uint256(-out) : 0);
        if (owed <= 0 || uint256(owed) > _maxIn) revert Overpay();
        address payer = _payer;
        if (payer == address(this)) _send(_payToken, pool, uint256(owed));
        else _pull(_payToken, payer, pool, uint256(owed));
    }

    // ===================================================================== owner

    function setFee(uint16 newFeeBps) external onlyOwner {
        if (newFeeBps > MAX_FEE_BPS) revert FeeTooHigh();
        feeBps = newFeeBps;
        emit FeeSet(newFeeBps);
    }

    function setGate(address newGate) external onlyOwner {
        gate = newGate;
        emit GateSet(newGate);
    }

    function setTreasury(address newTreasury) external onlyOwner {
        if (newTreasury == address(0)) revert ZeroAddress();
        treasury = newTreasury;
        emit TreasurySet(newTreasury);
    }

    function setOwner(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        owner = newOwner;
        emit OwnerSet(newOwner);
    }

    /// @notice Return tokens someone sent here by mistake. The router never holds user funds between calls.
    function rescue(address token, address to, uint256 amount) external onlyOwner {
        _send(token, to, amount);
    }

    // ===================================================================== token moves

    function _pull(address token, address from, address to, uint256 amount) internal {
        (bool ok, bytes memory r) = token.call(abi.encodeWithSelector(IERC20Min.transferFrom.selector, from, to, amount));
        if (!ok || (r.length != 0 && !abi.decode(r, (bool)))) revert TransferFailed();
    }

    function _send(address token, address to, uint256 amount) internal {
        (bool ok, bytes memory r) = token.call(abi.encodeWithSelector(IERC20Min.transfer.selector, to, amount));
        if (!ok || (r.length != 0 && !abi.decode(r, (bool)))) revert TransferFailed();
    }
}
