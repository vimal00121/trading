//+------------------------------------------------------------------+
//|                                        ChandelierTripleCandle.mq5|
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
#property description "Chandelier trend (22,20,3) + 3 candles >50% body, enter on open of 4th candle, fixed pip TP, SL at 4th candle close"

#include <Trade/Trade.mqh>

input group "Chandelier Exit (trend)"
input int    InpLookback        = 22;      // Highest high / lowest low lookback (bars)
input int    InpATRPeriod       = 20;      // ATR period
input double InpMultiplier      = 3.0;     // ATR multiplier

input group "Candle body filter"
input int    InpRequiredBars    = 3;       // Conforming candles required
input double InpBodyRatio       = 0.50;    // Min body size as fraction of candle range

input group "Trade settings"
input double InpLots            = 0.10;    // Lot size
input double InpTakeProfitPips  = 10.0;    // Take profit (pips)
input bool   InpFlipExit        = false;   // Also close on opposite Chandelier flip
input bool   InpAllowLong       = true;    // Allow buy trades
input bool   InpAllowShort      = true;    // Allow sell trades
input ulong  InpMagic           = 222203;  // Magic number

CTrade   trade;
int      atrHandle  = INVALID_HANDLE;
datetime lastBarTime = 0;

int  trendDir   = 0;     // +1 bullish, -1 bearish, 0 undefined
int  bodyCount  = 0;     // consecutive conforming candles
bool entryTaken = false; // one entry per flip

//+------------------------------------------------------------------+
int OnInit()
{
   atrHandle = iATR(_Symbol, _Period, InpATRPeriod);
   if(atrHandle == INVALID_HANDLE)
   {
      Print("Failed to create ATR handle");
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(10);
   trade.SetTypeFillingBySymbol(_Symbol);

   trendDir    = 0;
   bodyCount   = 0;
   entryTaken  = false;
   lastBarTime = 0;

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(atrHandle != INVALID_HANDLE)
      IndicatorRelease(atrHandle);
}

//+------------------------------------------------------------------+
double PipSize()
{
   int d = _Digits;
   if(d == 2 || d == 3 || d == 5)
      return _Point * 10.0;
   return _Point;
}

//+------------------------------------------------------------------+
bool GetOpenPosition(ulong &ticket, long &type)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic)
         continue;
      ticket = t;
      type   = PositionGetInteger(POSITION_TYPE);
      return true;
   }
   return false;
}

//+------------------------------------------------------------------+
void CloseOwnPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic)
         continue;
      trade.PositionClose(t);
   }
}

//+------------------------------------------------------------------+
void SetEntryCandleCloseSL(ulong ticket, long type)
{
   if(!PositionSelectByTicket(ticket))
      return;

   datetime opTime = (datetime)PositionGetInteger(POSITION_TIME);
   int      shift  = iBarShift(_Symbol, _Period, opTime);
   if(shift <= 0)
      return;

   double entryCandleClose = iClose(_Symbol, _Period, shift);
   if(entryCandleClose <= 0)
      return;

   double curSL     = PositionGetDouble(POSITION_SL);
   double curTP     = PositionGetDouble(POSITION_TP);
   double stopsDist = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double sl        = NormalizeDouble(entryCandleClose, _Digits);

   if(MathAbs(curSL - sl) < _Point)
      return;

   if(type == POSITION_TYPE_BUY)
   {
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(sl >= bid - stopsDist)
         return;
      if(trade.PositionModify(ticket, sl, curTP))
         PrintFormat("SL moved to 4th candle close: %s", DoubleToString(sl, _Digits));
   }
   else if(type == POSITION_TYPE_SELL)
   {
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(sl <= ask + stopsDist)
         return;
      if(trade.PositionModify(ticket, sl, curTP))
         PrintFormat("SL moved to 4th candle close: %s", DoubleToString(sl, _Digits));
   }
}

//+------------------------------------------------------------------+
void OnTick()
{
   datetime barTime = iTime(_Symbol, _Period, 0);
   if(barTime == lastBarTime)
      return;
   lastBarTime = barTime;

   if(Bars(_Symbol, _Period) < InpLookback + 2)
      return;

   double atr[1];
   if(CopyBuffer(atrHandle, 0, 1, 1, atr) != 1)
      return;

   int hhShift = iHighest(_Symbol, _Period, MODE_HIGH, InpLookback, 1);
   int llShift = iLowest(_Symbol, _Period, MODE_LOW, InpLookback, 1);
   if(hhShift < 0 || llShift < 0)
      return;

   double hh = iHigh(_Symbol, _Period, hhShift);
   double ll = iLow(_Symbol, _Period, llShift);
   double longStop  = hh - InpMultiplier * atr[0];
   double shortStop = ll + InpMultiplier * atr[0];

   double open1  = iOpen(_Symbol, _Period, 1);
   double high1  = iHigh(_Symbol, _Period, 1);
   double low1   = iLow(_Symbol, _Period, 1);
   double close1 = iClose(_Symbol, _Period, 1);

   int newTrend = trendDir;
   if(trendDir <= 0 && close1 > shortStop)
      newTrend = 1;
   else if(trendDir >= 0 && close1 < longStop)
      newTrend = -1;

   ulong ticket = 0;
   long  posType = -1;
   bool  havePos = GetOpenPosition(ticket, posType);

   if(newTrend != trendDir)
   {
      trendDir   = newTrend;
      bodyCount  = 0;
      entryTaken = false;

      if(InpFlipExit)
      {
         if(trendDir == 1 && havePos && posType == POSITION_TYPE_SELL)
         {
            CloseOwnPositions();
            havePos = false;
         }
         else if(trendDir == -1 && havePos && posType == POSITION_TYPE_BUY)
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

   double pip = PipSize();
   double tpDist = InpTakeProfitPips * pip;
   double stopsDist = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;

   if(trendDir == 1 && !havePos && !entryTaken && bodyCount >= InpRequiredBars && InpAllowLong)
   {
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double sl  = NormalizeDouble(shortStop, _Digits);
      double tp  = NormalizeDouble(ask + tpDist, _Digits);
      if(sl >= ask - stopsDist || tp <= ask + stopsDist)
      {
         PrintFormat("BUY skipped: temporary SL at Chandelier band %s too close to price",
                     DoubleToString(sl, _Digits));
      }
      else if(trade.Buy(InpLots, _Symbol, 0.0, sl, tp, "ChandelierTripleCandle buy"))
      {
         entryTaken = true;
         PrintFormat("BUY at open of 4th candle: %d conforming candles, SL=%s (temp), TP=%s",
                     bodyCount, DoubleToString(sl, _Digits), DoubleToString(tp, _Digits));
      }
   }
   else if(trendDir == -1 && !havePos && !entryTaken && bodyCount >= InpRequiredBars && InpAllowShort)
   {
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double sl  = NormalizeDouble(longStop, _Digits);
      double tp  = NormalizeDouble(bid - tpDist, _Digits);
      if(sl <= bid + stopsDist || tp >= bid - stopsDist)
      {
         PrintFormat("SELL skipped: temporary SL at Chandelier band %s too close to price",
                     DoubleToString(sl, _Digits));
      }
      else if(trade.Sell(InpLots, _Symbol, 0.0, sl, tp, "ChandelierTripleCandle sell"))
      {
         entryTaken = true;
         PrintFormat("SELL at open of 4th candle: %d conforming candles, SL=%s (temp), TP=%s",
                     bodyCount, DoubleToString(sl, _Digits), DoubleToString(tp, _Digits));
      }
   }

   if(GetOpenPosition(ticket, posType))
      SetEntryCandleCloseSL(ticket, posType);
}
//+------------------------------------------------------------------+
