#include <Trade/Trade.mqh>
#include "Rules.mqh"

// Shared across this suite in ONE terminal on ONE hedging account.
input group "Execution"
#ifdef SPIKE_RESEARCH
const int StrategyMode=11;
const bool RangeScanM5=false;
const ENUM_TIMEFRAMES SignalTimeframe=PERIOD_M1;
enum SpikeRiskChoice
{
   CAUTIOUS=0, // Cautious - smallest lot, $2 total risk
   CASH_A=1,   // A - up to $10 per trade
   CASH_B=2,   // B - up to $25 per trade
   CASH_C=3,   // C - up to $50 per trade
   LOT_D=4,    // D - fixed lots, dollar risk varies
   PERSONAL=5  // Custom - use my dollar amount below
};
enum SpikePattern
{
   ZONE_TURN=1, // 1 - Turn near support or resistance
   IMPULSE=2,   // 2 - Pullback after a spike
   TWO_SWINGS=3 // 3 - Double top or bottom with daily trend
};
input bool SignalsOnly=true; // Only show alerts? False allows demo trades
input SpikePattern SpikeVariant=TWO_SWINGS; // When to enter
input group "How much to risk on demo"
input SpikeRiskChoice RiskChoice=CAUTIOUS; // Choose a risk plan
input double CustomDollars=10; // Custom only - dollars per trade
input double FixedLots=0.10; // D only - exact lot size
input int RangeSlots=1; // Most trades open together (1 to 3)
input group "Exits for A, B, C, D and Custom"
input double DailyLimit=10; // Daily loss limit in dollars (0 turns it off)
input double RewardMultiple=3; // Profit goal per $1 risk (0 removes target)
input group "Cautious always uses $10 daily and $3 per $1"
input double CostReservePerLot=1.0; // Estimated fees in dollars per lot
const double RiskPerTradePct=0.1;
const int StartHour=7,EndHour=21,NewsWindowMinutes=30;
const int MaxDeviationPoints=10,ExtraSpreadPointsCap=0;
const bool IndexFilters=false;
const int IndexRoute=0;
const double IndexTargetUSD=4;
double SpikeDay(){return RiskChoice==CAUTIOUS?10:DailyLimit;}
double Ratio(){return RiskChoice==CAUTIOUS?3:RewardMultiple;}
#include "SpikeMap.mqh"
#else
#ifdef CLASSIC_RULES
const int StrategyMode=0;
const bool RangeScanM5=false;
#else
input int StrategyMode=0; // Mode 5 edge, 6 break, 7 near, 8 trend, 9 retest, 10 mix
input bool RangeScanM5=true; // Range M15 also checks M5
#endif
input bool SignalsOnly=true;             // Alerts on charts. Tester always simulates orders.

input double CostReservePerLot=10.0;
input ENUM_TIMEFRAMES SignalTimeframe=PERIOD_M15;
input double RiskPerTradePct=0.10;       // Can reduce, cannot exceed 0.10%
input int MaxDeviationPoints=10;

input int ExtraSpreadPointsCap=0;        // 0 relies on relative spread filter
input int StartHour=7;                   // Server time for FX and metals
input int EndHour=21;
input int NewsWindowMinutes=30;          // High importance, both sides of event
double Ratio(){return 3;}
#endif


CTrade broker;
const ulong legacyMagic=26121801;
const ulong structureMagic=26121802;
const ulong trendMagic=26121803;
const ulong regimeMagic=26121804;
ulong eaMagic;
string regime="Waiting",decision="Waiting for first closed candle";
datetime checkedAt=0;
int rejectDay=-1, rejects=0;
string fit="Waiting for closed bars";
double fees=0;
bool sampled=false;
bool shortIndex=false;
bool DualRange() { return StrategyMode>=5 && RangeScanM5; }
double rangeStop=0;
int quarterHandle=INVALID_HANDLE;
#ifndef SPIKE_RESEARCH
input int RangeSlots=3; // Range positions sharing $2, 1 to 3


input bool IndexFilters=false; // M1/M5 reject spikes, exhaustion and weak breaks
input int IndexRoute=0; // 0 both, 6 recovery only, 7 breakout only
input double IndexTargetUSD=4.0; // M1/M5 synthetic target, USD 3 to 6
#endif

// Use the largest observed one-way charge doubled. Require both sides
// of one position in this account and symbol, otherwise keep the reserve.
bool MultiRange() { return StrategyMode>=5 && RangeSlots>1; }
double FeeRate(string symbol)
{
   if(tester || !HistorySelect(TimeCurrent()-30*86400,TimeCurrent())) return CostReservePerLot;
   double rate=0;
   ulong closed=0;
   bool paired=false;
   for(int i=HistoryDealsTotal()-1;i>=0;i--)
   {
      ulong key=HistoryDealGetTicket(i);
      if(key==0 || HistoryDealGetString(key,DEAL_SYMBOL)!=symbol) continue;
      double vol=HistoryDealGetDouble(key,DEAL_VOLUME);
      if(vol<=0) continue;
      rate=MathMax(rate,2*(MathAbs(HistoryDealGetDouble(key,DEAL_COMMISSION))+
                             MathAbs(HistoryDealGetDouble(key,DEAL_FEE)))/vol);
      ulong pos=(ulong)HistoryDealGetInteger(key,DEAL_POSITION_ID);
      long leg=HistoryDealGetInteger(key,DEAL_ENTRY);
      if(leg==DEAL_ENTRY_OUT) closed=pos;
      if(leg==DEAL_ENTRY_IN && closed!=0 && closed==pos) paired=true;
   }
   if(symbol==_Symbol) sampled=paired;
   return paired ? rate : MathMax(rate,CostReservePerLot);
}

string Ledger()
{
   datetime now=TimeCurrent();
   if(!HistorySelect((datetime)((now/86400)*86400),now)) return "History unavailable";
   double gains=0,losses=0;
   for(int i=0;i<HistoryDealsTotal();i++)
   {
      ulong key=HistoryDealGetTicket(i);
      if(key==0 || (ulong)HistoryDealGetInteger(key,DEAL_MAGIC)!=eaMagic ||
         HistoryDealGetString(key,DEAL_SYMBOL)!=_Symbol) continue;
      double amount=HistoryDealGetDouble(key,DEAL_PROFIT)+HistoryDealGetDouble(key,DEAL_SWAP)
         +HistoryDealGetDouble(key,DEAL_COMMISSION)+HistoryDealGetDouble(key,DEAL_FEE);
      gains+=MathMax(amount,0);
      losses+=MathMin(amount,0);
   }
   return StringFormat("Today USD  +%.2f   losses %.2f   net %.2f   rejected bars %d",
      gains,losses,gains+losses,rejectDay==(int)(now/86400)?rejects:0);
}

string Reason(int code)
{
   switch(code)
   {
      case 4:return "Shallow pullback";
      case 5:return "Short range reversal";
      case -9:return "No small move";
      case -1:return "Volatility or price gap outside limits";
      case -2:return "Hourly trend conflicts with allowed direction";
      case -3:return "Original pattern absent or against trend";
      case -4:return "Market state outside selected rules";
      case -5:return "Directional candle body below 0.25 ATR";
      case -6:return "Moving averages disagree with trend";
      case -7:return "No channel break or price already extended";
      case -8:return "No failed break back inside range";
      case 1:return "Aligned original setup";
      case 2:return "Channel breakout";
      case 3:return "Range reversal";
   }
   return "Waiting";
}
long account;
string server,scope,baseCcy,quoteCcy,panelMessage="Starting";
bool tester,synthetic=false;
int bias=0;
datetime nextCheck=0,newsExpires=0;
bool newsBlocked=true;
double equityAtOpen=0,peakEquity=0;
int stopped=0;

struct Frame
{
   ENUM_TIMEFRAMES tf;
   int fast,slow,trend,rsi;
   datetime consumed;
};
Frame mainFrame,secondFrame;

void Report(string message)
{
   if(message!=panelMessage) Print(message);
   panelMessage=message;
}

bool SameAccount()
{
   if(AccountInfoInteger(ACCOUNT_LOGIN)!=account || AccountInfoString(ACCOUNT_SERVER)!=server) return false;
   if(tester || AccountInfoInteger(ACCOUNT_TRADE_MODE)==ACCOUNT_TRADE_MODE_DEMO) return true;
   return false;
}

bool ObserveOnly() { return SignalsOnly && !tester; }

bool CanSend()
{
   return SameAccount() && !ObserveOnly() && (tester || TerminalInfoInteger(TERMINAL_CONNECTED)) &&
          TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) && MQLInfoInteger(MQL_TRADE_ALLOWED) &&
          AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) && AccountInfoInteger(ACCOUNT_TRADE_EXPERT);
}

// An exclusive file handle serializes the read/check/send sequence across charts.
// OS releases the lock on terminal exit. A failed acquisition skips this tick.
class AccountLock
{
   int handle;
public:
   AccountLock(void) { handle=INVALID_HANDLE; }
   bool Acquire(void)
   {
      handle=FileOpen(scope+"lock",FILE_BIN|FILE_READ|FILE_WRITE);
      return handle!=INVALID_HANDLE;
   }
   ~AccountLock(void) { if(handle!=INVALID_HANDLE) FileClose(handle); }
};

bool Store(string name,double value)
{
   if(GlobalVariableSet(scope+name,value)!=0) return true;
   Report("Risk state unavailable. Entries paused.");
   return false;
}

bool Managed(ulong id)
{
#ifdef SPIKE_RESEARCH
   return id==eaMagic;
#else
   return (id>26122040 && id<=26122044) || id==26121904;
#endif
}

bool Accepted(bool sent,string operation)
{
   uint code=broker.ResultRetcode();
   if(sent && code==TRADE_RETCODE_DONE) return true;
   PrintFormat("%s unconfirmed, code %u, %s",operation,code,broker.ResultRetcodeDescription());
   return false;
}

// Called only with the lock held. Pending liquidation survives a server midnight.
// Do not touch untagged or manual positions.
bool Flatten()
{
   bool flat=true;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0) { flat=false; continue; }
      ulong owner=(ulong)PositionGetInteger(POSITION_MAGIC);
      if(!Managed(owner)) continue;
      if(!CanSend()) { flat=false; continue; }
      string symbol=PositionGetString(POSITION_SYMBOL);
      broker.SetExpertMagicNumber(owner);
      if(!broker.SetTypeFillingBySymbol(symbol)) { flat=false; continue; }
      bool sent=broker.PositionClose(ticket);
      bool done=Accepted(sent,"Emergency close");
      if(!ExitVerified(sent,done,PositionSelectByTicket(ticket))) flat=false;
   }
   broker.SetExpertMagicNumber(eaMagic);
   return flat;
}

bool SetEmergency(int level)
{
   bool saved=Store("pending",1);
   if(!Store("halt",level)) saved=false;
   GlobalVariablesFlush();
   stopped=level;
   return saved;
}

// Observe on the first quote of a broker day. A peak halt never auto-resets.
bool UpdateSafety(datetime now,double equity)
{
   if(equity<0) equity=0;
   int day=(int)(now/86400);
   if(!GlobalVariableCheck(scope+"day"))
   {
      if(equity<=0 || GlobalVariableCheck(scope+"peak") || !Store("start",equity) ||
         !Store("peak",equity) || !Store("halt",0) || !Store("pending",0) ||
         !Store("retry",0) || !Store("day",day)) return false;
      GlobalVariablesFlush();
   }
   double stamp,halt,pending,retry;
   if(!GlobalVariableGet(scope+"day",stamp) || !GlobalVariableGet(scope+"start",equityAtOpen) ||
      !GlobalVariableGet(scope+"peak",peakEquity) || !GlobalVariableGet(scope+"halt",halt) ||
      !GlobalVariableGet(scope+"pending",pending) || !GlobalVariableGet(scope+"retry",retry) ||
      stamp>day || peakEquity<=0 || equityAtOpen<=0)
   {
      Report("Incomplete risk state. Entries blocked.");
      return false;
   }
   bool rollover=day>stamp;
   if(rollover && equity>0)
   {
      equityAtOpen=equity;
      if(!Store("start",equity) || !Store("day",day)) return false;
   }
   if(equity>peakEquity)
   {
      peakEquity=equity;
      if(!Store("peak",peakEquity)) return false;
   }
#ifdef SPIKE_RESEARCH
   stopped=SpikeHalt(equity,peakEquity,equityAtOpen,SpikeDay(),(int)halt,rollover);
#else
   stopped=HaltLevel(equity,equityAtOpen,peakEquity,(int)halt,rollover);
#endif
   if(stopped!=(int)halt)
   {
      if(stopped>0)
      {
         if(!SetEmergency(stopped)) return false;
         pending=1;
      }
      else if(!Store("halt",0)) return false;
   }
   if(rollover) GlobalVariablesFlush();
   if(stopped==0 && pending==0) return true;
   Report(stopped==2 ? "Peak drawdown lock. Review required." : "Daily stop or liquidation pending.");
   // A delayed fill may arrive after a timed-out request appeared flat.
   if(NeedsExitCheck(stopped,pending!=0,PositionsTotal(),(double)now,retry) && CanSend())
   {
      if(!Store("retry",(double)(now+5))) return false;
      if(Flatten()) Store("pending",0);
      else
      {
         Store("pending",1);
         Print("Emergency close outstanding. Will retry.");
      }
      GlobalVariablesFlush();
   }
   return false;
}

int CurrencyNews(string currency,datetime now)
{
   MqlCalendarValue values[];
   int n=CalendarValueHistory(values,now-NewsWindowMinutes*60,now+NewsWindowMinutes*60+60,NULL,currency);
   if(n<0) return -1;
   for(int i=0;i<n;i++)
   {
      MqlCalendarEvent event;
      if(!CalendarEventById(values[i].event_id,event)) return -1;
      if(event.importance==CALENDAR_IMPORTANCE_HIGH) return 1;
   }
   return 0;
}

bool SessionAllows(datetime now)
{
   if(synthetic) return true;
   MqlDateTime t;
   TimeToStruct(now,t);
   if(t.day_of_week==0 || t.day_of_week==6 || t.hour<StartHour || t.hour>=EndHour) return false;
   if(tester) return true; // Calendar calls unavailable in the Strategy Tester.
   if(now>=newsExpires)
   {
      int first=(baseCcy=="XAU" || baseCcy=="XAG") ? 0 : CurrencyNews(baseCcy,now);
      int second=CurrencyNews(quoteCcy,now);
      newsBlocked=first!=0 || second!=0;
      newsExpires=now+60;
      if(newsBlocked) Report(first<0 || second<0 ? "Calendar unavailable. Entries paused." : "High-impact event window.");
   }
   return !newsBlocked;
}

bool FreshTick(string symbol,datetime now,MqlTick &q)
{
   return SymbolInfoTick(symbol,q) && q.ask>=q.bid && q.bid>0 && q.time>=now-30 && q.time<=now+5;
}

bool LossPause(datetime now)
{
   if(!HistorySelect(now-7200,now)) return true;
   int losses=0;
   for(int i=HistoryDealsTotal()-1;i>=0;i--)
   {
      ulong deal=HistoryDealGetTicket(i);
      if(deal==0) return true;
      if(!Managed((ulong)HistoryDealGetInteger(deal,DEAL_MAGIC)) ||
         HistoryDealGetInteger(deal,DEAL_ENTRY)!=DEAL_ENTRY_OUT) continue;
      double net=HistoryDealGetDouble(deal,DEAL_PROFIT)+HistoryDealGetDouble(deal,DEAL_SWAP)
                 +HistoryDealGetDouble(deal,DEAL_COMMISSION)+HistoryDealGetDouble(deal,DEAL_FEE);
      if(net>=0) break;
      if(now-HistoryDealGetInteger(deal,DEAL_TIME)<1800 || ++losses>=3) return true;
   }
   return false;
}

// Count remaining downside from current mark to each existing stop, including
// manual positions. Block overlapping USD bets, unprotected risk and pending orders.
bool Portfolio(datetime now,double &risk,int side,datetime bar,int &count,double &committed)
{
   risk=0;
   if(OrdersTotal()>0) return false;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      if(PositionGetTicket(i)==0) return false;
      string sym=PositionGetString(POSITION_SYMBOL);
      double sl=PositionGetDouble(POSITION_SL),lots=PositionGetDouble(POSITION_VOLUME);
      if(StrategyMode==11 || (StrategyMode>=5 && StringFind(sym,"Range Break ")==0))
      {
         // Only add on later signals for this EA and symbol. Never hedge or average down.
         if(sym!=_Symbol || (ulong)PositionGetInteger(POSITION_MAGIC)!=eaMagic ||
            sl<=0 || lots<=0 || (Ratio()>0 && PositionGetDouble(POSITION_TP)<=0) ||
            PositionGetInteger(POSITION_TIME)>=bar || ++count>=RangeSlots) return false;
         int dir=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY?1:-1;
         double open=PositionGetDouble(POSITION_PRICE_OPEN);
         MqlTick tick;
         if(dir!=side || !FreshTick(sym,now,tick)) return false;
         double mark=dir>0?tick.bid:tick.ask;
         if(dir*(mark-open)<0 || dir*(mark-sl)<=0) return false;
         double worst=sl-dir*MaxDeviationPoints*_Point,fromMark=0,fromOpen=0;
         ENUM_ORDER_TYPE kind=dir>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
         if(!OrderCalcProfit(kind,sym,lots,open,worst,fromOpen) ||
            !OrderCalcProfit(kind,sym,lots,mark,worst,fromMark) ||
            !MathIsValidNumber(fromOpen) || !MathIsValidNumber(fromMark)) return false;
         double cost=lots*fees+MathMax(0.0,-PositionGetDouble(POSITION_SWAP));
         committed+=MathMax(0.0,-fromOpen)+cost;
         risk+=MathMax(0.0,-fromMark)+cost;
         continue;
      }
      if(sym==_Symbol || sl<=0 || lots<=0) return false;
      if(!synthetic && (SymbolInfoString(sym,SYMBOL_CURRENCY_BASE)=="USD" ||
         SymbolInfoString(sym,SYMBOL_CURRENCY_PROFIT)=="USD") && StringFind(sym,"Boom ")!=0 &&
         StringFind(sym,"Crash ")!=0) return false;
      MqlTick q;
      if(!FreshTick(sym,now,q)) return false;
      bool buy=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY;
      double pnl=0,mark=buy ? q.bid : q.ask;
      double slip=MaxDeviationPoints*SymbolInfoDouble(sym,SYMBOL_POINT);
      if((buy ? mark<=sl : mark>=sl) ||
         !OrderCalcProfit(buy?ORDER_TYPE_BUY:ORDER_TYPE_SELL,sym,lots,mark,buy?sl-slip:sl+slip,pnl) ||
         !MathIsValidNumber(pnl) || pnl>=0) return false;
      risk+=-pnl+FeeRate(sym)*lots;
   }
   return true;
}

double PriceGrid(double price,bool up)
{
   double step=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   if(step<=0 || price<=0) return 0;
   return NormalizeDouble((up ? MathCeil(price/step) : MathFloor(price/step))*step,_Digits);
}

double MinDistance()
{
   return _Point*MathMax(SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL),
                         SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL))+
          SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
}

bool InitFrame(Frame &f,ENUM_TIMEFRAMES tf,ENUM_TIMEFRAMES higher)
{
   f.tf=tf;
   f.consumed=0;
   f.fast=iMA(_Symbol,tf,20,0,MODE_EMA,PRICE_CLOSE);
   f.slow=iMA(_Symbol,tf,50,0,MODE_EMA,PRICE_CLOSE);
   f.trend=iMA(_Symbol,higher,200,0,MODE_EMA,PRICE_CLOSE);
   f.rsi=iRSI(_Symbol,tf,14,PRICE_CLOSE);
   return f.fast!=INVALID_HANDLE && f.slow!=INVALID_HANDLE &&
          f.trend!=INVALID_HANDLE && f.rsi!=INVALID_HANDLE;
}

void ReleaseFrame(Frame &f)
{
   if(f.fast>0) IndicatorRelease(f.fast);
   if(f.slow>0) IndicatorRelease(f.slow);
   if(f.trend>0) IndicatorRelease(f.trend);
   if(f.rsi>0) IndicatorRelease(f.rsi);
}

bool ReadValue(int handle,int shift,double &v)
{
   double data[1];
   if(CopyBuffer(handle,0,shift,1,data)!=1 || data[0]==EMPTY_VALUE || !MathIsValidNumber(data[0])) return false;
   v=data[0];
   return true;
}

bool BarsReady(ENUM_TIMEFRAMES tf,MqlRates &bars[])
{
   ArraySetAsSeries(bars,true);
   if(CopyRates(_Symbol,tf,1,52,bars)!=52) return false;
   for(int i=0;i<52;i++)
      if(bars[i].low<=0 || bars[i].low>MathMin(bars[i].open,bars[i].close) ||
         bars[i].high<MathMax(bars[i].open,bars[i].close)) return false;
   return true;
}

bool ReadSetup(Frame &f,int &side,double &atr,int &which,double &lastClose)
{
#ifdef SPIKE_RESEARCH
   MqlRates one[],five[],hour[],day[];
   ArraySetAsSeries(one,true); ArraySetAsSeries(five,true);
   ArraySetAsSeries(hour,true); ArraySetAsSeries(day,true);
   datetime start=iTime(_Symbol,PERIOD_M1,0);
   datetime before=start-60;
   datetime m5=before-before%300-300;
   datetime h1=start-start%3600-3600;
   datetime d1=start-start%86400-86400;
   if(CopyRates(_Symbol,PERIOD_M1,1,200,one)!=200 ||
      CopyRates(_Symbol,PERIOD_M5,m5,12,five)!=12 ||
      CopyRates(_Symbol,PERIOD_H1,h1,40,hour)!=40 ||
      CopyRates(_Symbol,PERIOD_D1,d1,1,day)!=1 ||
      one[0].time!=before || one[199].time!=start-12000 ||
      five[0].time!=m5 || five[11].time!=m5-3300 ||
      hour[0].time!=h1 || hour[39].time!=h1-39*3600 || day[0].time!=d1) return false;
   atr=PriorATR(one);
   lastClose=one[0].close;
   which=SpikeDecision(one,five,hour,day,bias,SpikeVariant);
   SpikeMap(five,start,bias,atr,which);
   side=which>0?bias:0;
   regime=bias>0?"Boom M1":"Crash M1";
   decision=which==-1?"H1 trend":which==-2?"Daily direction":which==-3?"Large spike":
      which==-4?"Outside M5 zone":which==-5?"Waiting for TRIX turn":which==-6?"No impulse retest":
      which==-7?"No second swing":side>0?"Boom buy setup":"Crash sell setup";
   rangeStop=bias>0?one[0].low:one[0].high;
   for(int j=1;j<5;j++) rangeStop=bias>0?MathMin(rangeStop,one[j].low):MathMax(rangeStop,one[j].high);
   return atr>0;
#else
   MqlRates b[];
   ENUM_TIMEFRAMES higher=f.tf==PERIOD_H1 ? PERIOD_H4 : PERIOD_H1;
   double fast,slow,trend;
   if(!BarsReady(f.tf,b) || BarsCalculated(f.trend)<202 || BarsCalculated(f.slow)<52 ||
      !ReadValue(f.fast,1,fast) || !ReadValue(f.slow,1,slow) || !ReadValue(f.trend,1,trend)) return false;
   // Reject stale history, including cached series missing several months.
   datetime times[];
   if(CopyTime(_Symbol,higher,0,202,times)!=202) return false;
   int maxGap=synthetic ? 2*PeriodSeconds(higher) : 5*86400;
   for(int i=1;i<202;i++)
      if(times[i]<=times[i-1] || times[i]-times[i-1]>maxGap) return false;
   if(TimeCurrent()-times[201]>=PeriodSeconds(higher)) return false;
   for(int i=1;i<52;i++)
      if(b[i-1].time-b[i].time>maxGap) return false;
   double close=iClose(_Symbol,higher,1);
   if(close<=0 || trend<=0 || fast<=0 || slow<=0) return false;
   int direction=close>trend ? 1 : (close<trend ? -1 : 0);
   lastClose=b[0].close;
   atr=PriorATR(b);
   if(atr<=0 || !MathIsValidNumber(atr)) return false;
   int state=MarketState(b,atr);
   regime=(state==1?"Trend":state==2?"Range":state==3?"Mixed":"Unstable");
   regime+=direction>0?" / bullish":direction<0?" / bearish":" / neutral";
   if(shortIndex)
   {
      double ema;
      datetime stamps[];
      if(BarsCalculated(quarterHandle)<52 || !ReadValue(quarterHandle,1,ema) ||
         CopyTime(_Symbol,PERIOD_M15,0,52,stamps)!=52 ||
         TimeCurrent()<stamps[51] || TimeCurrent()-stamps[51]>=900) return false;
      for(int j=1;j<52;j++) if(stamps[j]-stamps[j-1]!=900) return false;
      for(int j=1;j<52;j++) if(b[j-1].time-b[j].time!=PeriodSeconds(f.tf)) return false;
      double last=iClose(_Symbol,PERIOD_M15,1);
      if(last<=0 || ema<=0) return false;
      int quarter=last>ema?1:last<ema?-1:0;
      which=FilterIndex(b,bias,IndexEntry(b,bias,direction,quarter,atr),atr,IndexRoute,IndexFilters);
      side=which>0 ? bias : 0;
      decision=which==-11?"Other entry type selected":which==-12?"Recent large spike":
         which==-13?"Exhaustion or long wick":which==-14?"Weak breakout":
         which==7?"Six-bar break":which==6?"Recovery":which==-10?"No recovery or break":
         which==-2?"M15 and H1 must agree with index direction":Reason(which);
      return true;
   }
#ifdef CLASSIC_RULES
   if(BOT==CROSSOVER)
   {
      double oldFast,oldSlow,rsi;
      if(!ReadValue(f.fast,2,oldFast) || !ReadValue(f.slow,2,oldSlow) || !ReadValue(f.rsi,1,rsi)) return false;
      which=CROSSOVER;
      side=0;
      if(direction>0 && oldFast<=oldSlow && fast>slow && rsi>=52 && rsi<=70) side=1;
      if(direction<0 && oldFast>=oldSlow && fast<slow && rsi>=30 && rsi<=48) side=-1;
   }
   else side=SelectSetup(b,BOT,direction,fast,slow,atr,which);
   if(bias!=0 && side!=bias) side=0;
   decision=side==0 ? "No aligned "+EnumToString(f.tf)+" pattern" : "Confirmed "+EnumToString(f.tf)+" setup";
#else
   if(StrategyMode>=5)
   {
      datetime current=iTime(_Symbol,f.tf,0);
      for(int j=0;j<52;j++)
         if(b[j].time!=current-(j+1)*PeriodSeconds(f.tf)) return false;
      which=StrategyMode==10?7:StrategyMode;
      side=which<=6?RangeSignal(b,atr,which):ExtraRange(b,atr,which);
      while(StrategyMode==10 && side==0 && which<9)
      {
         which++;
         side=ExtraRange(b,atr,which);
      }
      rangeStop=side>0?b[0].low-0.15*atr:b[0].high+0.15*atr;
      decision=EnumToString(f.tf)+" "+(side==0?"No qualifying signal":which==5?"Edge reversal":
         which==6?"Channel breakout":which==7?"Near-edge turn":which==8?"Trend continuation":"Breakout retest");
      return true;
   }
   if(StrategyMode==4)
      which=bias!=0 && bias!=direction ? -2 : SmallMove(b,direction,fast,slow,atr);
   else which=Candidate(b,bias,direction,fast,slow,atr,StrategyMode);
   decision=Reason(which);
   side=which>0 ? direction : 0;
#endif
   return true;
#endif
}

void Manage(datetime now)
{
   MqlTick q;
   if(!FreshTick(_Symbol,now,q)) return;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0 || PositionGetString(POSITION_SYMBOL)!=_Symbol ||
         (ulong)PositionGetInteger(POSITION_MAGIC)!=eaMagic) continue;
      double open=PositionGetDouble(POSITION_PRICE_OPEN),sl=PositionGetDouble(POSITION_SL);
      double tp=PositionGetDouble(POSITION_TP);
      int side=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY ? 1 : -1;
      if(sl<=0)
      {
         Report("Stop missing. Closing position.");
         Accepted(broker.PositionClose(ticket),"Close unprotected position");
         continue;
      }
#ifdef SPIKE_RESEARCH
      if(now-PositionGetInteger(POSITION_TIME)>=1800)
         Accepted(broker.PositionClose(ticket),"Spike time exit");
      continue;
#endif
      if(tp<=0 || (tp-open)*side<=0) continue;
      double mark=side>0 ? q.bid : q.ask;
      double gain=0;
      if(mark==open || !OrderCalcProfit(side>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,
         _Symbol,PositionGetDouble(POSITION_VOLUME),open,mark,gain) || gain<(shortIndex?1.0:1.5)) continue;
      double scale=gain/MathAbs(mark-open);
      double next=PriceGrid(shortIndex?IndexStop(side,open,mark,sl,scale):DollarStop(side,open,mark,sl,scale),side<0);
      double guard=StrategyMode>=5?RangeClearance(MinDistance(),q.ask-q.bid,MaxDeviationPoints*_Point):MinDistance();
      if(side*(tp-mark)<guard) continue;
      if(next<=0 || side*(next-sl)<0.5*SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE) ||
         side*(mark-next)<guard) continue;
      if(!Accepted(broker.PositionModify(ticket,next,tp),"Trailing stop") ||
         !PositionSelectByTicket(ticket) || MathAbs(PositionGetDouble(POSITION_SL)-next)>0.5*_Point)
         Report("Stop update unconfirmed. Rechecking.");
   }
}

void Enter(Frame &f,datetime bar,int side,double atr,double lastClose,int which)
{
   datetime now=TimeCurrent();
#ifdef SPIKE_RESEARCH
   if(now-bar>15) { Report("Signal more than 15 seconds old"); return; }
#endif
   double existing=0,committed=0;
   int count=0;
   if(!Portfolio(now,existing,side,bar,count,committed))
   { Report(MultiRange()?"Check slots, direction, open losses or pending orders":"Exposure, pending order or missing stop. Skipped."); return; }
   if(LossPause(now)) { Report("Loss cooldown."); return; }
   MqlTick q;
   if(!FreshTick(_Symbol,now,q) || iTime(_Symbol,f.tf,0)!=bar || now-bar>60) { Report("Stale quote or entry window expired"); return; }
   double spread=q.ask-q.bid;
   if(spread>atr*(StrategyMode==11?1.0:shortIndex?0.25:0.12) || (ExtraSpreadPointsCap>0 && spread>ExtraSpreadPointsCap*_Point) ||
      MathAbs(q.bid-lastClose)>atr*0.4)
   { Report("Wide spread or opening gap. Skipped."); return; }
   double equity=AccountInfoDouble(ACCOUNT_EQUITY);
   if(!ObserveOnly() && !UpdateSafety(now,equity)) return;
   if(ObserveOnly()) { equityAtOpen=equity; peakEquity=equity; }
#ifdef SPIKE_RESEARCH
   double allowed=SpikeRoom(RiskChoice,SpikeCash(RiskChoice,CustomDollars),RangeSlots,committed,existing,equity,peakEquity,equityAtOpen,SpikeDay());
#else
   double allowed=RemainingBudget(equity,equityAtOpen,peakEquity,existing,RiskPerTradePct);
   if(StrategyMode>=5) allowed=RangeBudget(allowed,committed,count,RangeSlots);
#endif
   if(allowed<=0) { Report("No remaining risk budget."); return; }
   double entry=side>0 ? q.ask : q.bid;
#ifdef SPIKE_RESEARCH
   double pad=RangeClearance(MinDistance(),spread,MaxDeviationPoints*_Point)+_Point;
   rangeStop=side>0?MathMin(rangeStop-_Point,q.bid-pad):MathMax(rangeStop+spread+_Point,q.ask+pad);
#endif
   double stop=PriceGrid(StrategyMode>=5?rangeStop:entry-side*2*atr,side<0);
   double target=PriceGrid(entry+side*2*MathAbs(entry-stop),side>0);
   double mark=side>0 ? q.bid : q.ask;
   double clearance=StrategyMode>=5?RangeClearance(MinDistance(),spread,MaxDeviationPoints*_Point):MinDistance();
   if(StrategyMode>=5 && side*(mark-stop)<clearance)
   { Report("Stop inside broker safety buffer. Skipped."); return; }
   if(stop<=0 || target<=0 || side*(mark-stop)<MinDistance() ||
      side*(target-mark)<MinDistance()) { Report("Invalid stop distance."); return; }
   double slip=MaxDeviationPoints*_Point,pnl=0;
   ENUM_ORDER_TYPE type=side>0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(!OrderCalcProfit(type,_Symbol,1.0,entry+side*slip,stop-side*slip,pnl) ||
      !MathIsValidNumber(pnl) || pnl>=0) { Report("Cannot estimate risk."); return; }
   double lots=NormalizeDouble(RoundLots(allowed,-pnl+fees,
      SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX),
      SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP)),8);
#ifdef SPIKE_RESEARCH
   lots=NormalizeDouble(SpikeSize(RiskChoice,FixedLots,allowed,-pnl+fees,
      SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX),
      SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP)),8);
   if(RiskChoice==LOT_D && lots<=0) { Report("Fixed size unavailable or exceeds remaining risk"); return; }
#endif
   if(lots<=0)
   {
      double minimumRisk=(-pnl+fees)*SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
      Report(StringFormat("Minimum size risks $%.2f vs $%.2f allowed",minimumRisk,allowed));
      return;
   }
   double margin=0;
   if(lots<=0 || (-pnl+fees)*lots>allowed ||
      !OrderCalcMargin(type,_Symbol,lots,entry,margin) || margin<=0 ||
      margin>AccountInfoDouble(ACCOUNT_MARGIN_FREE)*0.20)
   { Report("Size below minimum or margin check failed."); return; }
   double expected=0;
   if(!OrderCalcProfit(type,_Symbol,lots,entry,target,expected) || expected<=0)
   { Report("Cannot price USD target"); return; }
   double goal=shortIndex?IndexTargetUSD:5.0;
   if(StrategyMode>=5)
   {
      double slipCost=2*slip*expected/MathAbs(target-entry)/lots;
      goal=lots*(Ratio()*(-pnl+fees)+fees+slipCost);
   }
   target=PriceGrid(entry+(target-entry)*goal/expected,side>0);
   if(Ratio()==0) target=0;
   if(StrategyMode>=5 && Ratio()>0 && (!OrderCalcProfit(type,_Symbol,lots,entry+side*slip,target-side*slip,expected) ||
      !MathIsValidNumber(expected) || expected-fees*lots+0.000001<Ratio()*(-pnl+fees)*lots))
   { Report("Cannot verify profit target"); return; }
   if(Ratio()>0 && (target<=0 || side*(target-mark)<MinDistance()))
   { Report("Target below minimum distance"); return; }
   string label=StringFormat("EA%d %s rule%d",BOT,EnumToString(f.tf),which);
   string message=StringFormat("%s %s %s %.8f lots SL %.*f TP %.*f, budget %.2f",
      _Symbol,label,side>0?"BUY":"SELL",lots,_Digits,stop,_Digits,target,allowed);
   if(ObserveOnly()) { rejects--; Report("Signal only "+message); return; }
   if(!CanSend() || !broker.SetTypeFillingBySymbol(_Symbol) || (!MultiRange() && PositionSelect(_Symbol))) { Report("Permissions, execution policy or open position"); return; }

   if(StrategyMode>=5)
   {
      MqlTradeRequest req={};
      MqlTradeCheckResult check={};
      req.action=TRADE_ACTION_DEAL; req.magic=eaMagic; req.symbol=_Symbol;
      req.price=entry; req.sl=stop; req.tp=target; req.volume=lots; req.type=type;
      req.deviation=MaxDeviationPoints; req.comment=label;
      req.type_filling=(SymbolInfoInteger(_Symbol,SYMBOL_FILLING_MODE)&SYMBOL_FILLING_FOK)!=0?
         ORDER_FILLING_FOK:ORDER_FILLING_IOC;
      if(!OrderCheck(req,check) || (check.retcode!=0 && check.retcode!=TRADE_RETCODE_DONE))
      { Report(StringFormat("Preflight rejected %u %s",check.retcode,check.comment)); return; }
      MqlTick latest;
      if(!FreshTick(_Symbol,TimeCurrent(),latest) || latest.ask!=q.ask || latest.bid!=q.bid ||
         (Ratio()>0 && side*(target-mark)<clearance) || TimeCurrent()-bar>60)
      { Report("Price or stop constraints changed. Skipped."); return; }
   }
   // Consume before send. Never blindly resubmit an ambiguous transaction.
   string key="b"+IntegerToString((long)eaMagic)+"."+IntegerToString((int)f.tf)+"."+_Symbol;
   if(StrategyMode>=5) key=(StrategyMode==11?"sp.":"rb.")+_Symbol;
   if(GlobalVariableCheck(scope+key) && GlobalVariableGet(scope+key)>=bar) { Report("Duplicate entry blocked"); return; }
   if(!Store(key,(double)bar)) return;
   GlobalVariablesFlush();
   bool sent=broker.PositionOpen(_Symbol,type,lots,entry,stop,target,label);
   bool ok=Accepted(sent,"Entry");
   if(broker.ResultRetcode()==TRADE_RETCODE_INVALID_STOPS)
   { Report("Broker rejected stops 10016. No retry. "+message); return; }
   if(!ok || broker.ResultDeal()==0 || broker.ResultOrder()==0 ||
      !PositionSelectByTicket(broker.ResultOrder()) || PositionGetString(POSITION_SYMBOL)!=_Symbol ||
      (ulong)PositionGetInteger(POSITION_MAGIC)!=eaMagic ||
      PositionGetDouble(POSITION_SL)<=0 || (target>0 && PositionGetDouble(POSITION_TP)<=0))
   {
      Report("Entry unconfirmed. Check journal. "+message);
      uint rc=broker.ResultRetcode();
      if(ok || rc==TRADE_RETCODE_DONE_PARTIAL || rc==TRADE_RETCODE_PLACED ||
         rc==TRADE_RETCODE_TIMEOUT || rc==TRADE_RETCODE_CONNECTION)
         SetEmergency(1);
      return;
   }
   double actual=PositionGetDouble(POSITION_VOLUME);
#ifdef SPIKE_RESEARCH
   SpikeFill(broker.ResultDeal(),side,(datetime)PositionGetInteger(POSITION_TIME),PositionGetDouble(POSITION_PRICE_OPEN));
#endif
   if(!OrderCalcProfit(type,_Symbol,actual,PositionGetDouble(POSITION_PRICE_OPEN),
      PositionGetDouble(POSITION_SL)-side*slip,pnl) || !MathIsValidNumber(pnl) ||
      pnl>=0 || -pnl+actual*fees>allowed+0.001)
   {
      Report("Fill outside budget. Emergency stop.");
      SetEmergency(1);
      Flatten();
      return;
   }
   rejects--; Report("Filled "+message);
}

void Evaluate(Frame &f,datetime now)
{
   datetime bar=iTime(_Symbol,f.tf,0);
   if(bar<=0 || bar==f.consumed || now<bar || now-bar>60) return;
   int side=0,which=0;
   double atr=0,close=0;
   if(!ReadSetup(f,side,atr,which,close)) { Report("Waiting for closed candles."); return; }
   f.consumed=bar;
   checkedAt=bar;
   int today=(int)(bar/86400);
   if(today!=rejectDay) { rejects=0; rejectDay=today; }
   rejects++;
   sampled=false;
   fees=FeeRate(_Symbol);
   if(StrategyMode>=5 && fees<CostReservePerLot) { fees=CostReservePerLot; sampled=false; }
   MqlTick quote;
   fit="No current quote";
   if(FreshTick(_Symbol,now,quote))
   {
      int sign=bias!=0 ? bias : side!=0 ? side : 1;
      double price=sign>0 ? quote.ask : quote.bid;
      double sl=PriceGrid(StrategyMode>=5 && side!=0?rangeStop:price-sign*2*atr,sign<0);
      double vol=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),loss=0;
      double slip=MaxDeviationPoints*_Point;
      if(OrderCalcProfit(sign>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,_Symbol,vol,price+sign*slip,sl-sign*slip,loss))
         fit=StringFormat("Minimum %.2f lots risks $%.2f | %s | fee/lot $%.2f %s",
            vol,-loss+fees*vol,StrategyMode==11?"Check risk plan":-loss+fees*vol>2?"Over cap":"Check filters",fees,sampled?"observed":"reserve");
   }
   if(side==0) { Report(decision); Print("Bar ",TimeToString(bar)," ",regime," : ",decision); return; }
   if(!SessionAllows(now))
   {
      MqlDateTime clock;
      TimeToStruct(now,clock);
      Report(clock.day_of_week==0 || clock.day_of_week==6 || clock.hour<StartHour || clock.hour>=EndHour ? "Outside trading session" : "News blackout or calendar unavailable");
      return;
   }
   AccountLock lock;
   if(!lock.Acquire()) { Report("Account busy. Signal skipped."); return; }
   Enter(f,bar,side,atr,close,which);
}

bool InstrumentAllowed()
{
#ifdef SPIKE_RESEARCH
   synthetic=true;
   bias=_Symbol=="Boom 500 Index"?1:-1;
   return (_Symbol=="Boom 500 Index" || _Symbol=="Crash 500 Index" || _Symbol=="Crash 100 Index") &&
      SpikeVariant>=1 && SpikeVariant<=3 && CostReservePerLot>=1.0;
#endif
   if(StrategyMode>=5)
   {
      synthetic=(_Symbol=="Range Break 100 Index" || _Symbol=="Range Break 200 Index");
      return synthetic && SignalTimeframe==PERIOD_M15;
   }
   const string fx="|EURUSD|GBPUSD|USDJPY|XAUUSD|XAGUSD|AUDUSD|USDCAD|";
   baseCcy=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_BASE);
   quoteCcy=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_PROFIT);
   if(StringFind(fx,"|"+_Symbol+"|")>=0 && baseCcy+quoteCcy==_Symbol) return true;
   if((_Symbol=="EURUSDmicro" || _Symbol=="XAUUSDmicro") && baseCcy+quoteCcy+"micro"==_Symbol) return true;
   
#ifdef CLASSIC_RULES
   if(BOT!=STRUCTURE) return false;
#endif
   const string indices="|Boom 300 Index|Boom 500 Index|Boom 1000 Index|Crash 300 Index|Crash 500 Index|Crash 1000 Index|";
   if(StringFind(indices,"|"+_Symbol+"|")<0) return false;
   synthetic=true;
   bias=StringFind(_Symbol,"Boom ")==0 ? 1 : -1;
   return true;
}

int OnInit()
{
   tester=(bool)MQLInfoInteger(MQL_TESTER);
   account=AccountInfoInteger(ACCOUNT_LOGIN);
   server=AccountInfoString(ACCOUNT_SERVER);
   if(!SameAccount() || (!tester && (account<=0 || server=="")) || AccountInfoString(ACCOUNT_CURRENCY)!="USD" ||
      AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
   { Print("Requires a USD hedging account. Demo protection or account check failed."); return INIT_FAILED; }
#ifdef SPIKE_RESEARCH
   if((RiskChoice==PERSONAL && CustomDollars<=0) || (RiskChoice==LOT_D && FixedLots<=0) ||
      SpikeDay()<0 || Ratio()<0) return INIT_PARAMETERS_INCORRECT;
   if(RiskChoice==LOT_D && SpikeSize(4,FixedLots,1e10,1,SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),
      SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX),SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP))==0)
   { Print("Choose a valid fixed lot size. Minimum is ",SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN)); return INIT_PARAMETERS_INCORRECT; }
#endif
   if(!InstrumentAllowed()) { Print("Unsupported instrument ",_Symbol); return INIT_FAILED; }
   shortIndex=StrategyMode!=11 && (SignalTimeframe==PERIOD_M1 || SignalTimeframe==PERIOD_M5);
   if(shortIndex)
   {
      if((_Symbol!="Boom 500 Index" && _Symbol!="Crash 500 Index") || !synthetic ||
         (IndexRoute!=0 && IndexRoute!=6 && IndexRoute!=7) || StrategyMode!=0 || IndexTargetUSD<3 || IndexTargetUSD>6) return INIT_PARAMETERS_INCORRECT;
      quarterHandle=iMA(_Symbol,PERIOD_M15,50,0,MODE_EMA,PRICE_CLOSE);
      if(quarterHandle==INVALID_HANDLE) return INIT_FAILED;
   }
#ifndef SPIKE_RESEARCH
   if(StrategyMode==11) return INIT_PARAMETERS_INCORRECT;
#endif
   if(RangeSlots<1 || RangeSlots>3 || StrategyMode<0 || StrategyMode>11 || RiskPerTradePct<=0 || RiskPerTradePct>0.10 || CostReservePerLot<0 ||
      MaxDeviationPoints<0 || MaxDeviationPoints>100 || ExtraSpreadPointsCap<0 ||
      StartHour<0 || EndHour>24 || EndHour<=StartHour || NewsWindowMinutes<1 ||
      NewsWindowMinutes>240 || (StrategyMode!=11 && !shortIndex && SignalTimeframe!=PERIOD_M15 && SignalTimeframe!=PERIOD_H1))
      return INIT_PARAMETERS_INCORRECT;
   uint hash=0;
   for(int i=0;i<StringLen(server);i++) hash=hash*31+StringGetCharacter(server,i);
   scope="T4."+IntegerToString(account)+"."+IntegerToString(hash)+".";
#ifdef CLASSIC_RULES
   eaMagic=26122040+BOT;
#else
   eaMagic=StrategyMode==11?26122911:26121904;
#endif
#ifdef SPIKE_RESEARCH
   scope="SP4."+IntegerToString(account)+"."+IntegerToString(hash)+".";
#endif
   broker.SetExpertMagicNumber(eaMagic);
   broker.SetDeviationInPoints(MaxDeviationPoints);
   broker.SetAsyncMode(false);
   ENUM_TIMEFRAMES tf=BOT==PULLBACK ? PERIOD_H1 : BOT==CROSSOVER ? PERIOD_M15 : SignalTimeframe;
   if(!InitFrame(mainFrame,tf,tf==PERIOD_H1 ? PERIOD_H4 : PERIOD_H1)) return INIT_FAILED;
   if(DualRange() && !InitFrame(secondFrame,PERIOD_M5,PERIOD_H1)) return INIT_FAILED;
   if(BOT==CROSSOVER && !InitFrame(secondFrame,PERIOD_H1,PERIOD_H4)) return INIT_FAILED;
   if((!tester || MQLInfoInteger(MQL_VISUAL_MODE)) && !EventSetTimer(2)) return INIT_FAILED;
   if(tester && !synthetic) Print("Tester has no calendar. News filter bypassed.");
   if(StrategyMode>=5 && StrategyMode!=11) Print("Range slots ",RangeSlots," shared USD 2, guarded stops");
   Print(StrategyMode==11?"Spike demo ready ":DualRange()?"Ready 3R M15+M5 ":StrategyMode>=5?"Ready 3R ":"Ready ",_Symbol," ID ",eaMagic," risk state ",scope," signals only ",ObserveOnly());
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
#ifdef SPIKE_RESEARCH
   if(MapVisible()) ObjectsDeleteAll(0,"V4.SpikeMap.");
#endif
   EventKillTimer();
   if(quarterHandle!=INVALID_HANDLE) IndicatorRelease(quarterHandle);
   ReleaseFrame(mainFrame);
   if(BOT==CROSSOVER || DualRange()) ReleaseFrame(secondFrame);
   Comment("");
}

bool Monitor(datetime now)
{
   if(!SameAccount() || now<=0 || (!tester && !TerminalInfoInteger(TERMINAL_CONNECTED))) return false;
   if(ObserveOnly()) return true;
   AccountLock lock;
   if(!lock.Acquire()) { Report("Account busy - retrying"); return false; }
   if(!UpdateSafety(now,AccountInfoDouble(ACCOUNT_EQUITY))) return false;
   if(!CanSend()) { Report("Trading permission unavailable."); return false; }
   if(PositionsTotal()>0 && now>=nextCheck)
   {
      nextCheck=now+2;
      Manage(now);
   }
   return true;
}

void OnTimer()
{
   if(!tester) Monitor(TimeCurrent());
   string slots="";
   string limits="   Daily stop $10   Peak stop 5%";
#ifdef SPIKE_RESEARCH
   slots=StringFormat("   %s | max %d open | 30 min exit",EnumToString(RiskChoice),RangeSlots);
   limits="  Daily stop "+(SpikeDay()==0?"off":"$"+DoubleToString(SpikeDay(),2))+
      "  Target "+(Ratio()==0?"off":DoubleToString(Ratio(),2)+"R")+"  Peak stop 5%";
#else
   if(StrategyMode>=5)
   {
      int used=0;
      for(int i=PositionsTotal()-1;i>=0;i--)
         if(PositionGetTicket(i)!=0 && StringFind(PositionGetString(POSITION_SYMBOL),"Range Break ")==0) used++;
      slots=StringFormat("   Positions %d/%d | $2 shared",used,RangeSlots);
   }
#endif
   Comment("V4  |  ",_Symbol,"  ",DualRange()?"M15 + M5":BOT==CROSSOVER?"M15 + H1":EnumToString(mainFrame.tf),"  |  ",tester?"TEST":ObserveOnly()?"WATCH ONLY":"DEMO",
      "\nMarket   ",regime,"    Checked   ",TimeToString(checkedAt),
      "\nSetup   ",decision,"    Mode ",StrategyMode,
#ifdef SPIKE_RESEARCH
      spikeMapText,
#endif
      "\nStatus   ",TerminalInfoInteger(TERMINAL_CONNECTED)?panelMessage:"Disconnected",
      "\nEquity $",DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY),2),
      StrategyMode>=5?slots:"    Risk up to $2",limits,
      "\nDay equity change   ",ObserveOnly()?"Watch only":DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY)-equityAtOpen,2),
      "    Daily goal $10 (no cap)","\n",Ledger(),"\n",fit);
}

void OnTick()
{
   datetime now=TimeCurrent();
   if(!Monitor(now)) return;
   if(!MultiRange() && PositionSelect(_Symbol)) { if(StringFind(panelMessage,"unconfirmed")<0) Report("Position open - new entries blocked"); return; }
   Evaluate(mainFrame,now);
   if((BOT==CROSSOVER || DualRange()) && (MultiRange() || !PositionSelect(_Symbol)) && stopped==0) Evaluate(secondFrame,now);
}
