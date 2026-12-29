// Run the arithmetic subset of our own Rules.mqh in a JS context. No MQL
// terminal functions are emulated here. Do not use with third-party sources.
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';

const source = readFileSync(new URL('../v4/Rules.mqh', import.meta.url), 'utf8');
const js = source.slice(source.indexOf('#define STRUCTURE ')).replace('int selected=0;', 'let selected={};')
  .replace(/^#define (\w+) (\d+)\s*$/gm, 'const $1=$2;')
  .replace(/^(?:double|bool|int) (\w+)\(([^)]*)\)/gm, (_, name, params) => {
    const args = params.replace(/BAR_SET/g, 'b').replace(/\b(double|int|bool)\s+&?/g, '');
    return 'function ' + name + '(' + args + ')';
  })
  .replace(/\bwhich\s*=(?!=)/g, 'which.id=')
  .replace(/\b(int|double|bool) /g, 'let ');

export const api = runInNewContext(js + '\n({SpikeCash,SpikeSize,SpikeHalt,SpikeRoom,RangeBudget,RangeClearance,ExtraRange,RangeGross,RangeSignal,FilterIndex,IndexEntry,IndexStop,SmallMove,DollarStop,Candidate,MarketState,RemainingBudget,HaltLevel,NeedsExitCheck,ExitVerified,RoundLots,ImprovedStop,NearLevel,PriorATR,NecklineBreak,SelectSetup})',
  { MathMax: Math.max, MathMin: Math.min, MathAbs: Math.abs, MathFloor: Math.floor },
  { timeout: 1000, contextCodeGeneration: { strings: false, wasm: false } });

export function signal(bars, bot, trend, fast, slow) {
  const which = {};
  const side = api.SelectSetup(bars, bot, trend, fast, slow, api.PriorATR(bars), which);
  return side ? side * which.id : 0;
}




