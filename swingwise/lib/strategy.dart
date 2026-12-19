import 'dart:math';
import 'market_data.dart';

class StrategyRules {
  const StrategyRules({this.entryBufferPct = .3, this.atrMultiple = 1.5,
    this.targetR = 2, this.secondTargetR = 3, this.minRelativeVolume = 1.2,
    this.riskPct = 1});
  final double entryBufferPct, atrMultiple, targetR, secondTargetR, minRelativeVolume, riskPct;
}

class Signal {
  const Signal({required this.equity, required this.label, required this.price,
    required this.entry, required this.stop, required this.target1,
    required this.target2, required this.rsi, required this.relativeVolume,
    required this.zoneLow, required this.zoneHigh, required this.reasons,
    required this.passed});
  final Equity equity;
  final String label;
  final double price, entry, stop, target1, target2, rsi, relativeVolume, zoneLow, zoneHigh;
  final List<String> reasons;
  final bool passed;
}

class SignalEngine {
  static double _ema(List<double> xs, int n) {
    var e = xs.take(n).reduce((a,b) => a+b) / n;
    final k = 2 / (n + 1);
    for (final x in xs.skip(n)) { e = x * k + e * (1-k); }
    return e;
  }
  static double _rsi(List<double> xs) {
    var up = 0.0, down = 0.0;
    for (var i = xs.length - 14; i < xs.length; i++) {
      final d = xs[i] - xs[i-1]; if (d > 0) up += d; else down -= d;
    }
    return down == 0 ? 100 : 100 - 100 / (1 + up / down);
  }

  static Signal analyze(Equity equity, List<Candle> bars, StrategyRules rules) {
    if (bars.length < 55) throw ArgumentError('At least 55 daily candles are required.');
    final closes = bars.map((b) => b.close).toList();
    final recent = bars.sublist(bars.length - 20, bars.length - 1);
    final zoneLow = recent.map((b) => b.low).reduce(min);
    final zoneHigh = zoneLow * 1.012;
    final supplyHigh = recent.map((b) => b.high).reduce(max);
    final last = bars.last, price = last.close;
    final ema20 = _ema(closes, 20), ema50 = _ema(closes, 50), rsi = _rsi(closes);
    final avgVol = bars.sublist(bars.length - 21, bars.length - 1).map((b) => b.volume.toDouble()).reduce((a,b)=>a+b)/20;
    final rv = last.volume / avgVol;
    final atr = bars.skip(bars.length - 14).map((b) => b.high - b.low).reduce((a,b)=>a+b)/14;
    final nearDemand = price >= zoneLow && price <= zoneHigh * 1.02;
    final supplyBreakout = price > supplyHigh && bars[bars.length - 2].close <= supplyHigh;
    final trend = ema20 > ema50, momentum = rsi >= 50 && rsi <= 70, volume = rv >= rules.minRelativeVolume;
    final entry = max(price, zoneHigh) * (1 + rules.entryBufferPct / 100);
    final stop = min(zoneLow, entry - rules.atrMultiple * atr);
    final risk = max(entry - stop, .01);
    final checks = [
      'Demand zone ₹${zoneLow.toStringAsFixed(1)}–₹${zoneHigh.toStringAsFixed(1)} ${nearDemand ? 'near price' : 'not near price'}',
      'Recent supply ₹${supplyHigh.toStringAsFixed(1)} ${supplyBreakout ? 'breakout' : 'not cleared'}',
      'EMA20 ${ema20 > ema50 ? 'above' : 'below'} EMA50',
      'RSI ${rsi.toStringAsFixed(0)} ${momentum ? 'in range' : 'outside 50–70'}',
      'Relative volume ${rv.toStringAsFixed(1)}× ${volume ? 'confirms' : 'below threshold'}',
      'Entry is next-session trigger; stop uses zone/ATR rule',
    ];
    final passed = trend && momentum && volume && (nearDemand || supplyBreakout);
    return Signal(equity: equity, label: passed ? 'WATCH' : (trend ? 'SETUP' : 'NO SIGNAL'),
      price: price, entry: entry, stop: stop, target1: entry + rules.targetR*risk,
      target2: entry + rules.secondTargetR*risk, rsi: rsi, relativeVolume: rv,
      zoneLow: zoneLow, zoneHigh: zoneHigh, reasons: checks, passed: passed);
  }
}
