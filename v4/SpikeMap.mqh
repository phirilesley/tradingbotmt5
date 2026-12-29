// Chart annotations only. Use the same closed bars and ATR as SpikeDecision.
input bool ShowSpikeMap=true; // Show V4 watch zone, setup and filled orders
string spikeMapText="";
bool MapVisible()
{
   return ShowSpikeMap && (!MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_VISUAL_MODE));
}
void SpikeMap(const MqlRates &five[],datetime stamp,int direction,double volatility,int result)
{
   if(!MapVisible()) return;
   bool buy=direction>0;
   string action=buy?"BUY":"SELL";
   string name="V4.SpikeMap.Zone";
   spikeMapText="\nV4 "+TimeToString(stamp,TIME_MINUTES)+"  "+action;
   if(SpikeVariant==IMPULSE)
      spikeMapText+=" pullback | no fixed zone";
   else
   {
      double edge=buy?five[0].low:five[0].high;
      for(int j=1;j<12;j++) edge=buy?MathMin(edge,five[j].low):MathMax(edge,five[j].high);
      double lo=edge-volatility*.5,hi=edge+volatility*.5;
      spikeMapText+=" watch zone "+DoubleToString(lo,_Digits)+" - "+DoubleToString(hi,_Digits);
      ObjectCreate(0,name,OBJ_RECTANGLE,0,stamp-300,lo,stamp+PeriodSeconds()*3,hi);
      ObjectSetInteger(0,name,OBJPROP_COLOR,buy?clrDodgerBlue:clrOrange);
      ObjectSetInteger(0,name,OBJPROP_WIDTH,2);
      ObjectSetInteger(0,name,OBJPROP_FILL,false);
      ObjectSetString(0,name,OBJPROP_TOOLTIP,spikeMapText+" | Watch only, not an order");
   }
   spikeMapText+=result>0?" | Setup detected - see order status":" | Waiting";
}
void SpikeFill(ulong deal,int direction,datetime stamp,double price)
{
   if(!MapVisible()) return;
   string name="V4.SpikeMap.Fill."+IntegerToString((long)deal);
   bool buy=direction>0;
   if(ObjectCreate(0,name,buy?OBJ_ARROW_BUY:OBJ_ARROW_SELL,0,stamp,price))
      ObjectSetString(0,name,OBJPROP_TOOLTIP,(buy?"V4 BUY filled at ":"V4 SELL filled at ")+DoubleToString(price,_Digits)+" "+TimeToString(stamp,TIME_DATE|TIME_SECONDS));
}
