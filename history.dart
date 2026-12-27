import 'dart:math';
import 'market_data.dart';
import 'strategy.dart';

class HistoricalTrade {
  const HistoricalTrade(this.entryIndex, this.exitIndex, this.netR);
  final int entryIndex, exitIndex;
  final double netR;
}

class HistoryResult {
  const HistoryResult(this.trades, this.splitIndex);
  final List<HistoricalTrade> trades;
  final int splitIndex;
  List<HistoricalTrade> get training => trades.where((t)=>t.exitIndex < splitIndex).toList();
  List<HistoricalTrade> get holdout => trades.where((t)=>t.entryIndex >= splitIndex).toList();
}

/// Daily-bar, long-only simulation. Signals use only bars available at the
/// signal close. Entry is a next-session stop order, valid for that session.
/// If both stop and target occur in a bar, the stop is assumed first.
class HistoricalSimulation {
  static const feePerSideBps = 10.0;
  static const slippagePerSideBps = 5.0;
  static const maxHoldingDays = 20;
  static HistoryResult run(Equity equity, List<Candle> bars, StrategyRules rules) {
    final trades = <HistoricalTrade>[];
    final split = (bars.length*.7).floor();
    final slip = slippagePerSideBps/10000;
    final fee = feePerSideBps/10000;
    var i = 54;
    while (i < bars.length-1) {
      final history = bars.sublist(max(0,i-119),i+1);
      final signal = SignalEngine.analyze(equity,history,rules);
      if (!signal.passed || bars[i+1].high < signal.entry) { i++; continue; }
      final entryBar = bars[i+1];
      final fill = max(entryBar.open,signal.entry)*(1+slip);
      final risk = fill-signal.stop;
      if (risk <= 0 || fill > signal.target1) { i++; continue; }
      final target = fill + rules.targetR*risk;
      final end = min(i+maxHoldingDays,bars.length-1);
      double? exit;
      var exitIndex = i+1;
      for (var j=i+1; j<=end; j++) {
        final b = bars[j];
        if (b.low <= signal.stop) {
          exit = min(b.open,signal.stop)*(1-slip);
        } else if (b.high >= target) {
          exit = target*(1-slip);
        } else if (j == i+maxHoldingDays) {
          exit = b.close*(1-slip);
        }
        if (exit != null) { exitIndex = j; break; }
      }
      // Exclude positions still open at the end of the file.
      if (exit == null) break;
      final net = (exit-fill-(fill+exit)*fee)/risk;
      trades.add(HistoricalTrade(i+1,exitIndex,net));
      i = exitIndex+1;
    }
    return HistoryResult(trades,split);
  }

  static double totalR(List<HistoricalTrade> trades) => trades.fold(0.0,(s,t)=>s+t.netR);
  static double winRate(List<HistoricalTrade> trades) =>
      trades.isEmpty ? 0 : 100*trades.where((t)=>t.netR>0).length/trades.length;
  static double drawdownR(List<HistoricalTrade> trades) {
    var equity=0.0, peak=0.0, drawdown=0.0;
    for (final t in trades) {
      equity+=t.netR;
      peak=max(peak,equity);
      drawdown=max(drawdown,peak-equity);
    }
    return drawdown;
  }
}
