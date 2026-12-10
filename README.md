<p align="center">
  <img src="assets/arbiperp-badge.svg" width="112" alt="ArbiPerp">
</p>

<h1 align="center">ArbiPerp</h1>

<p align="center"><b>Collect the funding, not the price.</b><br>
Perp carry for Robinhood stock tokens: spot on Robinhood Chain, short or long the stock perp, keep the funding.</p>

<p align="center">
  <a href="https://arbiperp.com">Website</a> ·
  <a href="https://arbiperp.com/app">App</a> ·
  <a href="https://arbiperp.com/dashboard">Dashboard</a> ·
  <a href="https://arbiperp.com/docs">Docs</a> ·
  <a href="https://arbiperp.com/manifesto">Manifesto</a> ·
  <a href="https://arbiperp.com/security">Security</a> ·
  <a href="https://x.com/UseArbiperp">X</a>
</p>

<p align="center">Built for the 2026 Robinhood DoraHacks Builders Camp.</p>

---

## Official links

| | |
|---|---|
| Website | [arbiperp.com](https://arbiperp.com) |
| App | [arbiperp.com/app](https://arbiperp.com/app) |
| X | [@UseArbiperp](https://x.com/UseArbiperp) |
| GitHub | [github.com/ArbiPerp](https://github.com/ArbiPerp) |
| Chain | Robinhood Chain mainnet, chain id 4663 |
| Explorer | [robinhoodchain.blockscout.com](https://robinhoodchain.blockscout.com) |

These are the only ArbiPerp accounts. Anything else using the name is not us.

## $ARBIPERP

| | |
|---|---|
| Token | $ARBIPERP |
| CA | [`0x8E6cC54ed6fEda8650670900195C926028054900`](https://robinhoodchain.blockscout.com/token/0x8E6cC54ed6fEda8650670900195C926028054900) |
| Buy | [ponsfamily launchpad](https://ponsfamily.com/launchpad/0x8e6cc54ed6feda8650670900195c926028054900) |
| Chain | Robinhood Chain (chain id 4663) |
| Use | Access pass for routing (live): burn 10,000 $ARBIPERP, or pay 0.001 ETH that buys $ARBIPERP back in its Uniswap v4 launch pool and burns it |

This is the only $ARBIPERP. The same address is on [arbiperp.com](https://arbiperp.com) and [X](https://x.com/UseArbiperp).

Every pass removes $ARBIPERP from supply. That is the flywheel: more carries routed, more $ARBIPERP burned.

## Contracts (Robinhood Chain, chain id 4663)

| Contract | Address | Source |
|---|---|---|
| ArbiPerpRouter v3 (live) | [`0xCf58AeF16418a61536AC5D16C304477a13523bB2`](https://robinhoodchain.blockscout.com/address/0xCf58AeF16418a61536AC5D16C304477a13523bB2) | [Sourcify exact match](https://repo.sourcify.dev/4663/0xCf58AeF16418a61536AC5D16C304477a13523bB2) |
| ArbiPerpGateV3 (live pass) | [`0x2FbA5Db9B6932380a2aA099B53d8260328881f3b`](https://robinhoodchain.blockscout.com/address/0x2FbA5Db9B6932380a2aA099B53d8260328881f3b) | [Sourcify exact match](https://repo.sourcify.dev/4663/0x2FbA5Db9B6932380a2aA099B53d8260328881f3b) |
| ArbiPerpV4Buy v3 (pass buyback) | [`0xda776942ea63FA6db46eC85308AD3F99B7B066B7`](https://robinhoodchain.blockscout.com/address/0xda776942ea63FA6db46eC85308AD3F99B7B066B7) | [Sourcify exact match](https://repo.sourcify.dev/4663/0xda776942ea63FA6db46eC85308AD3F99B7B066B7) |
| ArbiPerpRouter v2 (retired) | [`0xCf4473f508336F27c6361a2111b14419a1306724`](https://robinhoodchain.blockscout.com/address/0xCf4473f508336F27c6361a2111b14419a1306724) | [Sourcify exact match](https://repo.sourcify.dev/4663/0xCf4473f508336F27c6361a2111b14419a1306724) |
| ArbiPerpGateV2 (retired, its passes count on v3 until they end) | [`0x5D80F4B572B358A65bBD90209655F05f83A8Df4a`](https://robinhoodchain.blockscout.com/address/0x5D80F4B572B358A65bBD90209655F05f83A8Df4a) | [Sourcify exact match](https://repo.sourcify.dev/4663/0x5D80F4B572B358A65bBD90209655F05f83A8Df4a) |
| ArbiPerpV4Buy v2 (retired) | [`0x1eE3e49eF3a7AF9A4D0c85C4979ED70E1Bb9E01A`](https://robinhoodchain.blockscout.com/address/0x1eE3e49eF3a7AF9A4D0c85C4979ED70E1Bb9E01A) | [Sourcify exact match](https://repo.sourcify.dev/4663/0x1eE3e49eF3a7AF9A4D0c85C4979ED70E1Bb9E01A) |
| ArbiPerpGate v1 (retired, never held funds) | [`0xbB4Ec2D827854040C23c2EB6511d3532b4589f8f`](https://robinhoodchain.blockscout.com/address/0xbB4Ec2D827854040C23c2EB6511d3532b4589f8f) | [Sourcify exact match](https://repo.sourcify.dev/4663/0xbB4Ec2D827854040C23c2EB6511d3532b4589f8f) |
| ArbiPerpRouter v1 (retired) | [`0xfb149B552724D596867d75fEDEF15AE4E2c11AAc`](https://robinhoodchain.blockscout.com/address/0xfb149B552724D596867d75fEDEF15AE4E2c11AAc) | [Sourcify exact match](https://repo.sourcify.dev/4663/0xfb149B552724D596867d75fEDEF15AE4E2c11AAc) |

Contracts, not tokens: never send funds to them directly. The live v3 set was deployed on 2026-12-10 (blocks 134,367,929 to 134,367,961) from the dedicated ArbiPerp wallet `0x56625FC59d95C04428b79DE91B7C7B9B4F9a84ec`, which owns the router and the gate; router fee 0. In GateV3 the coin and the buy adapter are fixed at deploy: there is no `setToken` and no `setAdapter`. The retired v2 and v1 contracts were deployed by and still belong to `0xAcac431840CAC07644Fa2cA7465ecCcd23E38B95`.

What they depend on:

| | Address |
|---|---|
| Uniswap v3 factory | `0x1f7d7550B1b028f7571E69A784071F0205FD2EfA` |
| USDG (6 decimals) | `0x5fc5360D0400a0Fd4f2af552ADD042D716F1d168` |
| Robinhood stock token code hash | `0x6c1fdd40002dcb440c7fff6a84171404d279ccb057803b65826f7546acd65630` |
| Perp venue | Hyperliquid stock perps (xyz market) |

## How it works

1. **Pick a stock** on the [board](https://arbiperp.com/app): spot price from its Robinhood Chain pool, perp mark and
   hourly funding from the stock perp, basis between them.
2. **Get a pass** from ArbiPerpGateV3: burn 10,000 $ARBIPERP or pay 0.001 ETH (bought back and burned). 24 hours each, passes stack.
3. **Spot leg** through ArbiPerpRouter: buy (or sell) the stock token for USDG in one canonical pool, quote equals fill.
4. **Perp leg** with a trading key made in your browser and approved once: short (or long) the same size.
5. **Close** any time: selling the token never needs a pass.

Full write-up: [docs/how-it-works.md](docs/how-it-works.md).

## What is in this repository

This is a partial release: the on-chain contracts, their tests, ABIs, deployments and read-only examples.
The web app, board API and the perp signing client run at [arbiperp.com](https://arbiperp.com).

```
contracts/src      ArbiPerpRouter.sol, ArbiPerpGateV3.sol, ArbiPerpV4Buy.sol (and the retired gates)
contracts/test     mainnet-fork tests (43)
contracts/script   deploy script
abi/               ABIs for both contracts
deployments.json   addresses, blocks, dependencies
examples/          quote.mjs (spot quote), pass.mjs (gate state), pools.json (27 board pools)
docs/              how it works
```

## Run it

```
# quote 100 USDG of NVDA through the live router
node examples/quote.mjs NVDA 100

# pass terms, burn totals, and whether a wallet holds a pass
node examples/pass.mjs 0xYourWallet

# tests on a fork of Robinhood Chain mainnet
cd contracts
forge install foundry-rs/forge-std --no-git
forge test --fork-url https://rpc.mainnet.chain.robinhood.com
```

## Risks

Funding changes every hour and can flip sign. Pool depth limits size. The two legs fill one after the other, so prices
can move in between. A perp can be liquidated if its margin runs out. Not investment advice.

## License

MIT
