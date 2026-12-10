// Read ArbiPerpGateV3 (the live pass gate): pass terms, burn totals and whether a wallet holds a pass.
// node examples/pass.mjs [wallet]
const RPC = process.env.RPC || 'https://rpc.mainnet.chain.robinhood.com';
const GATE = '0x2FbA5Db9B6932380a2aA099B53d8260328881f3b';
const wallet = process.argv[2];

const sel = {
  burnAmount: '0x486a7e6b', ethPrice: '0xff186b2e', passSeconds: '0x00a6e501', token: '0xfc0c546a',
  pending: '0xe20ccec3', totalTokenBurned: '0x2221466c', totalBoughtBurned: '0x7b5a8ad0',
  passesBurn: '0xc781f58a', passesEth: '0x22570e0b', totalEthIn: '0x76776b9f',
};
async function call(data) {
  const r = await fetch(RPC, { method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'eth_call', params: [{ to: GATE, data }, 'latest'] }) });
  const j = await r.json();
  if (j.error) throw new Error(j.error.message);
  return j.result;
}
const e18 = (h) => Number(BigInt(h)) / 1e18;
const v = {};
for (const [k, s] of Object.entries(sel)) v[k] = await call(s);
console.log({
  token: '0x' + v.token.slice(-40),
  burnPerPass: e18(v.burnAmount),
  ethPerPass: e18(v.ethPrice),
  passHours: Number(BigInt(v.passSeconds)) / 3600,
  passesByBurn: Number(BigInt(v.passesBurn)),
  passesByEth: Number(BigInt(v.passesEth)),
  burnedFromWallets: e18(v.totalTokenBurned),
  boughtBackAndBurned: e18(v.totalBoughtBurned),
  ethIn: e18(v.totalEthIn),
  ethWaitingToBuy: e18(v.pending),
});
if (wallet) {
  const until = Number(BigInt(await call('0xf00b36c7' + wallet.replace(/^0x/, '').toLowerCase().padStart(64, '0'))));
  console.log(until * 1000 > Date.now() ? `pass active until ${new Date(until * 1000).toISOString()}` : 'no active pass');
}
