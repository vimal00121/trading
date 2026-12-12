//+------------------------------------------------------------------+
//|                                        ChandelierTripleCandle.mq4|
//|  Trend: Chandelier Exit (lookback 22, ATR 20, multiplier 3)      |
//|  Entry: after 3 consecutive candles with >50% body closing in    |
//|  the trend direction, buy (bullish) / sell (bearish) at the open |
//|  of the 4th candle.                                              |
//|  Exit:  TP = fixed pips (default 10, gold). SL = close price of  |
//|  the 4th candle (entry candle), applied once it closes; a        |
//|  temporary protective SL sits at the Chandelier band until then. |
//+------------------------------------------------------------------+
#property copyright   "Chandelier Triple Candle EA"
#property version     "2.10"
#property strict
#property description "Chandelier trend (22,20,3) + 3 candles >50% body, enter on open of 4th candle, fixed pip TP, SL at 4th candle close"

input string InpChandelierHeader   = "--- Chandelier Exit (trend) ---";
input int    InpLookback           = 22;      // Highest high / lowest low lookback (bars)
input int    InpATRPeriod          = 20;      // ATR period
input double InpMultiplier         = 3.0;     // ATR multiplier

input string InpCandleHeader       = "--- Candle body filter ---";
input int    InpRequiredBars       = 3;       // Conforming candles required
input double InpBodyRatio          = 0.50;    // Min body size as fraction of candle range

input string InpTradeHeader        = "--- Trade settings ---";
input double InpLots               = 0.10;    // Lot size
input double InpTakeProfitPips     = 10.0;    // Take profit (pips)
input bool   InpFlipExit           = false;   // Also close on opposite Chandelier flip
input bool   InpAllowLong          = true;    // Allow buy trades
input bool   InpAllowShort         = true;    // Allow sell trades
input int    InpSlippagePoints     = 10;      // Max slippage (points)
input int    InpMagic              = 222203;  // Magic number

datetime lastBarTime = 0;

int  trendDir   = 0;     // +1 bullish, -1 bearish, 0 undefined
int  bodyCount  = 0;     // consecutive conforming candles
bool entryTaken = false; // one entry per flip

//+------------------------------------------------------------------+
int OnInit()
{
   trendDir    = 0;
   bodyCount   = 0;
   entryTaken  = false;
   lastBarTime = 0;

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
double PipSize()
{
   int d = Digits;
   if(d == 2 || d == 3 || d == 5)
      return Point * 10.0;
   return Point;
}

//+------------------------------------------------------------------+
double StopDistancePoints()
{
   return MarketInfo(Symbol(), MODE_STOPLEVEL) * Point;
}

//+------------------------------------------------------------------+
int GetOpenTicket(int &type)
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES))
         continue;
      if(OrderSymbol() != Symbol())
         continue;
      if(OrderMagicNumber() != InpMagic)
         continue;
      if(OrderType() != OP_BUY && OrderType() != OP_SELL)
         continue;
      type = OrderType();
      return OrderTicket();
   }
   return -1;
}

//+------------------------------------------------------------------+
void CloseOwnPositions()
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES))
         continue;
      if(OrderSymbol() != Symbol())
         continue;
      if(OrderMagicNumber() != InpMagic)
         continue;
      if(OrderType() == OP_BUY)
      {
         RefreshRates();
         OrderClose(OrderTicket(), OrderLots(), Bid, InpSlippagePoints, clrOrange);
      }
      else if(OrderType() == OP_SELL)
      {
         RefreshRates();
         OrderClose(OrderTicket(), OrderLots(), Ask, InpSlippagePoints, clrOrange);
      }
   }
}

//+------------------------------------------------------------------+
void SetEntryCandleCloseSL(int ticket)
{
   if(!OrderSelect(ticket, SELECT_BY_TICKET))
      return;

   datetime opTime = OrderOpenTime();
   int      shift  = iBarShift(NULL, 0, opTime);
   if(shift <= 0)
      return;

   double entryCandleClose = iClose(NULL, 0, shift);
   if(entryCandleClose <= 0)
      return;

   double curSL     = OrderStopLoss();
   double curTP     = OrderTakeProfit();
   double stopsDist = StopDistancePoints();
   double sl        = NormalizeDouble(entryCandleClose, Digits);

   if(MathAbs(curSL - sl) < Point)
      return;

   if(OrderType() == OP_BUY)
   {
      RefreshRates();
      if(sl >= Bid - stopsDist)
         return;
      if(OrderModify(ticket, OrderOpenPrice(), sl, curTP, 0, clrDodgerBlue))
         Print("SL moved to 4th candle close: ", DoubleToString(sl, Digits));
      else
         Print("OrderModify failed: ", GetLastError());
   }
   else if(OrderType() == OP_SELL)
   {
      RefreshRates();
      if(sl <= Ask + stopsDist)
         return;
      if(OrderModify(ticket, OrderOpenPrice(), sl, curTP, 0, clrTomato))
         Print("SL moved to 4th candle close: ", DoubleToString(sl, Digits));
      else
         Print("OrderModify failed: ", GetLastError());
   }
}

//+------------------------------------------------------------------+
void OnTick()
{
   if(Time[0] == lastBarTime)
      return;
   lastBarTime = Time[0];

   if(Bars < InpLookback + 2)
      return;

   double atr = iATR(NULL, 0, InpATRPeriod, 1);
   if(atr <= 0)
      return;

   int    hhShift = iHighest(NULL, 0, MODE_HIGH, InpLookback, 1);
   int    llShift = iLowest(NULL, 0, MODE_LOW, InpLookback, 1);
   if(hhShift < 0 || llShift < 0)
      return;

   double hh = iHigh(NULL, 0, hhShift);
   double ll = iLow(NULL, 0, llShift);
   double longStop  = hh - InpMultiplier * atr;
   double shortStop = ll + InpMultiplier * atr;

   double open1  = iOpen(NULL, 0, 1);
   double high1  = iHigh(NULL, 0, 1);
   double low1   = iLow(NULL, 0, 1);
   double close1 = iClose(NULL, 0, 1);

   int newTrend = trendDir;
   if(trendDir <= 0 && close1 > shortStop)
      newTrend = 1;
   else if(trendDir >= 0 && close1 < longStop)
      newTrend = -1;

   int posType  = -1;
   int ticket   = GetOpenTicket(posType);
   bool havePos = (ticket > 0);

   if(newTrend != trendDir)
   {
      trendDir   = newTrend;
      bodyCount  = 0;
      entryTaken = false;

      if(InpFlipExit)
      {
         if(trendDir == 1 && havePos && posType == OP_SELL)
         {
            CloseOwnPositions();
            havePos = false;
         }
         else if(trendDir == -1 && havePos && posType == OP_BUY)
         {
            CloseOwnPositions();
            havePos = false;
         }
      }
   }

   double range = high1 - low1;
   double body  = MathAbs(close1 - open1);
   bool   strongBull = (range > 0 && close1 > open1 && body / range >= InpBodyRatio);
   bool   strongBear = (range > 0 && open1 > close1 && body / range >= InpBodyRatio);

   if(trendDir == 1)
      bodyCount = strongBull ? bodyCount + 1 : 0;
   else if(trendDir == -1)
      bodyCount = strongBear ? bodyCount + 1 : 0;

   double pip       = PipSize();
   double tpDist    = InpTakeProfitPips * pip;
   double stopsDist = StopDistancePoints();

   if(trendDir == 1 && !havePos && !entryTaken && bodyCount >= InpRequiredBars && InpAllowLong)
   {
      RefreshRates();
      double sl = NormalizeDouble(shortStop, Digits);
      double tp = NormalizeDouble(Ask + tpDist, Digits);
      if(sl >= Ask - stopsDist || tp <= Ask + stopsDist)
      {
         Print("BUY skipped: temporary SL at Chandelier band ",
               DoubleToString(sl, Digits), " too close to price");
      }
      else
      {
         int t = OrderSend(Symbol(), OP_BUY, InpLots, Ask, InpSlippagePoints,
                           sl, tp, "ChandelierTripleCandle buy", InpMagic, 0, clrBlue);
         if(t > 0)
         {
            entryTaken = true;
            Print("BUY at open of 4th candle: ", bodyCount,
                  " conforming candles, SL=", DoubleToString(sl, Digits),
                  " (temp), TP=", DoubleToString(tp, Digits));
         }
         else
            Print("OrderSend BUY failed: ", GetLastError());
      }
   }
   else if(trendDir == -1 && !havePos && !entryTaken && bodyCount >= InpRequiredBars && InpAllowShort)
   {
      RefreshRates();
      double sl = NormalizeDouble(longStop, Digits);
      double tp = NormalizeDouble(Bid - tpDist, Digits);
      if(sl <= Bid + stopsDist || tp >= Bid - stopsDist)
      {
         Print("SELL skipped: temporary SL at Chandelier band ",
               DoubleToString(sl, Digits), " too close to price");
      }
      else
      {
         int t = OrderSend(Symbol(), OP_SELL, InpLots, Bid, InpSlippagePoints,
                           sl, tp, "ChandelierTripleCandle sell", InpMagic, 0, clrRed);
         if(t > 0)
         {
            entryTaken = true;
            Print("SELL at open of 4th candle: ", bodyCount,
                  " conforming candles, SL=", DoubleToString(sl, Digits),
                  " (temp), TP=", DoubleToString(tp, Digits));
         }
         else
            Print("OrderSend SELL failed: ", GetLastError());
      }
   }

   int curType = -1;
   int curTicket = GetOpenTicket(curType);
   if(curTicket > 0)
      SetEntryCandleCloseSL(curTicket);
}
//+------------------------------------------------------------------+
