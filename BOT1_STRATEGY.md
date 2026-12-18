# Bot 1: Structure and Spike Confluence

This is a clean-room strategy inspired only by the visible concepts suggested by the supplied filenames. It does not copy, decode, call, or bypass licensing on third-party EX5 binaries.

## Signal score

On each completed signal-timeframe candle, the EA independently scores buys and sells:

1. Price direction relative to the higher-timeframe 200 EMA.
2. Proximity to recent support or resistance.
3. Confirmed pivot-based double bottom or double top.
4. Position inside a 61.8%-78.6% retracement zone of the recent range.
5. Large directional candle or rejection wick relative to ATR.

The default entry requires at least three aligned conditions, a higher buy score than sell score (or vice versa), and agreement with the 200 EMA trend. Rules use closed candles only.

## Intended configurations

- Forex/metals research: `BIAS_BOTH`, M15 signals, H1 trend.
- Boom research: `BIAS_BUY_ONLY`; symbol-specific backtesting is mandatory.
- Crash research: `BIAS_SELL_ONLY`; symbol-specific backtesting is mandatory.

These Boom/Crash direction presets are research hypotheses, not evidence that spikes can be predicted.

## Safety defaults

- Demo accounts only until the input is deliberately disabled.
- 0.25% equity risk per trade.
- 1.5% daily equity loss stop.
- 10% peak-equity drawdown stop.
- No profit ceiling and no fixed daily trade ceiling.
- One EA position per chart symbol.
- ATR-based initial stop, take-profit, break-even and trailing stop.

## Known limitations

- This is version 1 and has not yet passed a Deriv historical backtest.
- Recent-range support/resistance and OTE are deliberately simple and transparent.
- Double-top/bottom detection confirms pivots after `SwingWing` bars, so it is delayed by design rather than repainting an unconfirmed pivot.
- There is no economic-news filter yet.
- Spread limits are points, not pips, and must be configured for each exact Deriv symbol.
