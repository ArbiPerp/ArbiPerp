// Quote a carry's spot leg on Robinhood Chain with no dependencies.
// node examples/quote.mjs NVDA 100      -> stock out for 100 USDG
// node examples/quote.mjs NVDA 0.5 sell -> USDG out for 0.5 NVDA
import { readFileSync } from 'node:fs';

const RPC = process.env.RPC || 'https://rpc.mainnet.chain.robinhood.com';
const ROUTER = '0xCf4473f508336F27c6361a2111b14419a1306724';
const POOLS = JSON.parse(readFileSync(new URL('./pools.json', import.meta.url)));

const [sym = 'NVDA', amount = '100', side = 'buy'] = process.argv.slice(2);
const pool = POOLS[sym.toUpperCase()];
if (!pool) throw new Error(`no pool for ${sym}; try one of ${Object.keys(POOLS).join(' ')}`);

const word = (hex) => hex.replace(/^0x/, '').padStart(64, '0');
const units = (v, d) => { const [i, f = ''] = String(v).split('.'); return BigInt(i + f.padEnd(d, '0').slice(0, d)); };
const fmt = (raw, d) => { const s = raw.toString().padStart(d + 1, '0'); return s.slice(0, -d) + '.' + s.slice(-d).slice(0, 6); };

async function call(data) {
  const r = await fetch(RPC, { method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'eth_call', params: [{ to: ROUTER, data }, 'latest'] }) });
  const j = await r.json();
  if (j.error) throw new Error(j.error.message);
  return BigInt(j.result);
}

// quoteOpen(address,uint256) 0x14133acf / quoteClose(address,uint256) 0x6f9529bf
const buy = side !== 'sell';
const amt = units(amount, buy ? 6 : 18);
const out = await call((buy ? '0x14133acf' : '0x6f9529bf') + word(pool) + word(amt.toString(16)));
console.log(buy ? `${amount} USDG -> ${fmt(out, 18)} ${sym} (pool ${pool})` : `${amount} ${sym} -> ${fmt(out, 6)} USDG (pool ${pool})`);
