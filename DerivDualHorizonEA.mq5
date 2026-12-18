#property copyright "Created for demo testing"
#property version   "1.00"
#property strict
#property description "Demo-first dual-horizon EA with percentage risk controls. No profit guarantee."

#include <Trade/Trade.mqh>

CTrade trade;

input group "Safety and execution"
input bool   DemoAccountsOnly          = true;
input ulong  MagicNumber               = 26121801;
input double RiskPerTradePct           = 0.25;
input double MaxDailyLossPct           = 1.50;
input double MaxAccountDrawdownPct     = 10.0;
input int    MaxTradesPerDay           = 0;       // 0 = unlimited; daily loss controls still apply
input int    MaxSpreadPoints           = 50;
input int    SlippagePoints            = 20;
input bool   ClosePositionsOnSafetyStop= true;

input group "Trading modes"
input bool   EnableIntraday             = true;
input bool   EnableSwing                = true;
input ENUM_TIMEFRAMES IntradaySignalTF  = PERIOD_M15;
input ENUM_TIMEFRAMES IntradayTrendTF   = PERIOD_H1;
input ENUM_TIMEFRAMES SwingSignalTF     = PERIOD_H1;
input ENUM_TIMEFRAMES SwingTrendTF      = PERIOD_H4;
input int    TradingStartHour           = 7;
input int    TradingEndHour             = 21;

input group "Signal rules"
input int    FastEMAPeriod              = 20;
input int    SlowEMAPeriod              = 50;
input int    TrendEMAPeriod             = 200;
input int    RSIPeriod                  = 14;
input double BuyRSIMin                  = 52.0;
input double BuyRSIMax                  = 70.0;
input double SellRSIMin                 = 30.0;
input double SellRSIMax                 = 48.0;
input int    ATRPeriod                  = 14;
input double StopATRMultiple            = 2.0;
input double RewardRiskRatio            = 2.0;

input group "Position management"
input bool   UseBreakEven               = true;
input double BreakEvenAtR               = 1.0;
input bool   UseATRTrailingStop          = true;
input double TrailATRMultiple           = 2.0;

datetime lastIntradayBar = 0;
datetime lastSwingBar = 0;
int      currentDayKey = -1;
double   dayStartEquity = 0.0;
double   peakEquity = 0.0;
bool     safetyStopped = false;

string PeakKey()
{
   return "DDHEA_PEAK_" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + "_" + _Symbol;
}

string DayKeyName()
{
   return "DDHEA_DAY_" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + "_" + _Symbol;
}

string DayEquityKey()
{
   return "DDHEA_DAYEQ_" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + "_" + _Symbol;
}

int DayKey(datetime when)
{
   MqlDateTime value;
   TimeToStruct(when, value);
   return value.year * 1000 + value.day_of_year;
}

void ResetDayIfNeeded()
{
   int key = DayKey(TimeTradeServer());
   if(key != currentDayKey)
   {
      currentDayKey = key;
      dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
      safetyStopped = false;
      GlobalVariableSet(DayKeyName(), currentDayKey);
      GlobalVariableSet(DayEquityKey(), dayStartEquity);
      Print("New trading day. Starting equity: ", DoubleToString(dayStartEquity, 2));
   }
}

bool IsNewBar(ENUM_TIMEFRAMES timeframe, datetime &lastBar)
{
   datetime bar = iTime(_Symbol, timeframe, 0);
   if(bar <= 0 || bar == lastBar)
      return false;
   lastBar = bar;
   return true;
}

double IndicatorValue(int handle, int buffer, int shift)
{
   double values[1];
   if(handle == INVALID_HANDLE || CopyBuffer(handle, buffer, shift, 1, values) != 1)
      return EMPTY_VALUE;
   return values[0];
}

double EMA(ENUM_TIMEFRAMES timeframe, int period, int shift)
{
   int handle = iMA(_Symbol, timeframe, period, 0, MODE_EMA, PRICE_CLOSE);
   double value = IndicatorValue(handle, 0, shift);
   if(handle != INVALID_HANDLE)
      IndicatorRelease(handle);
   return value;
}

double RSI(ENUM_TIMEFRAMES timeframe, int shift)
{
   int handle = iRSI(_Symbol, timeframe, RSIPeriod, PRICE_CLOSE);
   double value = IndicatorValue(handle, 0, shift);
   if(handle != INVALID_HANDLE)
      IndicatorRelease(handle);
   return value;
}

double ATR(ENUM_TIMEFRAMES timeframe, int shift)
{
   int handle = iATR(_Symbol, timeframe, ATRPeriod);
   double value = IndicatorValue(handle, 0, shift);
   if(handle != INVALID_HANDLE)
      IndicatorRelease(handle);
   return value;
}

bool HasOurPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == MagicNumber)
         return true;
   }
   return false;
}

int TradesOpenedToday()
{
   MqlDateTime nowParts;
   TimeToStruct(TimeTradeServer(), nowParts);
   nowParts.hour = 0;
   nowParts.min = 0;
   nowParts.sec = 0;
   datetime start = StructToTime(nowParts);
   if(!HistorySelect(start, TimeTradeServer()))
      return 0;

   int count = 0;
   for(int i = 0; i < HistoryDealsTotal(); ++i)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0)
         continue;
      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol)
         continue;
      if((ulong)HistoryDealGetInteger(ticket, DEAL_MAGIC) != MagicNumber)
         continue;
      if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY) == DEAL_ENTRY_IN)
         ++count;
   }
   return count;
}

double NormalizeVolume(double volume)
{
   double minimum = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maximum = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0.0)
      return 0.0;
   volume = MathFloor(volume / step) * step;
   volume = MathMax(minimum, MathMin(maximum, volume));
   return NormalizeDouble(volume, 8);
}

double VolumeForRisk(ENUM_ORDER_TYPE orderType, double entry, double stop)
{
   double riskMoney = AccountInfoDouble(ACCOUNT_EQUITY) * RiskPerTradePct / 100.0;
   double lossForOneLot = 0.0;
   if(!OrderCalcProfit(orderType, _Symbol, 1.0, entry, stop, lossForOneLot))
      return 0.0;
   lossForOneLot = MathAbs(lossForOneLot);
   if(lossForOneLot <= 0.0)
      return 0.0;

   double raw = riskMoney / lossForOneLot;
   double minimum = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double normalized = NormalizeVolume(raw);
   if(raw < minimum)
   {
      Print("Trade skipped: broker minimum volume would exceed configured risk.");
      return 0.0;
   }
   return normalized;
}

bool TradingHourAllowed()
{
   MqlDateTime now;
   TimeToStruct(TimeTradeServer(), now);
   if(TradingStartHour == TradingEndHour)
      return true;
   if(TradingStartHour < TradingEndHour)
      return now.hour >= TradingStartHour && now.hour < TradingEndHour;
   return now.hour >= TradingStartHour || now.hour < TradingEndHour;
}

void CloseOurPositions(string reason)
{
   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == MagicNumber)
      {
         if(!trade.PositionClose(ticket))
            Print("Could not close position ", ticket, ": ", trade.ResultRetcodeDescription());
      }
   }
   Print("Safety stop: ", reason);
}

bool SafetyAllowsTrading()
{
   ResetDayIfNeeded();
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(equity > peakEquity)
   {
      peakEquity = equity;
      GlobalVariableSet(PeakKey(), peakEquity);
   }

   double dailyLossPct = dayStartEquity > 0.0 ? 100.0 * (dayStartEquity - equity) / dayStartEquity : 0.0;
   double drawdownPct = peakEquity > 0.0 ? 100.0 * (peakEquity - equity) / peakEquity : 0.0;
   string reason = "";
   if(dailyLossPct >= MaxDailyLossPct)
      reason = "daily equity loss limit reached";
   else if(drawdownPct >= MaxAccountDrawdownPct)
      reason = "maximum account drawdown reached";

   if(reason != "")
   {
      if(!safetyStopped && ClosePositionsOnSafetyStop)
         CloseOurPositions(reason);
      safetyStopped = true;
      return false;
   }
   return !safetyStopped;
}

int Signal(ENUM_TIMEFRAMES signalTF, ENUM_TIMEFRAMES trendTF)
{
   double fast1 = EMA(signalTF, FastEMAPeriod, 1);
   double fast2 = EMA(signalTF, FastEMAPeriod, 2);
   double slow1 = EMA(signalTF, SlowEMAPeriod, 1);
   double slow2 = EMA(signalTF, SlowEMAPeriod, 2);
   double trend = EMA(trendTF, TrendEMAPeriod, 1);
   double trendClose = iClose(_Symbol, trendTF, 1);
   double rsi = RSI(signalTF, 1);
   if(fast1 == EMPTY_VALUE || fast2 == EMPTY_VALUE || slow1 == EMPTY_VALUE ||
      slow2 == EMPTY_VALUE || trend == EMPTY_VALUE || rsi == EMPTY_VALUE)
      return 0;

   bool crossedUp = fast2 <= slow2 && fast1 > slow1;
   bool crossedDown = fast2 >= slow2 && fast1 < slow1;
   if(crossedUp && trendClose > trend && rsi >= BuyRSIMin && rsi <= BuyRSIMax)
      return 1;
   if(crossedDown && trendClose < trend && rsi >= SellRSIMin && rsi <= SellRSIMax)
      return -1;
   return 0;
}

void TryOpen(int direction, ENUM_TIMEFRAMES timeframe, string mode)
{
   if(direction == 0 || HasOurPosition() ||
      (MaxTradesPerDay > 0 && TradesOpenedToday() >= MaxTradesPerDay))
      return;

   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;
   if((tick.ask - tick.bid) / _Point > MaxSpreadPoints)
   {
      Print(mode, " signal skipped: spread too wide.");
      return;
   }

   double atr = ATR(timeframe, 1);
   if(atr == EMPTY_VALUE || atr <= 0.0)
      return;

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double entry = direction > 0 ? tick.ask : tick.bid;
   double stopDistance = atr * StopATRMultiple;
   double stop = direction > 0 ? entry - stopDistance : entry + stopDistance;
   double target = direction > 0 ? entry + stopDistance * RewardRiskRatio
                                 : entry - stopDistance * RewardRiskRatio;
   stop = NormalizeDouble(stop, digits);
   target = NormalizeDouble(target, digits);
   ENUM_ORDER_TYPE orderType = direction > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double volume = VolumeForRisk(orderType, entry, stop);
   if(volume <= 0.0)
      return;

   bool placed = direction > 0
      ? trade.Buy(volume, _Symbol, 0.0, stop, target, "DDH-" + mode)
      : trade.Sell(volume, _Symbol, 0.0, stop, target, "DDH-" + mode);
   if(!placed)
      Print(mode, " order rejected: ", trade.ResultRetcodeDescription());
   else
      Print(mode, " trade opened. Volume=", volume, " SL=", stop, " TP=", target);
}

void ManagePositions()
{
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol ||
         (ulong)PositionGetInteger(POSITION_MAGIC) != MagicNumber)
         continue;

      ENUM_POSITION_TYPE type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double currentSL = PositionGetDouble(POSITION_SL);
      double target = PositionGetDouble(POSITION_TP);
      string comment = PositionGetString(POSITION_COMMENT);
      ENUM_TIMEFRAMES managementTF = StringFind(comment, "SWING") >= 0 ? SwingSignalTF : IntradaySignalTF;
      double atr = ATR(managementTF, 1);
      if(atr == EMPTY_VALUE || atr <= 0.0)
         continue;
      double price = type == POSITION_TYPE_BUY ? tick.bid : tick.ask;
      double initialRisk = RewardRiskRatio > 0.0 ? MathAbs(target - open) / RewardRiskRatio
                                                : MathAbs(open - currentSL);
      if(initialRisk <= 0.0)
         continue;

      double candidate = currentSL;
      if(UseBreakEven && MathAbs(price - open) >= initialRisk * BreakEvenAtR)
         candidate = type == POSITION_TYPE_BUY ? MathMax(candidate, open) : MathMin(candidate, open);

      if(UseATRTrailingStop)
      {
         double trail = type == POSITION_TYPE_BUY ? price - atr * TrailATRMultiple
                                                  : price + atr * TrailATRMultiple;
         candidate = type == POSITION_TYPE_BUY ? MathMax(candidate, trail) : MathMin(candidate, trail);
      }

      candidate = NormalizeDouble(candidate, digits);
      bool improves = type == POSITION_TYPE_BUY ? candidate > currentSL && candidate < price
                                                : candidate < currentSL && candidate > price;
      if(improves && !trade.PositionModify(ticket, candidate, target))
         Print("Stop update failed for ", ticket, ": ", trade.ResultRetcodeDescription());
   }
}

int OnInit()
{
   if(DemoAccountsOnly && (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE) != ACCOUNT_TRADE_MODE_DEMO)
   {
      Print("EA refused to start: DemoAccountsOnly is enabled and this is not a demo account.");
      return INIT_FAILED;
   }
   if(RiskPerTradePct <= 0.0 || RiskPerTradePct > 1.0 || MaxDailyLossPct <= 0.0 ||
      MaxAccountDrawdownPct <= 0.0 || StopATRMultiple <= 0.0 || RewardRiskRatio <= 0.0)
   {
      Print("Invalid risk or strategy inputs.");
      return INIT_PARAMETERS_INCORRECT;
   }

   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(SlippagePoints);
   trade.SetTypeFillingBySymbol(_Symbol);
   currentDayKey = DayKey(TimeTradeServer());
   if(GlobalVariableCheck(DayKeyName()) && GlobalVariableCheck(DayEquityKey()) &&
      (int)GlobalVariableGet(DayKeyName()) == currentDayKey)
      dayStartEquity = GlobalVariableGet(DayEquityKey());
   else
   {
      dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
      GlobalVariableSet(DayKeyName(), currentDayKey);
      GlobalVariableSet(DayEquityKey(), dayStartEquity);
   }
   peakEquity = GlobalVariableCheck(PeakKey()) ? GlobalVariableGet(PeakKey()) : dayStartEquity;
   peakEquity = MathMax(peakEquity, dayStartEquity);
   GlobalVariableSet(PeakKey(), peakEquity);
   Print("DerivDualHorizonEA initialized on ", _Symbol, ". Demo-only=", DemoAccountsOnly);
   return INIT_SUCCEEDED;
}

void OnTick()
{
   if(!SafetyAllowsTrading())
      return;
   ManagePositions();
   if(!TradingHourAllowed() || HasOurPosition())
      return;

   if(EnableIntraday && IsNewBar(IntradaySignalTF, lastIntradayBar))
      TryOpen(Signal(IntradaySignalTF, IntradayTrendTF), IntradaySignalTF, "INTRADAY");
   if(EnableSwing && !HasOurPosition() && IsNewBar(SwingSignalTF, lastSwingBar))
      TryOpen(Signal(SwingSignalTF, SwingTrendTF), SwingSignalTF, "SWING");
}
