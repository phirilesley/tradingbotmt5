// Pure decision functions shared by MT5 and the offline regression tests.
// Index 0 is always the most recently CLOSED signal candle. Require 52 bars.
#ifdef __MQL5__
#define BAR_SET const MqlRates &b[]
#else
#define BAR_SET const MqlRates *b
#endif

#define STRUCTURE 1
#define PULLBACK 2
#define REGIME 3
#define CROSSOVER 4
#define RETEST 5
#define RANGE_TURN 6

double RemainingBudget(double equity, double dayStart, double peak,
                       double openRisk, double riskPct)
{
   if(equity<=0 || dayStart<=0 || peak<=0 || openRisk<0 || riskPct<=0) return 0;
   double room = MathMin(equity-MathMax(dayStart-10,dayStart*0.99), equity-peak*0.95);
   double portfolio = MathMin(room,MathMin(10,equity*0.003))-openRisk;
   return MathMax(0.0,MathMin(2,MathMin(equity*riskPct/100.0,portfolio)));
}

int HaltLevel(double equity, double start, double peak, int previous, bool newDay)
{
   if(previous==2 || equity<=peak*0.95) return 2;
   if((!newDay && previous==1) || equity<=MathMax(start-10,start*0.99)) return 1;
   return 0;
}

bool NeedsExitCheck(int halt,bool pending,int positions,double now,double retryAt)
{
   return now>=retryAt && (pending || (halt>0 && positions>0));
}

bool ExitVerified(bool requestOK,bool serverDone,bool stillOpen)
{
   return requestOK && serverDone && !stillOpen;
}

double RoundLots(double budget,double lossPerLot,double minimum,double maximum,double step)
{
   if(budget<=0 || lossPerLot<=0 || minimum<=0 || maximum<minimum || step<=0) return 0;
   double lots=MathFloor(MathMin(maximum,budget/lossPerLot)/step)*step;
   return lots>=minimum && lots*lossPerLot<=budget ? lots : 0;
}

double ImprovedStop(int side,double entry,double current,double oldStop,
                    double initialRisk,double atr)
{
   if(initialRisk<=0 || atr<=0 || oldStop<=0 || (current-entry)*side<initialRisk) return oldStop;
   double trail=current-side*2.0*atr;
   return side>0 ? MathMax(oldStop,MathMax(entry,trail)) : MathMin(oldStop,MathMin(entry,trail));
}

bool NearLevel(int side,double price,double level,double atr)
{
   double distance=side*(price-level);
   return distance>=0 && distance<=0.45*atr;
}

double PriorATR(BAR_SET)
{
   double total=0;
   for(int i=1;i<=14;i++)
      total+=MathMax(b[i].high,b[i+1].close)-MathMin(b[i].low,b[i+1].close);
   return total/14.0;
}

// Return a direction only on a new neckline break. Both pivots need
// three closed bars on either side before the signal candle.
bool NecklineBreak(BAR_SET, int side,double atr)
{
   int first=-1,second=-1;
   for(int i=4;i<=42;i++)
   {
      bool pivot=true;
      for(int j=i-3;j<=i+3;j++)
      {
         if(j==i) continue;
         if(side>0 ? b[j].low<=b[i].low : b[j].high>=b[i].high) { pivot=false; break; }
      }
      if(!pivot) continue;
      if(first<0) { first=i; if(first>12) return false; }
      else if(i-first>=5) { second=i; break; }
   }
   if(second<0) return false;
   double a=side>0 ? b[first].low : b[first].high;
   double z=side>0 ? b[second].low : b[second].high;
   if(MathAbs(a-z)>0.45*atr) return false;
   double neck=a;
   for(int i=first+1;i<second;i++)
      neck=side>0 ? MathMax(neck,b[i].high) : MathMin(neck,b[i].low);
   if(side*(neck-a)<atr || side*(neck-z)<atr || side*(b[0].close-neck)<=0) return false;
   for(int i=1;i<first;i++)
      if(side*(b[i].close-neck)>0 || (side>0 ? b[i].low<a : b[i].high>a)) return false;
   return true;
}

bool ConfirmedCandle(BAR_SET,int side,double atr)
{
   double body=side*(b[0].close-b[0].open);
   double size=b[0].high-b[0].low;
   double wick=side>0 ? b[0].open-b[0].low : b[0].high-b[0].open;
   double endGap=side>0 ? b[0].high-b[0].close : b[0].close-b[0].low;
   return body>0 && size>=atr && endGap<=0.30*size &&
          (wick>=1.5*body || (size>=1.8*atr && body>=size*0.55));
}

int SpikeSetup(BAR_SET,int side,double atr)
{
   if(side==0 || !ConfirmedCandle(b,side,atr)) return 0;
   int lo=1,hi=1;
   for(int i=2;i<=50;i++)
   {
      if(b[i].low<b[lo].low) lo=i;
      if(b[i].high>b[hi].high) hi=i;
   }
   double bottom=b[lo].low,top=b[hi].high;
   double price=b[0].close;
   if((side>0 && price<bottom) || (side<0 && price>top) || top<=bottom) return 0;
   bool nearLevel=NearLevel(side,price,side>0 ? bottom : top,atr);
   double retrace=(side>0 ? top-price : price-bottom)/(top-bottom);
   bool zone=(side>0 ? lo>hi : hi>lo) && retrace>=0.618 && retrace<=0.786;
   return (nearLevel || zone || NecklineBreak(b,side,atr)) ? side : 0;
}

int TrendPullback(BAR_SET,int side,double fast,double slow,double atr)
{
   if(side==0 || side*(fast-slow)<=0 || (b[0].close-b[0].open)*side<=0) return 0;
   double edge=side>0 ? b[1].low : b[1].high;
   double trigger=side>0 ? b[1].high : b[1].low;
   if(side*(edge-fast)>0.15*atr || side*(edge-slow)<-0.25*atr) return 0;
   if(side*(b[0].close-trigger)<=0 || side*(b[0].close-fast)<=0 ||
      side*(b[0].close-fast)>1.5*atr) return 0;
   return side;
}

// A breakout must have closed beyond the earlier channel on the previous
// bar. The current closed bar must test that boundary and hold.
int SelectSetup(BAR_SET,int bot,int side,double fast,double slow,double atr,int &which)
{
   which=bot;
   if(atr<=0 || b[0].high-b[0].low>3*atr || MathAbs(b[0].open-b[1].close)>atr) return 0;
   if(bot==STRUCTURE) return SpikeSetup(b,side,atr);
   if(bot==PULLBACK) return TrendPullback(b,side,fast,slow,atr);
   if(bot!=REGIME) return 0;
   double low=b[2].low,high=b[2].high,path=0;
   for(int i=2;i<=21;i++)
   {
      low=MathMin(low,b[i].low);
      high=MathMax(high,b[i].high);
      path+=MathAbs(b[i-1].close-b[i].close);
   }
   if(path<=0 || high-low<2*atr) return 0;
   double efficiency=MathAbs(b[1].close-b[21].close)/path;
   if(b[1].close>high || b[1].close<low)
   {
      which=RETEST;
      if(side==1 && b[1].close>high+0.1*atr && b[0].low<=high+0.2*atr &&
         b[0].low>=high-0.4*atr && b[0].close>high && b[0].close>b[0].open) return 1;
      if(side==-1 && b[1].close<low-0.1*atr && b[0].high>=low-0.2*atr &&
         b[0].high<=low+0.4*atr && b[0].close<low && b[0].close<b[0].open) return -1;
      return 0;
   }
   if(efficiency>=0.30)
   {
      which=PULLBACK;
      return TrendPullback(b,side,fast,slow,atr);
   }
   if(efficiency<=0.18 && MathAbs(fast-slow)<0.75*atr)
   {
      which=RANGE_TURN;
      if(b[0].low<low && NearLevel(1,b[0].close,low,atr) && b[0].close>b[0].open) return 1;
      if(b[0].high>high && NearLevel(-1,b[0].close,high,atr) && b[0].close<b[0].open) return -1;
   }
   return 0;
}

// 0 automatic, 1 original setup, 2 trend continuation, 3 range reversal
int MarketState(BAR_SET,double atr)
{
   if(atr<=0 || b[0].high-b[0].low>3*atr || MathAbs(b[0].open-b[1].close)>atr) return 0;
   double path=0;
   for(int i=1;i<=20;i++) path+=MathAbs(b[i].close-b[i+1].close);
   if(path<=0) return 0;
   double ratio=MathAbs(b[1].close-b[21].close)/path;
   return ratio>=0.30 ? 1 : (ratio<=0.18 ? 2 : 3);
}

// Positive code for a rule, negative for the failed check.
int Candidate(BAR_SET,int directionLimit,int trend,double fast,double slow,double atr,int mode)
{
   int state=MarketState(b,atr);
   if(state==0) return -1;
   if(trend==0 || (directionLimit!=0 && directionLimit!=trend)) return -2;
   int selected=0;
   if(mode<=1)
   {
      int original=SelectSetup(b,directionLimit==0?REGIME:STRUCTURE,trend,fast,slow,atr,selected);
      if(original==trend) return 1;
      if(mode==1) return -3;
   }
   if(state==3 || (mode==2 && state!=1) || (mode==3 && state!=2)) return -4;
   double low=b[1].low,high=b[1].high;
   for(int i=2;i<=12;i++)
   {
      low=MathMin(low,b[i].low);
      high=MathMax(high,b[i].high);
   }
   double body=trend*(b[0].close-b[0].open);
   if(body<0.25*atr) return -5;
   if(state==1)
   {
      if(trend*(fast-slow)<=0) return -6;
      // Boom buys a break above the drift channel. Crash sells below it.
      double edge=trend>0 ? high : low;
      double move=trend*(b[0].close-edge);
      if(move<=0 || move>0.6*atr) return -7;
      return 2;
   }
   // Buy a failed low on Boom, sell a failed high on Crash.
   if(trend>0 && b[0].low<low && b[0].close>low && b[0].close<fast) return 3;
   if(trend<0 && b[0].high>high && b[0].close<high && b[0].close>fast) return 3;
   return -8;
}


// USD per unit of price movement for the entire position.
double DollarStop(int side,double entry,double mark,double previous,double scale)
{
   if(scale<=0) return previous;
   double gain=side*(mark-entry)*scale;
   if(gain<1.5) return previous;
   double protect=gain>=2.5 ? gain-1.25 : 0;
   double proposed=entry+side*protect/scale;
   return side>0 ? MathMax(previous,proposed) : MathMin(previous,proposed);
}

// Only the optional adaptive mode uses these smaller moves.
int SmallMove(BAR_SET,int trend,double fast,double slow,double atr)
{
   int state=MarketState(b,atr);
   if(!state || trend==0 || trend*(b[0].close-b[0].open)<0.2*atr) return -5;
   double edge=trend>0 ? b[0].low : b[0].high;
   double recovery=trend*(b[0].close-fast);
   if(state==1 && trend*(fast-slow)>0 && trend*(edge-fast)<=0 &&
      trend*(edge-fast)>=-0.5*atr && recovery>0 && recovery<=0.6*atr) return 4;
   double prior=trend>0 ? b[1].low : b[1].high;
   for(int i=2;i<=5;i++) prior=trend>0 ? MathMin(prior,b[i].low) : MathMax(prior,b[i].high);
   if(state==2 && trend*(edge-prior)<0 && trend*(b[0].close-prior)>0 && recovery<0) return 5;
   return -9;
}

int IndexEntry(BAR_SET,int side,int hourly,int quarter,double atr)
{
   if(side==0 || side!=hourly || side!=quarter) return -2;
   if(atr<=0 || b[0].high-b[0].low>3*atr || MathAbs(b[0].open-b[1].close)>atr) return -1;
   if(side*(b[0].close-b[0].open)<0.25*atr) return -5;
   double edge=side>0 ? b[1].high : b[1].low;
   for(int i=2;i<=6;i++)
      edge=side>0 ? MathMax(edge,b[i].high) : MathMin(edge,b[i].low);
   double advance=side*(b[0].close-edge);
   if(advance>0 && advance<=0.75*atr) return 7;
   if(side*(b[1].close-b[1].open)<0 && side*(b[0].close-b[1].open)>0 &&
      side*(b[0].close-b[2].close)>0) return 6;
   return -10;
}

double IndexStop(int side,double entry,double mark,double previous,double scale)
{
   double gross=(mark-entry)*side*scale;
   if(scale<=0 || gross<1) return previous;
   double next=entry+side*(gross>=1.5 ? gross-1 : 0)/scale;
   return side>0 ? MathMax(next,previous) : MathMin(next,previous);
}

// Closed bars only. Compare spikes with an older range, excluding the spike window.
int FilterIndex(BAR_SET,int side,int setup,double atr,int route,bool filters)
{
   if(setup<=0) return setup;
   if(route!=0 && setup!=route) return -11;
   if(!filters) return setup;
   double normal=0;
   for(int i=3;i<=16;i++)
      normal+=MathMax(b[i].high,b[i+1].close)-MathMin(b[i].low,b[i+1].close);
   normal/=14;
   for(int i=0;i<=2;i++)
      if(b[i].high-b[i].low>=2.5*normal) return -12;
   double size=b[0].high-b[0].low;
   double wick=side>0 ? b[0].high-b[0].close : b[0].close-b[0].low;
   if(size<=0 || wick>0.35*size || side*(b[0].close-b[5].close)>2.5*atr) return -13;
   if(setup==7)
   {
      double level=side>0 ? b[1].high : b[1].low;
      for(int i=2;i<=6;i++) level=side>0 ? MathMax(level,b[i].high) : MathMin(level,b[i].low);
      if(side*(b[0].close-level)<0.15*atr || side*(b[0].close-b[0].open)<0.5*size) return -14;
   }
   return setup;
}

// Range Break. The last closed bar tests a channel formed strictly before it.
int RangeSignal(BAR_SET,double atr,int mode)
{
   if(atr<=0 || b[0].high-b[0].low>2.5*atr) return 0;
   double lo=b[1].low,hi=b[1].high;
   for(int i=2;i<=20;i++) { lo=MathMin(lo,b[i].low); hi=MathMax(hi,b[i].high); }
   double body=b[0].close-b[0].open;
   if(hi-lo<2*atr || MathAbs(body)<0.2*atr) return 0;
   if(mode==5)
   {
      if(body>0 && b[0].low<=lo && b[0].close>lo && b[0].close<(hi+lo)/2) return 1;
      if(body<0 && b[0].high>=hi && b[0].close<hi && b[0].close>(hi+lo)/2) return -1;
   }
   if(mode==6)
   {
      if(body>0 && b[0].close>hi+0.1*atr) return 1;
      if(body<0 && b[0].close<lo-0.1*atr) return -1;
   }
   return 0;
}

// Gross target per lot for 3R net after the same fee and slippage reserves.
double RangeGross(double loss,double fee,double slipCost)
{
   return 3*(loss+fee)+fee+slipCost;
}

// 7 adds near-edge reversals. 8 trend pullback. 9 breakout retest.
int ExtraRange(BAR_SET,double atr,int mode)
{
   if(atr<=0 || b[0].high-b[0].low>2.5*atr) return 0;
   double body=b[0].close-b[0].open;
   if(MathAbs(body)<0.2*atr) return 0;
   int start=mode==9?2:1;
   double hi=b[start].high,lo=b[start].low;
   for(int i=start+1;i<start+20;i++)
   {
      hi=MathMax(hi,b[i].high);
      lo=MathMin(lo,b[i].low);
   }
   if(hi-lo<2*atr) return 0;
   double c=b[0].close,h=b[0].high,l=b[0].low;
   if(mode==7)
   {
      if(body>0 && l<=lo+0.35*atr && c>lo && c<(hi+lo)/2) return 1;
      if(body<0 && h>=hi-0.35*atr && c<hi && c>(hi+lo)/2) return -1;
   }
   if(mode==8)
   {
      double move=b[2].close-b[12].close;
      if(move>2*atr && b[1].close<b[1].open && body>0 && c>b[1].high && c<hi) return 1;
      if(move< -2*atr && b[1].close>b[1].open && body<0 && c<b[1].low && c>lo) return -1;
   }
   if(mode==9 && b[1].high-b[1].low<=2.5*atr)
   {
      if(b[1].close>hi+0.1*atr && MathAbs(l-hi)<=0.25*atr && body>0 && c>hi) return 1;
      if(b[1].close<lo-0.1*atr && MathAbs(h-lo)<=0.25*atr && body<0 && c<lo) return -1;
   }
   return 0;
}

// Split only the remaining combined risk. Never count unrealized gains as credit.
double RangeBudget(double available,double committed,int count,int slots)
{
   if(count<0 || count>=slots || slots<1 || slots>3 || committed<0 || available<=0) return 0;
   double room=MathMax(0.0,2.0-committed);
   double share=slots-count==3?0.60:slots-count==2?0.55:1.0;
   return MathMin(available,room*share);
}

double RangeClearance(double minimum,double spread,double slip)
{
   return minimum+MathMax(spread,2*slip);
}

// SpikeReversalEA presets: cautious, A, B, C, D (fixed), custom.
double SpikeCash(int mode,double custom)
{
   if(mode==0) return 2;
   if(mode==1) return 10;
   if(mode==2) return 25;
   if(mode==3) return 50;
   if(mode==5) return custom;
   return 0;
}

double SpikeRoom(int mode,double cash,int slots,double used,double openRisk,double equity,double peak,double start,double daily)
{
   double room=equity-peak*0.95-openRisk;
   if(daily>0) room=MathMin(room,equity-start+daily-openRisk);
   if(mode==0) room=MathMin(room,MathMin(2-used,equity*0.001));
   else if(mode!=4) room=MathMin(room,MathMin(cash,cash*slots-used));
   return MathMax(0,room);
}

double SpikeSize(int mode,double requested,double room,double cost,double minimum,double maximum,double step)
{
   if(room<=0 || cost<=0 || step<=0) return 0;
   if(mode==0) return minimum*cost<=room?minimum:0;
   if(mode!=4) return RoundLots(room,cost,minimum,maximum,step);
   if(requested<minimum || requested>maximum || requested*cost>room ||
      MathAbs(requested/step-MathFloor(requested/step+0.5))>0.000001) return 0;
   return requested;
}

int SpikeHalt(double equity,double peak,double start,double daily,int prior,bool rollover)
{
   if(prior==2 || equity<=peak*0.95) return 2;
   if((!rollover && prior==1) || (daily>0 && equity<=start-daily)) return 1;
   return 0;
}
