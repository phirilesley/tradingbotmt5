# V3 demo experiment

Keep V2 installed. V3 Auto increased trade count and lost money on both synthetic indices in the 2026 replay. Neither the daily target nor capital preservation is assured. Use the tester first. This build refuses real accounts.

## Run a comparison

In MT5 Strategy Tester select TradingBot V3 / AdaptiveDemoEA, single test, USD 10,000 hedging demo, M15, real ticks, January 1 to December 18 2026 (end exclusive). Test Boom 500 Index and Crash 500 Index separately. Run without visual mode for speed, then enable it to see the dashboard. Inputs StrategyMode 0 selects automatic, 1 aligned original, 2 breakout alone, 3 reversal alone. The tester simulates orders even with SignalsOnly enabled. Compare to V2 StructureSpikeConfluenceEA with the same dates, deposit and symbol. Check actual fees, spread, gaps and Journal. No native V3 tester results yet.

On a demo chart keep SignalsOnly true. The dashboard shows the last closed signal evaluation, market direction, rule or rejection and current status. Entry checks occur during the first minute of a new bar. Boom only buys, Crash only sells. The hourly 200 EMA must agree. A prior 20-bar efficiency ratio selects breakout above or at 0.30, reversal at or below 0.18, or mixed in between. Auto tries the aligned original first, including mixed markets. New rules require a 12-bar breakout or failed break and recovery. FX and metals use aligned MultiRegime as the first rule. No tick counting or daily profit cutoff.

Use an isolated demo for any forward execution. Never mix V2 and V3 automated charts on the same account. They share risk state but V2 does not recognize V3 ownership for emergency closes. V3 uses a separate identifier and recognizes the V2 family. Retains V2 price stops, trailing, spread, exposure, news, cooldown and account limits (0.10% planned risk per entry, 0.30% portfolio, 1% day, 5% peak). Gaps and execution failures can exceed limits. Signals-only does not manage positions.

## Read comparison.csv

Each row is a separate offline simulation. Bots 1, 2, 3 are V2 Structure, Pullback, Multi. 4 and 4.5 approximate the two V2 crossover legs separately with smoothed RSI, without their shared-position competition. 5 is V3 Auto and 6 through 8 are modes 1 through 3. Never add rows together. The 2025 window and first 351 days of 2026 were previously examined, so neither is fresh validation.

Net is USD across the whole period. Hit counts UTC calendar days with at least USD 10 realized net, red counts negative days and quiet counts days without a close. Open exposure may exist on quiet days. Trades still open at the end are marked out. SampledDDpct is sampled peak-to-equity decline and can miss intrabar losses. Cost is an additional hypothetical round-trip charge per lot (0 or 10), independent of the sizing reserve. Multiplier labels scenarios 1 and 2 only. Both include identical modeled spreads and slippage. See ../RESULTS.md for OHLC assumptions. Synthetic bar spreads may underestimate executable costs. No swap, broker rejections, calendar or actual tick path. Results are estimates, not income forecasts.

Run from repository root with a connected demo, MetaTrader5 Python package and Node 24.

    node --test tests/check.mjs tests/v3check.mjs
    py -B tests/history.py --synthetics | node tests/compare.mjs
    py -B tests/history.py | node tests/compare.mjs

Compile AdaptiveDemoEA.mq5 alongside Engine.mqh and Rules.mqh in MetaEditor. Keep the V3 headers together in their own directory.
