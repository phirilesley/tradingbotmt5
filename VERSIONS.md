# TradingBot version register · 19 December 2026

The [build manifest](builds.csv) records SHA-256 for all 14 installed binaries. Use the folder as well as the name when selecting a tester run.

| Family | V2 root | V3 folder | V4 folder |
|---|---|---|---|
| StructureSpikeConfluenceEA | Structure and spikes M15 | Same entry | Same entry |
| TrendPullbackEA | Pullback H1 | Same entry | Same entry |
| MultiRegimeEA | Retest, pullback or reversal M15 | Same entry | Same entry |
| DerivDualHorizonEA | Crossovers M15 and H1 | Same entry | Same entry |
| Adaptive | None | AdaptiveDemoEA | DailyRiskDemoEA |

V2 069bef9 remains untouched. V3 59b088b added the adaptive dashboard and regime selection. This release adds four classic V3.01 builds using the original signal functions with demo-only checks, market state and rejection messages. The previously installed adaptive V3 binary is preserved. Its original engine predates the new identifiers. V3 classic identifiers are 26122031 through 26122034 in the table order. V3 adaptive is 26121903.

V4 classic identifiers are 26122041 through 26122044. Adaptive is 26121904. V4 has a separate account namespace. All five use the same cash risk controls. Only Structure and Adaptive accept Boom and Crash indices. Never run different versions together on an automated account. Older builds cannot manage all newer positions. Use one EA at a time on an isolated USD hedging demo. Leave signals-only enabled on charts. Tester simulates execution regardless. None was attached during installation.

## V4 experiment

Retain the 2 ATR initial stop and round size down. Reject unaffordable lots. Budget is at most USD 2 or 0.10% of equity, whichever is lower. Combined planned exposure up to USD 10 or 0.30%. Stop new entries and attempt to flatten V4 positions at a USD 10 or 1% equity decline from first observation of broker day, whichever comes first. Retain persistent 5% peak halt. These are triggers, never guaranteed maximum losses. Gaps, fees, disconnects and slippage matter.

Use a USD 5 gross target per trade. Attempt an entry-price stop at USD 1.50 gross gain and trail USD 1.25 behind at USD 2.50 gross gain, subject to broker distance limits. Costs can turn a price break-even into a net loss. USD 10 per day is a measurement only. No trade-count or daily profit ceiling.

## Verification

Run node --test tests/check.mjs tests/v3check.mjs tests/versioncheck.mjs. Compile each mq5 in its own version directory using MetaEditor. Check each installed EX5 against builds.csv. The nine additions compiled cleanly. Existing V2 and AdaptiveDemoEA binaries were hash checked. No new native full MT5 tester runs were completed.

[Replay results](v4/comparison.csv) use the [V3 comparison conventions](v3/README.md), with bot 5 now V4 Adaptive. Run py -B tests/history.py with no flag, --micro or --synthetics and pipe each into node tests/daily-replay.mjs. Gross cash exits are approximated at bar boundaries. Micro coverage starts in 2026 for this comparison. Each row stands alone. Days are UTC and evaluated on realized results. Costs of 0 or 10 per lot are scenarios, separate from the unchanged USD 10 per lot sizing reserve. With the fallback reserve at 0.20 minimum lots the reserve alone consumes USD 2. Thus Boom and Crash cannot fit any positive stop when using that fallback. Do not lower the reserve without verified costs. No row reached USD 10 on any day. Separate crossover legs approximate the dual strategy. Test actual fills and fees in MT5 before drawing conclusions.

[Freqtrade](https://www.freqtrade.io/en/latest/plugins/) documents cooldowns and drawdown protections. These methods limit exposure and do not demonstrate profitability. The [CFTC advisory](https://www.cftc.gov/PressRoom/PressReleases/8854-24) explains the risks of guaranteed bot income claims.


## V4 in-place changes since 87b8187

All five V4 files retain their existing names and ownership identifiers. The dollar budget, portfolio protection and day halt remain. The dashboard estimates minimum lot risk on the attached symbol using the closed-bar ATR, current quote and broker profit calculation. It shows V4 symbol and bot deal gains, losses and net since broker midnight. The rejected-bar count covers evaluated bars since attachment or midnight, excludes periods with open positions and counts both crossover frames independently. Account equity changes include other positions. The goal does not force or stop orders.

The demo estimates fees from a matched entry and exit over 30 days for the same symbol, doubling the largest observed per-lot one-way commission plus fee. No pair means the fallback reserve applies. This is a sample, not a guaranteed tariff. It excludes overnight swaps and unlinked account charges. Tester uses the fallback. No credentials or personal deal records are stored. Spread and stop checks use the broker quote. The new gross break-even and trailing settings above do not guarantee net profit.

DailyRiskDemoEA StrategyMode 4 separately tests shallow pullbacks and five-bar range reversals. Auto remains unchanged for entries. Test in MT5 using a single EA with real ticks on a USD hedging demo before considering any forward experiment. Keep SignalsOnly enabled. Existing classic entries retain their original logic.

The 162 independent replay scenarios use bot 9 for mode 4. Scenario 1 uses the USD 10 sizing reserve and no additional charge, 2 reserves and charges USD 10 per lot, 3 models zero reserve and commission. Spreads and slippage still apply. Scenario 3 is sensitivity analysis only. No test reached the daily goal. Native MT5 testing of the revised builds remains outstanding. Previous comparison is in Git at 87b8187. All 27 automated checks passed.

## V4 optional short index test

Use only TradingBot V4 / DailyRiskDemoEA or StructureSpikeConfluenceEA on Boom 500 Index or Crash 500 Index. Choose M1 or M5 in both the tester and the SignalTimeframe input, StrategyMode 0 where available. Both bots use the same short strategy. Test one at a time. The normal M15 default remains. Keep signals-only on charts. Do not enable automatic trading based on these losing results.

Short mode requires the closed M15 close against EMA50 and closed H1 close against EMA200 to agree with the index direction. Buy Boom recoveries or six-bar breaks and sell Crash reversals or breakdowns. Maximum spread becomes 25% of prior ATR for this mode versus 12% normally. The stop remains two ATR, sized down to the allowed volume. Gross target defaults to USD 4, configurable from 3 to 6. Entry-price protection starts at USD 1 gross, trailing at USD 1.50 with a USD 1 gap. Broker distances and gaps may prevent protection. No daily profit ceiling. No changes to the USD 2 planned budget or daily loss threshold.

Run py -B tests/index-history.py | node tests/daily-replay.mjs with the connected demo. See v4/index-comparison.csv. Bot 10 represents the common short mode. UTC 19 November through 18 December 2026. Earlier stops are marked early=True. False uses the previous thresholds with the same new entry logic and target. The comparison uses prior bar spread with a floor of the spread sampled at extraction, modeled slippage and closed-bar trailing. Entry windows across missing short bars were excluded. These are approximations, not native tick tests. Reserve 10 is the fallback per lot and blocks the 0.20 minimum. Reserve 0 is a sensitivity case, with no additional commission. A paired Boom demo trade had no recorded fees, Crash fees remain unverified. No tested short setup was profitable overall. Do not relax the cap to force trades.

## V4 entry study (M1 and M5, Boom 500 and Crash 500 only)

On DailyRiskDemoEA and StructureSpikeConfluenceEA, IndexFilters defaults to false. Set IndexRoute to 0 for both setups, 6 for recovery alone or 7 for breakout alone. Use IndexTargetUSD 3 or 4 for the small profit comparison. Inputs only apply to the short index mode. Keep these tests in Strategy Tester. No deployment recommendation.

Filtering skips a candle or either of its two predecessors at least 2.5 times the earlier average true range. It rejects closes with more than 35% opposing wick or a five-bar run over 2.5 ATR. Breaks require a close at least 0.15 ATR past the boundary and a body at least half the range. These heuristics cannot identify future failed breaks with certainty.

Run py -B tests/index-history.py | node tests/daily-replay.mjs --accuracy for JSON lines. The archived accuracy.csv expands stats by state (0 unstable, 1 trend, 2 range, 3 mixed) and reasons by rejection code (11 route, 12 spike, 13 exhaustion, 14 weak break). State records the 20-bar price efficiency on entry. The classifications use the prior closed bars. Each replay starts flat. Previous assumptions on bid candles and costs apply, using zero added commission and no reserve to isolate the signals. The historical feed has gaps. Entries are excluded for incomplete short windows but price paths across gaps remain unknown. Daily stops, drawdowns and exit order are approximations.

UTC November 2–10 and 11–18 were previously unused for these short-entry tests. November 19–December 18 is the old window. These are historical subsets, not independent forward validation. Aggregate dollars below are descriptive sums across independent instrument and timeframe replays, not one account. Do not add different route runs. Dollar targets are gross per trade.

| Both routes | Nov 2–18 trades / net | Nov 19–Dec 18 trades / net |
|---|---|---|
| $4 original | 192 / -39.29 | 397 / -124.69 |
| $4 filtered | 108 / -25.87 | 240 / -101.74 |
| $3 original | 197 / -55.72 | 404 / -139.19 |
| $3 filtered | 109 / -28.09 | 241 / -117.08 |

With filters and $4, breakout alone returned +0.20 and -23.36, recovery alone -20.96 and -96.98. Both routes together lost most in ranges in the earlier window and mixed conditions in the later one. The highest dollar loss also depends on how often that state appeared. Fewer entries did not establish better accuracy. No live claims. 29 automated checks passed.

## V4 five-window review

Run py -B tests/index-history.py --windows | node tests/daily-replay.mjs --windows with a connected demo. See v4/windows.csv for 80 historical simulations ending before 20 December 2026 UTC. Each nested period starts flat with USD 10,000. Do not sum windows or interpret them as independent validation. M5 covers all five periods. M1 covers only the last month, week and day at the observed 100,000 bar limit. Short windows are checked for at least 98 percent bar coverage and boundary coverage. Gaps can distort exits. The short setup needs continuous entry bars.

Each market uses the same USD 4 target, early stops and USD 2 risk limit. Each row is a separate optimistic bar simulation with spread floor in points, modeled slippage and zero extra commission or reserve. Actual fees for Crash are unverified. No swap or tick execution model. A positive row means positive rounded net with trades. No strategy met that criterion in all five windows. One daily result is weak evidence. Even a pass would need new forward data.

Route 0 combines entries. 6 isolates recoveries. 7 isolates breakouts. Experimental 8 requires a filtered break followed by a closed retest at the prior level with trend confirmation at entry. It remains offline only. M5 route 8 lost USD 7.63 across 11 Boom trades and USD 12.07 across 45 Crash trades in six months. Reduced trade counts alone do not justify promotion. Installed V4 unchanged.

### V4 Range Break experiment, 28 December 2026

DailyRiskDemoEA on M15 only, Range Break 100 Index or Range Break 200 Index. Set StrategyMode to 5 for a return inside the preceding 20-bar channel or 6 for a close beyond it. Mode 0 remains the default. Use the demo Strategy Tester with real ticks before any forward evaluation. Planned risk remains USD 2 per trade with a USD 10 daily loss threshold and USD 5 gross target. Fills may exceed planned losses.

Run tests/range-history.py with MetaTrader5 on a connected demo, piping stdout into node tests/daily-replay.mjs. The exported v4/range-results.csv uses bot 15 for mode 5 and 16 for mode 6. Each USD 10,000 replay starts flat. UTC dates exclude the end date. The January development sample ends before September 28. The last 91 days are separate from development. Other windows overlap. Selecting the best result across markets requires fresh confirmation.

M15 bid bars, next open entry, previous spread with a 10 point floor, two points adverse slippage on entry and stop exits, stop first on ambiguous bars. The sizing reserve is USD 10 per lot. Costs of zero or USD 10 per round-trip lot are scenarios, not verified commissions. Trailing stops update at bar close. Tick sequence, margin checks, execution failures, financing and other bots are not simulated. Hit counts days with at least USD 10 realized. Drawdown is sampled. This is an offline approximation, not MT5 execution.

### V4 Range Break 1:3 update

Modes 5 and 6 now set the initial target to at least three times planned dollar risk after sizing, allowing for estimated round-trip fees and slippage at both ends. The initial stop, USD 2 cap, USD 10 daily threshold and trailing exits are unchanged. Actual fills, costs and early exits can change realized results. Other modes keep their prior targets. Check Experts for Ready 3R after reload.

The same M15 replay now produces range-3r.csv. Use --legacy-fixed for the original range-results.csv. This comparison reuses historical data and is not independent forward validation.

### V4 dual timeframe Range Break demo

On Range Break 100 or 200 keep SignalTimeframe M15. RangeScanM5 defaults on for modes 5 through 10. Turn it off for M15 alone. Mode 5 remains strict reversal. 7 includes turns up to 0.35 ATR from an edge, 8 checks trend continuation, 9 checks a breakout and next-bar retest, 10 checks 7/8/9 in order. M15 takes priority over M5. Updated charts share the account lock and allow only one Range Break position. Do not mix with older builds. Existing planned 3R, risk, trailing and cooldown protections apply.

Export tests/range-history.py normally and with --five to two JSONL files. Run node tests/range-combined.mjs normal.jsonl five.jsonl to reproduce v4/range-combined.csv. All windows end December 28 exclusive UTC, start flat at USD 10000 and overlap. Four M5 bars missing per market. Require 52 contiguous prior bars for signals. Replay uses M5 for exits in all comparisons, 20 point minimum spread, two points adverse entry and stop slippage, USD 10 reserve per lot and zero or USD 10 modeled fees per lot. Stops take priority, trailing updates at bar close. Simultaneous cross-market signals favor 200 in replay, actual tick order can differ. Daily realized P/L can exceed the equity stop threshold due to carried exposure and fills. No margin, tick-level execution, swap or network modeling. M5 alone is a research comparison. These are reused data and selection results, not forward performance.

### V4 Range Break shared risk and stop checks, December 29

RangeSlots defaults to 3 on DailyRiskDemoEA. Set to 1 for a single position. Only later same-direction signals on this symbol qualify. No additions while any existing position is below its opening price for a buy or above it for a sell. Same-bar signals share a duplicate key. Initial shares of remaining USD 2 are 60%, 55% and the remainder. The daily equity budget also accounts for open mark-to-stop exposure. Fees use at least the configured reserve. Existing protected positions retain their tickets and original exits subject to normal trailing and safety logic.

Skip stops inside the broker minimum plus one tick and the larger of spread or twice deviation. Use OrderCheck and recheck the quote before sending. Do not retry 10016 on the same signal. Verify the new ticket, not the oldest position. These measures cannot guarantee fills or cap actual slippage.

Append --slots to the range-combined replay command for range-slots.csv. Guard 0 is the previous single-position baseline. Guard 1 adds clearance to entries and trailing. Adds counts new trades with another position open. Uses the same historical sample and price assumptions as above. No server preflight simulation, latency or actual fill guarantees. Three positions reduced simulated profit versus one in the six-month Range Break 200 comparison. Use demo only.
### V4 SpikeReversalEA

Independent demo-only EA. Select TradingBot V4 / SpikeReversalEA in Strategy Tester on Boom 500 Index M1, USD hedging, real ticks. Variant 1 uses H1 and M5 zone with M1 TRIX 14/8. Variant 2 uses daily and H1 direction with an impulse and pullback. Default 3 combines 1 with daily and a second swing. These are interpretations of the examples. No Telegram dependency or licensed binaries. Defaults to signals on demo charts. Tester simulates orders. SignalsOnly false enables demo execution. Use separately on a flat demo without other EAs. Distinct safety state, single minimum lot, $2 planned cap, $10 daily threshold, 3R goal, 30 minute timeout. No assurance of profitable performance.

In v4/spikes run py export_history.py > bars.jsonl with MetaTrader5 and numpy on an open USD demo, then node replay.mjs bars.jsonl. replay.csv uses the exported December 29 snapshot. Dates UTC, end exclusive, windows overlap. M1 offline approximation uses SpikeDecision and modeled stops, 10 points each way, $1 per lot reserve charged, spread floor from snapshot, stop first, cooldown and daily realized-loss filter. No broker fills, tick chronology, margin or native execution validation. Only five trades for the positive sample.

Separate preliminary paper model and Telegram tracker use py scanner.py with optional --watch. Local folder %LOCALAPPDATA%\V4SpikeWatch takes single-channel result.json or manual.csv with time,symbol,side,inferred in Zimbabwe local time. Over-budget outcomes are hypothetical. Its earlier TRIX model uses no commission, 30 minutes and a 3R target. Not the EA replay. Do not publish local data.

### V4 SpikeReversalEA demo risk menu

Default is alerts only. Cautious uses the smallest lot with a $2 combined budget, $10 daily threshold and 3x target. A/B/C budget $10/$25/$50 per entry. Custom uses the entered dollar budget. D uses exact lots and has variable risk. Unsupported volumes are skipped. Outside Cautious, zero disables the corresponding daily threshold or target. Remaining daily room can limit larger plans. Stops, time exit and peak equity guard remain. One to three slots allow later qualifying entries. Losses can exceed estimates.

Run node v4/spikes/risk-replay.mjs with the exported spikes.jsonl path and save stdout as UTF-8 risk-results.csv in v4/spikes. Run py v4/spikes/report.py to rebuild the comparison. Offline M1 simulations use estimated fees, spread, execution and margin. The overlapping 1, 7, 28 and 56 day samples ending before Dec 29 2026 are exploratory. Verify separately in MT5 using real ticks and fresh demo data.

### V4 spike chart preview

Show V4 watch zone, setup and filled orders draws an outline around the previous 12 reference M5 bars' support (Boom) or resistance (Crash), plus or minus half the prior M1 ATR. The bot checks the last five M1 extremes and a close back across the level. A setup must still pass risk and order checks. The pullback strategy has no zone. Hover over a V4 fill arrow for the confirmed opening price. Markers cover this session only. External indicator drawings are independent.

The optional offline --confirm flag on risk-replay.mjs requires a completed M1 close beyond the prior high for buys or prior low for sells. See confirmation.csv alongside risk-results.csv. The filter remains experimental and is excluded from EA execution.
