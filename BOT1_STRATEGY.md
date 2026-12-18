# Bot 1 · Structure and spike confirmation

Version 2 uses price and time data from MT5. It has no dependency on downloaded indicators, licence keys, DLLs or outside services. It is an independent interpretation of the indicator names. It cannot establish what the original compiled files do.

## Entries

1. Use the last closed H1 candle versus its 200 EMA to set direction for M15 signals. Choosing H1 signals moves the trend filter to H4.
2. Calculate ATR as the simple mean of the 14 true ranges preceding the signal. A signal spanning more than 3 ATR or opening more than 1 ATR away from the previous close is rejected.
3. Require a candle closing in the chosen direction, at least 1 ATR wide and in the final 30% of its range. It must have either a rejection wick at least 1.5 times its body, or a range of at least 1.8 ATR with a body of at least 55% of that range.
4. Require at least one of the following confirmations.
   - The close is within 0.45 ATR of the relevant 50-bar boundary, on the intact side.
   - The earlier high and low are in the correct order for a 61.8% to 78.6% retracement.
   - Two swings within 0.45 ATR and separated by at least five bars form a double top or bottom. Both pivots require three closed neighbours on each side. The most recent pivot must be within 12 bars. The intervening move must be at least 1 ATR from both extremes. Require the first close through the intervening high or low without a later invalidating pivot breach before the signal.
5. Run the execution and account checks in [the shared engine](GuardedEngine.mqh).

This replaces the old three-point score. A candle that has already spiked provides evidence about that candle only. It says nothing certain about the next spike.

## Instruments

Boom 300, 500 and 1000 Index allow buys only. Crash 300, 500 and 1000 Index allow sells only. The synthetic path has no clock or economic calendar restriction. FX and metal charts use two-way entries with the shared session and calendar rules. Each instance reads one chart.

Deriv [cautions against relying on indicators for most synthetic indices](https://deriv.com/markets/derived-indices/synthetic-indices). Treat every symbol as an experiment. See [test results and limitations](RESULTS.md) before considering any demo automation.
