// Closed candles only. Arrays are newest first. TRIX(14) with EMA(8) signal.
int SpikeDecision(const MqlRates &b[],const MqlRates &m[],const MqlRates &h[],const MqlRates &daily[],int side,int variant)
{
   double trend=h[39].close;
   for(int i=38;i>=0;i--) trend+=(h[i].close-trend)*2/21;
   if(side*(h[0].close-trend)<=0) return -1;
   if(variant!=1 && side*(daily[0].close-daily[0].open)<=0) return -2;
   double a=b[199].close,u=a,v=a,signal=0,prev=0,diff=0;
   for(int i=198;i>=0;i--)
   {
      a+=(b[i].close-a)*2/15;
      u+=(a-u)*2/15;
      double old=v;
      v+=(u-v)*2/15;
      double rate=(v-old)/old;
      signal+=(rate-signal)*2/9;
      prev=diff;
      diff=side*(rate-signal);
   }
   double atr=0;
   for(int i=1;i<=14;i++) atr+=MathMax(b[i].high,b[i+1].close)-MathMin(b[i].low,b[i+1].close);
   atr/=14;
   if(atr<=0 || b[0].high-b[0].low>2.5*atr) return -3;
   double edge=side>0?m[0].low:-m[0].high;
   for(int i=1;i<12;i++) edge=MathMin(edge,side>0?m[i].low:-m[i].high);
   double recent=side>0?b[0].low:-b[0].high;
   for(int i=1;i<5;i++) recent=MathMin(recent,side>0?b[i].low:-b[i].high);
   if(variant==2)
   {
      // A prior impulse, a pullback, then a renewed push in its direction.
      double impulse=0;
      for(int i=3;i<=15;i++) impulse=MathMax(impulse,side*(b[i].close-b[i].open));
      if(impulse<2*atr || side*(b[1].close-b[2].close)>=0 ||
         side*(b[0].close-b[0].open)<=0 || diff<=prev) return -6;
      return 2;
   }
   if(MathAbs(recent-edge)>.5*atr || side*b[0].close<=edge) return -4;
   if(diff<=0 || prev>0) return -5;
   if(variant==1) return 1;
   // Two separated swing tests with a bounce between them (M/W proxy).
   double prior=side>0?b[10].low:-b[10].high;
   double bounce=side*b[5].close;
   for(int i=11;i<40;i++) prior=MathMin(prior,side>0?b[i].low:-b[i].high);
   for(int i=6;i<10;i++) bounce=MathMax(bounce,side*b[i].close);
   if(MathAbs(prior-recent)>atr || bounce-recent<atr) return -7;
   return 3;
}
