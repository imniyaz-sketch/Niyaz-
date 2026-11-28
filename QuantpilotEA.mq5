//+------------------------------------------------------------------+
//|                                                QuantpilotEA.mq5  |
//| EMA crossover with ATR-based risk controls for MetaTrader 5      |
//+------------------------------------------------------------------+
#property version   "1.00"
#property description "Quantpilot: EMA crossover EA with ATR stops and percentage risk sizing."
#property strict

#include <Trade/Trade.mqh>

input int      FastEMAPeriod       = 12;
input int      SlowEMAPeriod       = 26;
input int      ATRPeriod           = 14;
input double   RiskPercent         = 0.50;   // Percent of balance at risk per trade
input double   ATRStopMultiplier   = 2.0;
input double   RewardRiskRatio     = 2.0;
input int      MaxSpreadPoints     = 30;
input ulong    MagicNumber         = 26052801;
input int      SlippagePoints      = 10;

CTrade trade;
int fastHandle = INVALID_HANDLE;
int slowHandle = INVALID_HANDLE;
int atrHandle  = INVALID_HANDLE;
datetime lastBarTime = 0;

// Return true if a position already exists on this symbol. This avoids
// interfering with positions opened manually or by another EA.
bool HasPositionOnSymbol()
{
   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionSelectByTicket(ticket) && PositionGetString(POSITION_SYMBOL) == _Symbol)
         return true;
   }
   return false;
}

bool IsNewBar()
{
   datetime barTime = iTime(_Symbol, _Period, 0);
   if(barTime == 0 || barTime == lastBarTime)
      return false;
   lastBarTime = barTime;
   return true;
}

int VolumeDigits()
{
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   for(int digits = 0; digits <= 8; ++digits)
   {
      if(MathAbs(step - NormalizeDouble(step, digits)) < 1e-10)
         return digits;
   }
   return 8;
}

// Compute a volume rounded down to the broker's lot step. If the minimum
// allowed lot would exceed the requested risk, the trade is skipped.
double CalculateVolume(const double stopDistance)
{
   if(RiskPercent <= 0.0 || stopDistance <= 0.0)
      return 0.0;

   double balance   = AccountInfoDouble(ACCOUNT_BALANCE);
   double riskMoney = balance * RiskPercent / 100.0;
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(tickValue <= 0.0)
      tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double volumeMin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double volumeMax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double volumeStep= SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(balance <= 0.0 || tickSize <= 0.0 || tickValue <= 0.0 ||
      volumeMin <= 0.0 || volumeMax <= 0.0 || volumeStep <= 0.0)
      return 0.0;

   double lossPerLot = (stopDistance / tickSize) * tickValue;
   if(lossPerLot <= 0.0)
      return 0.0;

   double rawVolume = riskMoney / lossPerLot;
   if(rawVolume < volumeMin)
      return 0.0;

   double volume = MathMin(rawVolume, volumeMax);
   volume = MathFloor(volume / volumeStep + 1e-9) * volumeStep;
   volume = NormalizeDouble(volume, VolumeDigits());
   if(volume < volumeMin)
      return 0.0;
   return volume;
}

bool ReadSignal(bool &buySignal, bool &sellSignal, double &atrValue)
{
   buySignal = false;
   sellSignal = false;
   atrValue = 0.0;

   double fast[2], slow[2], atr[1];
   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   ArraySetAsSeries(atr, true);

   // Copy the two most recently closed bars (bar 2 then bar 1).
   if(CopyBuffer(fastHandle, 0, 1, 2, fast) != 2 ||
      CopyBuffer(slowHandle, 0, 1, 2, slow) != 2 ||
      CopyBuffer(atrHandle,  0, 1, 1, atr)  != 1)
      return false;

   atrValue = atr[0];
   if(atrValue <= 0.0)
      return false;

   buySignal  = (fast[0] <= slow[0] && fast[1] > slow[1]);
   sellSignal = (fast[0] >= slow[0] && fast[1] < slow[1]);
   return true;
}

void PlaceTrade(const bool isBuy, const double atrValue)
{
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;

   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   long stopsLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   if(point <= 0.0)
      return;

   double spreadPoints = (tick.ask - tick.bid) / point;
   if(MaxSpreadPoints > 0 && spreadPoints > MaxSpreadPoints)
   {
      Print("Quantpilot: spread filter blocked entry (", spreadPoints, " points).");
      return;
   }

   double stopDistance = MathMax(atrValue * ATRStopMultiplier, stopsLevel * point);
   if(stopDistance <= 0.0)
      return;

   double entry = isBuy ? tick.ask : tick.bid;
   double stopLoss = isBuy ? entry - stopDistance : entry + stopDistance;
   double takeProfit = isBuy ? entry + stopDistance * RewardRiskRatio
                             : entry - stopDistance * RewardRiskRatio;
   stopLoss = NormalizeDouble(stopLoss, digits);
   takeProfit = NormalizeDouble(takeProfit, digits);

   double volume = CalculateVolume(stopDistance);
   if(volume <= 0.0)
   {
      Print("Quantpilot: trade skipped; calculated volume is below broker minimum or invalid.");
      return;
   }

   bool sent = isBuy
      ? trade.Buy(volume, _Symbol, 0.0, stopLoss, takeProfit, "Quantpilot EMA buy")
      : trade.Sell(volume, _Symbol, 0.0, stopLoss, takeProfit, "Quantpilot EMA sell");

   if(!sent)
      Print("Quantpilot: order failed: ", trade.ResultRetcode(), " - ", trade.ResultRetcodeDescription());
   else
      Print("Quantpilot: ", (isBuy ? "buy" : "sell"), " order placed; volume=", volume,
            ", SL=", stopLoss, ", TP=", takeProfit);
}

int OnInit()
{
   if(FastEMAPeriod <= 0 || SlowEMAPeriod <= 0 || FastEMAPeriod >= SlowEMAPeriod ||
      ATRPeriod <= 0 || RiskPercent <= 0.0 || ATRStopMultiplier <= 0.0 || RewardRiskRatio <= 0.0)
   {
      Print("Quantpilot: invalid inputs. Fast EMA must be lower than slow EMA and risk/ATR inputs positive.");
      return INIT_PARAMETERS_INCORRECT;
   }

   fastHandle = iMA(_Symbol, _Period, FastEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
   slowHandle = iMA(_Symbol, _Period, SlowEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
   atrHandle  = iATR(_Symbol, _Period, ATRPeriod);
   if(fastHandle == INVALID_HANDLE || slowHandle == INVALID_HANDLE || atrHandle == INVALID_HANDLE)
   {
      Print("Quantpilot: failed to create indicator handles.");
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(SlippagePoints);
   trade.SetTypeFillingBySymbol(_Symbol);
   lastBarTime = iTime(_Symbol, _Period, 0);
   Print("Quantpilot initialized for ", _Symbol, " on ", EnumToString(_Period));
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(fastHandle != INVALID_HANDLE) IndicatorRelease(fastHandle);
   if(slowHandle != INVALID_HANDLE) IndicatorRelease(slowHandle);
   if(atrHandle  != INVALID_HANDLE) IndicatorRelease(atrHandle);
}

void OnTick()
{
   if(!IsNewBar() || HasPositionOnSymbol())
      return;

   bool buySignal, sellSignal;
   double atrValue;
   if(!ReadSignal(buySignal, sellSignal, atrValue))
      return;

   if(buySignal)
      PlaceTrade(true, atrValue);
   else if(sellSignal)
      PlaceTrade(false, atrValue);
}
