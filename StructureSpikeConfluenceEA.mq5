#property copyright "Clean-room implementation for transparent testing"
#property version   "1.00"
#property strict
#property description "Structure, pullback and spike/rejection confluence EA. No profit guarantee."

#include <Trade/Trade.mqh>
CTrade trade;

enum TradeBiasMode
{
   BIAS_BOTH = 0,
   BIAS_BUY_ONLY = 1,
   BIAS_SELL_ONLY = 2
};

input group "Account safety"
input bool   DemoAccountsOnly           = true;
input ulong  MagicNumber                = 26121802;
input double RiskPerTradePct            = 0.25;
input double MaxDailyLossPct            = 1.50;
input double MaxAccountDrawdownPct      = 10.0;
input int    MaxTradesPerDay            = 0;       // 0 = unlimited qualifying signals
input bool   ClosePositionsOnSafetyStop = true;

input group "Execution"
input ENUM_TIMEFRAMES SignalTimeframe   = PERIOD_M15;
input ENUM_TIMEFRAMES TrendTimeframe    = PERIOD_H1;
input TradeBiasMode AllowedDirection    = BIAS_BOTH;
input int    TradingStartHour           = 7;
input int    TradingEndHour             = 21;
input int    MaxSpreadPoints            = 50;
input int    SlippagePoints             = 20;

input group "Confluence rules"
input int    TrendEMAPeriod              = 200;
input int    ATRPeriod                   = 14;
input int    StructureLookback           = 50;
input int    PatternLookback             = 80;
input int    SwingWing                   = 3;
input double LevelProximityATR           = 0.45;
input double PatternToleranceATR         = 0.45;
input int    PatternMinSeparationBars    = 5;
input double SpikeRangeATR               = 1.80;
input double RejectionWickBodyRatio      = 1.50;
input double OTEStart                    = 0.618;
input double OTEEnd                      = 0.786;
input int    MinimumConfluenceScore      = 3;
input bool   RequireTrendAlignment       = true;

input group "Stops and management"
input double StopATRMultiple             = 2.0;
input double RewardRiskRatio             = 2.0;
input bool   UseBreakEven                = true;
input double BreakEvenAtR                = 1.0;
input bool   UseATRTrailingStop          = true;
input double TrailATRMultiple            = 2.0;

datetime lastSignalBar = 0;
int      currentDayKey = -1;
double   dayStartEquity = 0.0;
double   peakEquity = 0.0;
bool     safetyStopped = false;

string StateKey(string suffix)
{
   return "SSCEA_" + suffix + "_" + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + "_" + _Symbol;
}

int DateKey(datetime value)
{
   MqlDateTime parts;
   TimeToStruct(value, parts);
   return parts.year * 1000 + parts.day_of_year;
}

double BufferValue(int handle, int buffer, int shift)
{
   double values[1];
   if(handle == INVALID_HANDLE || CopyBuffer(handle, buffer, shift, 1, values) != 1)
      return EMPTY_VALUE;
   return values[0];
}

double EMA(ENUM_TIMEFRAMES tf, int period, int shift)
{
   int handle = iMA(_Symbol, tf, period, 0, MODE_EMA, PRICE_CLOSE);
   double result = BufferValue(handle, 0, shift);
   if(handle != INVALID_HANDLE) IndicatorRelease(handle);
   return result;
}

double ATR(ENUM_TIMEFRAMES tf, int shift)
{
   int handle = iATR(_Symbol, tf, ATRPeriod);
   double result = BufferValue(handle, 0, shift);
   if(handle != INVALID_HANDLE) IndicatorRelease(handle);
   return result;
}

bool NewBar()
{
   datetime bar = iTime(_Symbol, SignalTimeframe, 0);
   if(bar <= 0 || bar == lastSignalBar) return false;
   lastSignalBar = bar;
   return true;
}

bool HasPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == MagicNumber) return true;
   }
   return false;
}

int TradesToday()
{
   MqlDateTime parts;
   TimeToStruct(TimeTradeServer(), parts);
   parts.hour = 0; parts.min = 0; parts.sec = 0;
   if(!HistorySelect(StructToTime(parts), TimeTradeServer())) return 0;
   int count = 0;
   for(int i = 0; i < HistoryDealsTotal(); ++i)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket > 0 && HistoryDealGetString(ticket, DEAL_SYMBOL) == _Symbol &&
         (ulong)HistoryDealGetInteger(ticket, DEAL_MAGIC) == MagicNumber &&
         (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY) == DEAL_ENTRY_IN) ++count;
   }
   return count;
}

void ResetDay()
{
   int today = DateKey(TimeTradeServer());
   if(today == currentDayKey) return;
   currentDayKey = today;
   dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   safetyStopped = false;
   GlobalVariableSet(StateKey("DAY"), today);
   GlobalVariableSet(StateKey("DAYEQ"), dayStartEquity);
}

void CloseOurPositions(string reason)
{
   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == MagicNumber)
         if(!trade.PositionClose(ticket)) Print("Close failed: ", trade.ResultRetcodeDescription());
   }
   Print("Safety stop: ", reason);
}

bool SafetyAllowsTrading()
{
   ResetDay();
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(equity > peakEquity)
   {
      peakEquity = equity;
      GlobalVariableSet(StateKey("PEAK"), peakEquity);
   }
   double dailyLoss = dayStartEquity > 0.0 ? 100.0 * (dayStartEquity - equity) / dayStartEquity : 0.0;
   double drawdown = peakEquity > 0.0 ? 100.0 * (peakEquity - equity) / peakEquity : 0.0;
   string reason = dailyLoss >= MaxDailyLossPct ? "daily equity loss limit" :
                   drawdown >= MaxAccountDrawdownPct ? "account drawdown limit" : "";
   if(reason != "")
   {
      if(!safetyStopped && ClosePositionsOnSafetyStop) CloseOurPositions(reason);
      safetyStopped = true;
      return false;
   }
   return !safetyStopped;
}

bool TradingHours()
{
   MqlDateTime now;
   TimeToStruct(TimeTradeServer(), now);
   if(TradingStartHour == TradingEndHour) return true;
   if(TradingStartHour < TradingEndHour) return now.hour >= TradingStartHour && now.hour < TradingEndHour;
   return now.hour >= TradingStartHour || now.hour < TradingEndHour;
}

bool IsPivotLow(int shift)
{
   double value = iLow(_Symbol, SignalTimeframe, shift);
   for(int i = 1; i <= SwingWing; ++i)
      if(value >= iLow(_Symbol, SignalTimeframe, shift-i) || value >= iLow(_Symbol, SignalTimeframe, shift+i)) return false;
   return true;
}

bool IsPivotHigh(int shift)
{
   double value = iHigh(_Symbol, SignalTimeframe, shift);
   for(int i = 1; i <= SwingWing; ++i)
      if(value <= iHigh(_Symbol, SignalTimeframe, shift-i) || value <= iHigh(_Symbol, SignalTimeframe, shift+i)) return false;
   return true;
}

bool DoubleBottom(double atr)
{
   int recent = -1, older = -1;
   for(int s = SwingWing + 1; s < PatternLookback - SwingWing; ++s)
   {
      if(!IsPivotLow(s)) continue;
      if(recent < 0) recent = s;
      else if(s - recent >= PatternMinSeparationBars) { older = s; break; }
   }
   if(recent < 0 || older < 0) return false;
   return MathAbs(iLow(_Symbol, SignalTimeframe, recent) - iLow(_Symbol, SignalTimeframe, older)) <= atr * PatternToleranceATR;
}

bool DoubleTop(double atr)
{
   int recent = -1, older = -1;
   for(int s = SwingWing + 1; s < PatternLookback - SwingWing; ++s)
   {
      if(!IsPivotHigh(s)) continue;
      if(recent < 0) recent = s;
      else if(s - recent >= PatternMinSeparationBars) { older = s; break; }
   }
   if(recent < 0 || older < 0) return false;
   return MathAbs(iHigh(_Symbol, SignalTimeframe, recent) - iHigh(_Symbol, SignalTimeframe, older)) <= atr * PatternToleranceATR;
}

void RecentRange(double &low, double &high)
{
   low = DBL_MAX; high = -DBL_MAX;
   for(int s = 2; s < StructureLookback + 2; ++s)
   {
      low = MathMin(low, iLow(_Symbol, SignalTimeframe, s));
      high = MathMax(high, iHigh(_Symbol, SignalTimeframe, s));
   }
}

bool BullishRejection(double atr)
{
   double o=iOpen(_Symbol,SignalTimeframe,1), c=iClose(_Symbol,SignalTimeframe,1);
   double h=iHigh(_Symbol,SignalTimeframe,1), l=iLow(_Symbol,SignalTimeframe,1);
   double body=MathMax(MathAbs(c-o), _Point), lower=MathMin(o,c)-l, range=h-l;
   return c > o && lower/body >= RejectionWickBodyRatio && range >= atr;
}

bool BearishRejection(double atr)
{
   double o=iOpen(_Symbol,SignalTimeframe,1), c=iClose(_Symbol,SignalTimeframe,1);
   double h=iHigh(_Symbol,SignalTimeframe,1), l=iLow(_Symbol,SignalTimeframe,1);
   double body=MathMax(MathAbs(c-o), _Point), upper=h-MathMax(o,c), range=h-l;
   return c < o && upper/body >= RejectionWickBodyRatio && range >= atr;
}

bool BullishSpike(double atr)
{
   double o=iOpen(_Symbol,SignalTimeframe,1), c=iClose(_Symbol,SignalTimeframe,1);
   return c > o && iHigh(_Symbol,SignalTimeframe,1)-iLow(_Symbol,SignalTimeframe,1) >= atr*SpikeRangeATR;
}

bool BearishSpike(double atr)
{
   double o=iOpen(_Symbol,SignalTimeframe,1), c=iClose(_Symbol,SignalTimeframe,1);
   return c < o && iHigh(_Symbol,SignalTimeframe,1)-iLow(_Symbol,SignalTimeframe,1) >= atr*SpikeRangeATR;
}

bool InBullishOTE(double low, double high, double price)
{
   if(high <= low) return false;
   double upper = high - (high-low)*OTEStart;
   double lower = high - (high-low)*OTEEnd;
   return price >= lower && price <= upper;
}

bool InBearishOTE(double low, double high, double price)
{
   if(high <= low) return false;
   double lower = low + (high-low)*OTEStart;
   double upper = low + (high-low)*OTEEnd;
   return price >= lower && price <= upper;
}

int ConfluenceSignal(string &reason)
{
   double atr=ATR(SignalTimeframe,1);
   double ema=EMA(TrendTimeframe,TrendEMAPeriod,1);
   double trendClose=iClose(_Symbol,TrendTimeframe,1);
   if(atr == EMPTY_VALUE || ema == EMPTY_VALUE || atr <= 0.0) return 0;
   double low, high; RecentRange(low,high);
   double close=iClose(_Symbol,SignalTimeframe,1);
   bool bullTrend=trendClose>ema, bearTrend=trendClose<ema;

   int buy=0, sell=0;
   string buyWhy="", sellWhy="";
   if(bullTrend) { ++buy; buyWhy+="trend "; }
   if(bearTrend) { ++sell; sellWhy+="trend "; }
   if(close-low <= atr*LevelProximityATR) { ++buy; buyWhy+="support "; }
   if(high-close <= atr*LevelProximityATR) { ++sell; sellWhy+="resistance "; }
   if(DoubleBottom(atr)) { ++buy; buyWhy+="double-bottom "; }
   if(DoubleTop(atr)) { ++sell; sellWhy+="double-top "; }
   if(InBullishOTE(low,high,close)) { ++buy; buyWhy+="bullish-OTE "; }
   if(InBearishOTE(low,high,close)) { ++sell; sellWhy+="bearish-OTE "; }
   if(BullishRejection(atr) || BullishSpike(atr)) { ++buy; buyWhy+="bullish-rejection/spike "; }
   if(BearishRejection(atr) || BearishSpike(atr)) { ++sell; sellWhy+="bearish-rejection/spike "; }

   if(AllowedDirection != BIAS_SELL_ONLY && buy >= MinimumConfluenceScore &&
      (!RequireTrendAlignment || bullTrend) && buy > sell)
   { reason="BUY score="+IntegerToString(buy)+" ["+buyWhy+"]"; return 1; }
   if(AllowedDirection != BIAS_BUY_ONLY && sell >= MinimumConfluenceScore &&
      (!RequireTrendAlignment || bearTrend) && sell > buy)
   { reason="SELL score="+IntegerToString(sell)+" ["+sellWhy+"]"; return -1; }
   return 0;
}

double NormalizeVolume(double raw)
{
   double min=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN), max=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   if(step <= 0.0 || raw < min) return 0.0;
   return NormalizeDouble(MathMax(min,MathMin(max,MathFloor(raw/step)*step)),8);
}

double RiskVolume(ENUM_ORDER_TYPE type, double entry, double stop)
{
   double oneLotLoss=0.0;
   if(!OrderCalcProfit(type,_Symbol,1.0,entry,stop,oneLotLoss) || MathAbs(oneLotLoss)<=0.0) return 0.0;
   return NormalizeVolume(AccountInfoDouble(ACCOUNT_EQUITY)*RiskPerTradePct/100.0/MathAbs(oneLotLoss));
}

void OpenTrade(int direction, string reason)
{
   if(direction==0 || HasPosition() || (MaxTradesPerDay>0 && TradesToday()>=MaxTradesPerDay)) return;
   MqlTick tick; if(!SymbolInfoTick(_Symbol,tick)) return;
   if((tick.ask-tick.bid)/_Point > MaxSpreadPoints) { Print("Skipped: spread too wide"); return; }
   double atr=ATR(SignalTimeframe,1); if(atr==EMPTY_VALUE || atr<=0.0) return;
   double entry=direction>0?tick.ask:tick.bid, distance=atr*StopATRMultiple;
   int digits=(int)SymbolInfoInteger(_Symbol,SYMBOL_DIGITS);
   double stop=NormalizeDouble(direction>0?entry-distance:entry+distance,digits);
   double target=NormalizeDouble(direction>0?entry+distance*RewardRiskRatio:entry-distance*RewardRiskRatio,digits);
   ENUM_ORDER_TYPE type=direction>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
   double volume=RiskVolume(type,entry,stop); if(volume<=0.0) { Print("Skipped: volume below broker minimum"); return; }
   bool ok=direction>0?trade.Buy(volume,_Symbol,0.0,stop,target,"SSC BUY"):
                       trade.Sell(volume,_Symbol,0.0,stop,target,"SSC SELL");
   if(ok) Print("Opened ",reason," volume=",volume," SL=",stop," TP=",target);
   else Print("Order rejected: ",trade.ResultRetcodeDescription());
}

void ManagePosition()
{
   MqlTick tick; if(!SymbolInfoTick(_Symbol,tick)) return;
   double atr=ATR(SignalTimeframe,1); if(atr==EMPTY_VALUE || atr<=0.0) return;
   for(int i=PositionsTotal()-1;i>=0;--i)
   {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0 || PositionGetString(POSITION_SYMBOL)!=_Symbol || (ulong)PositionGetInteger(POSITION_MAGIC)!=MagicNumber) continue;
      ENUM_POSITION_TYPE type=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double open=PositionGetDouble(POSITION_PRICE_OPEN), sl=PositionGetDouble(POSITION_SL), tp=PositionGetDouble(POSITION_TP);
      double price=type==POSITION_TYPE_BUY?tick.bid:tick.ask;
      double initialRisk=RewardRiskRatio>0.0?MathAbs(tp-open)/RewardRiskRatio:MathAbs(open-sl);
      double candidate=sl;
      if(UseBreakEven && MathAbs(price-open)>=initialRisk*BreakEvenAtR)
         candidate=type==POSITION_TYPE_BUY?MathMax(candidate,open):MathMin(candidate,open);
      if(UseATRTrailingStop)
      {
         double trail=type==POSITION_TYPE_BUY?price-atr*TrailATRMultiple:price+atr*TrailATRMultiple;
         candidate=type==POSITION_TYPE_BUY?MathMax(candidate,trail):MathMin(candidate,trail);
      }
      candidate=NormalizeDouble(candidate,(int)SymbolInfoInteger(_Symbol,SYMBOL_DIGITS));
      bool improves=type==POSITION_TYPE_BUY?candidate>sl&&candidate<price:candidate<sl&&candidate>price;
      if(improves && !trade.PositionModify(ticket,candidate,tp)) Print("Stop update failed");
   }
}

int OnInit()
{
   if(DemoAccountsOnly && (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO)
   { Print("DemoAccountsOnly is enabled"); return INIT_FAILED; }
   if(RiskPerTradePct<=0.0 || RiskPerTradePct>1.0 || MinimumConfluenceScore<1 ||
      OTEStart<=0.0 || OTEEnd>=1.0 || OTEStart>=OTEEnd) return INIT_PARAMETERS_INCORRECT;
   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(SlippagePoints);
   trade.SetTypeFillingBySymbol(_Symbol);
   currentDayKey=DateKey(TimeTradeServer());
   if(GlobalVariableCheck(StateKey("DAY")) && GlobalVariableCheck(StateKey("DAYEQ")) &&
      (int)GlobalVariableGet(StateKey("DAY"))==currentDayKey) dayStartEquity=GlobalVariableGet(StateKey("DAYEQ"));
   else { dayStartEquity=AccountInfoDouble(ACCOUNT_EQUITY); GlobalVariableSet(StateKey("DAY"),currentDayKey); GlobalVariableSet(StateKey("DAYEQ"),dayStartEquity); }
   peakEquity=GlobalVariableCheck(StateKey("PEAK"))?GlobalVariableGet(StateKey("PEAK")):dayStartEquity;
   peakEquity=MathMax(peakEquity,dayStartEquity); GlobalVariableSet(StateKey("PEAK"),peakEquity);
   Print("StructureSpikeConfluenceEA initialized on ",_Symbol);
   return INIT_SUCCEEDED;
}

void OnTick()
{
   if(!SafetyAllowsTrading()) return;
   ManagePosition();
   if(!TradingHours() || HasPosition() || !NewBar()) return;
   string reason="";
   OpenTrade(ConfluenceSignal(reason),reason);
}
