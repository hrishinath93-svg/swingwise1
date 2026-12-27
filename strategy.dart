import 'dart:math';
import 'market_data.dart';

class StrategyRules {
  const StrategyRules({this.entryBufferPct = .3, this.atrMultiple = 1.5,
    this.targetR = 2, this.secondTargetR = 3, this.minRelativeVolume = 1.2,
    this.riskPct = 1});
  final double entryBufferPct, atrMultiple, targetR, secondTargetR, minRelativeVolume, riskPct;
  StrategyRules copyWith({double? entryBufferPct, double? atrMultiple, double? targetR,
    double? secondTargetR, double? minRelativeVolume, double? riskPct}) => StrategyRules(
    entryBufferPct:entryBufferPct ?? this.entryBufferPct, atrMultiple:atrMultiple ?? this.atrMultiple,
    targetR:targetR ?? this.targetR, secondTargetR:secondTargetR ?? this.secondTargetR,
    minRelativeVolume:minRelativeVolume ?? this.minRelativeVolume, riskPct:riskPct ?? this.riskPct);
}

class SignalCheck {
  const SignalCheck(this.description, this.passed);
  final String description;
  final bool passed;
}

class Signal {
  const Signal({required this.equity, required this.setup, required this.price,
    required this.entry, required this.stop, required this.target1,
    required this.target2, required this.rsi, required this.relativeVolume,
    required this.zoneLow, required this.zoneHigh, required this.supply,
    required this.checks, required this.passed, required this.confirmedZone, required this.date});
  final Equity equity;
  final String setup;
  final double price, entry, stop, target1, target2, rsi, relativeVolume, zoneLow, zoneHigh, supply;
  final List<SignalCheck> checks;
  final bool passed, confirmedZone;
  final DateTime date;
  String get label => passed ? 'WATCH' : 'WAIT';
}

/// Long-only daily setups. A zone is a confirmed pivot low followed by a
/// 1.5 ATR rally, with no subsequent close below the pivot. All inputs are
/// available at the close of the signal bar.
class SignalEngine {
  static double _ema(List<double> xs, int n) {
    var value = xs.take(n).reduce((a,b) => a+b) / n;
    final k = 2 / (n+1);
    for (final x in xs.skip(n)) { value = x*k + value*(1-k); }
    return value;
  }

  static double _rsi(List<double> xs) {
    var gain = 0.0, loss = 0.0;
    for (var i=1; i<=14; i++) {
      final change = xs[i]-xs[i-1];
      gain += max(change, 0.0)/14;
      loss += max(-change, 0.0)/14;
    }
    for (var i=15; i<xs.length; i++) {
      final change = xs[i]-xs[i-1];
      gain = (gain*13+max(change,0.0))/14;
      loss = (loss*13+max(-change,0.0))/14;
    }
    if (gain == 0 && loss == 0) return 50;
    return loss == 0 ? 100 : 100-100/(1+gain/loss);
  }

  static double _atr(List<Candle> bars) {
    var sum = 0.0;
    for (var i=bars.length-14; i<bars.length; i++) {
      final b = bars[i], previous = bars[i-1].close;
      sum += max(b.high-b.low, max((b.high-previous).abs(), (b.low-previous).abs()));
    }
    return sum/14;
  }

  static Signal analyze(Equity equity, List<Candle> bars, StrategyRules rules) {
    if (bars.length < 55) throw ArgumentError('At least 55 daily candles are required.');
    final closes = bars.map((b)=>b.close).toList();
    final last = bars.last, price = last.close, atr = _atr(bars);
    final ema20 = _ema(closes,20), ema50 = _ema(closes,50), rsi = _rsi(closes);
    final volumeAvg = bars.sublist(bars.length-21,bars.length-1)
        .map((b)=>b.volume.toDouble()).reduce((a,b)=>a+b)/20;
    final rv = volumeAvg > 0 ? last.volume/volumeAvg : 0.0;
    final supply = bars.sublist(bars.length-21,bars.length-1).map((b)=>b.high).reduce(max);
    double? zone;
    for (var i=bars.length-3; i>=max(2,bars.length-60); i--) {
      final low = bars[i].low;
      if (low > bars[i-1].low || low > bars[i-2].low ||
          low >= bars[i+1].low || low >= bars[i+2].low) continue;
      final after = bars.sublist(i+1);
      final rallied = after.map((b)=>b.high).reduce(max) >= low+1.5*atr;
      final intact = after.every((b)=>b.close >= low);
      if (rallied && intact) { zone = low; break; }
    }
    final zoneLow = zone ?? bars.sublist(bars.length-20,bars.length-1).map((b)=>b.low).reduce(min);
    final zoneHigh = zoneLow + .5*atr;
    final retest = zone != null && last.low <= zoneHigh && price >= zoneLow && price > last.open;
    final breakout = price > supply;
    final trend = ema20 > ema50 && price > ema50;
    final momentum = rsi >= 50 && rsi <= 75;
    final volume = rv >= rules.minRelativeVolume;
    final setup = breakout ? 'Supply breakout' : retest ? 'Demand retest' : 'No setup';
    final entry = price*(1+rules.entryBufferPct/100);
    final stop = min((retest && !breakout ? zoneLow : last.low)-.25*atr,
        entry-rules.atrMultiple*atr);
    final risk = entry-stop;
    final checks = [
      SignalCheck(setup == 'Supply breakout' ? 'Close above recent supply' :
        setup == 'Demand retest' ? 'Rejection from a confirmed demand zone' : 'No demand retest or supply breakout', breakout || retest),
      SignalCheck('EMA 20 above EMA 50 and price above EMA 50', trend),
      SignalCheck('RSI ' + rsi.toStringAsFixed(0) + ' · required 50–75', momentum),
      SignalCheck('Volume ' + rv.toStringAsFixed(1) + '× average', volume),
    ];
    final passed = checks.every((c)=>c.passed) && atr > 0 && stop > 0 && risk > 0;
    return Signal(equity:equity,setup:setup,price:price,entry:entry,stop:stop,
      target1:entry+rules.targetR*risk,target2:entry+rules.secondTargetR*risk,
      rsi:rsi,relativeVolume:rv,zoneLow:zoneLow,zoneHigh:zoneHigh,supply:supply,
      checks:checks,passed:passed,confirmedZone:zone!=null,date:last.date);
  }
}
