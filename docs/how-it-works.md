# How ArbiPerp works

## The trade

A Robinhood stock token on Robinhood Chain and a perpetual future on the same stock are two prices for one share.
The perp is kept near spot by funding: every hour one side pays the other.

| Funding | Spot leg | Perp leg | You collect |
|---|---|---|---|
| Positive (longs pay) | Buy the token | Short the perp | Funding, while it stays positive |
| Negative (shorts pay) | Sell the token you hold | Long the perp | Funding, while it stays negative |

Equal size on both legs cancels the price move. What is left is the funding stream, minus pool fees on the way in
and out, minus perp fees, plus or minus the basis between the two prices when you close.

APR shown on the board = current hourly funding x 24 x 365. It is a snapshot, not a promise: funding changes every hour.

## Spot leg: ArbiPerpRouter

An exact-input swap between USDG and one Robinhood stock token, in one canonical Uniswap v3 pool, in one transaction.

- Canonical pools only: the Uniswap v3 factory must report the pool as its own.
- Real stock tokens only: every Robinhood stock token is the same beacon proxy, so its code hash must match.
- Exact input, fully filled, with your minimum out and deadline.
- Nothing held: tokens go from you to the pool and back to you inside the transaction.
- Fee in USDG, capped in code at 0.30%, launched at 0.
- `open` needs an access pass from ArbiPerpGateV3. `close` never does.

## Perp leg

The perp leg trades on Hyperliquid's stock perps (the xyz market). The app makes a trading key in your browser that you
approve once from your wallet. That key can place and close orders on your perp account; it cannot withdraw. It never
leaves your browser.

## Access pass: ArbiPerpGateV3

| Way in | What happens |
|---|---|
| `burnPass()` | 10,000 $ARBIPERP move from your wallet to the gate and are burned in the same transaction |
| `ethPass()` | 0.001 ETH buys $ARBIPERP in its Uniswap v4 launch pool through ArbiPerpV4Buy, and every token bought is burned |

Each pass opens 24 hours of routing; passes stack. The gate has no withdraw: ETH can only buy and burn $ARBIPERP.
$ARBIPERP is a Pons v3 coin: it launched straight into a Uniswap v4 pool (ETH / $ARBIPERP, fee 0, tick spacing 200),
with no bonding curve. ArbiPerpV4Buy swaps pass ETH in that one pool, sends the coins to the gate, and returns any ETH
the pool did not take; it holds nothing between calls. The gate burns every coin it receives in the same transaction.
The coin and the buy adapter are fixed in GateV3 at deploy: no function can change them, for the owner or anyone.
If a buy fails the pass still opens and the ETH waits in the gate for `flush`, which can only buy and burn.
GateV3 also reads the retired Gate v2, so a pass bought there counts until it ends, and a new pass starts where it ends.

The first gate (v1) only accepted a coin sold from a launch curve, so it could never take $ARBIPERP. It never held
ETH and is retired. Gate v2 let the owner point pass ETH at a different buy adapter; v3 removed that power, and the
v3 router (from the dedicated ArbiPerp wallet) points at v3. The v2 router and gate are retired.

## Tests

43 tests on a fork of Robinhood Chain mainnet (real pools, real stock tokens, real USDG):
14 for the router, including a $50 buy and sell through the pool of every one of the 27 board stocks,
12 for gate v1, and 8 for gate v2 on the real $ARBIPERP coin and its v4 pool (ETH pass buys back and burns,
burn pass removes exactly 10,000, the live router refuses an open without a pass and fills it with one), and 9 for
the v3 set (no adapter or coin setter, v2 passes carry over and stack, the v3 router opens only with a pass).

```
cd contracts
forge install foundry-rs/forge-std --no-git
forge test --fork-url https://rpc.mainnet.chain.robinhood.com
```
