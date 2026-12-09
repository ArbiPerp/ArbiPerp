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
- `open` needs an access pass from ArbiPerpGate. `close` never does.

## Perp leg

The perp leg trades on Hyperliquid's stock perps (the xyz market). The app makes a trading key in your browser that you
approve once from your wallet. That key can place and close orders on your perp account; it cannot withdraw. It never
leaves your browser.

## Access pass: ArbiPerpGate

| Way in | What happens |
|---|---|
| `burnPass()` | 10,000 $ARBIPERP move from your wallet to the gate and are burned in the same transaction |
| `ethPass()` | 0.001 ETH is spent on $ARBIPERP on its launch curve, and every token bought is burned |

Each pass opens 24 hours of routing; passes stack. The gate has no withdraw: ETH can only buy and burn $ARBIPERP.
Until the coin launches, only the ETH pass is open and its ETH waits in the gate; once the coin is set (one time only,
and only a launch-curve coin priced in ETH), waiting ETH is spent on it with `flush`.

## Tests

26 tests on a fork of Robinhood Chain mainnet (real pools, real stock tokens, real USDG):
14 for the router, including a $50 buy and sell through the pool of every one of the 27 board stocks,
and 12 for the gate, using a live launch-curve coin as a stand-in for $ARBIPERP.

```
cd contracts
forge install foundry-rs/forge-std --no-git
forge test --fork-url https://rpc.mainnet.chain.robinhood.com
```
