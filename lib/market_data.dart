import 'dart:math';

enum Exchange { nse, bse }

class Candle {
  const Candle(this.date, this.open, this.high, this.low, this.close, this.volume);
  final DateTime date;
  final double open, high, low, close;
  final int volume;
}

class Equity {
  const Equity(this.symbol, this.name, this.exchange);
  final String symbol, name;
  final Exchange exchange;
}

abstract interface class MarketDataProvider {
  Future<List<Candle>> fetchDaily(Exchange exchange, String symbol,
      DateTime from, DateTime to);
}

/// Deterministic, invented bars for UI previews only; never represents a live quote.
class DemoMarketDataProvider implements MarketDataProvider {
  @override
  Future<List<Candle>> fetchDaily(Exchange exchange, String symbol,
      DateTime from, DateTime to) async {
    final seed = symbol.codeUnits.fold<int>(exchange.index + 17, (a, b) => a + b);
    final rng = Random(seed);
    final bars = <Candle>[];
    var price = 820 + seed * 1.7;
    for (var i = 95; i >= 0; i--) {
      final day = DateTime.now().subtract(Duration(days: i));
      if (day.weekday == DateTime.saturday || day.weekday == DateTime.sunday) continue;
      final drift = (rng.nextDouble() - .46) * price * .018;
      final open = price;
      price = (price + drift).clamp(10, double.infinity);
      final high = max(open, price) + rng.nextDouble() * price * .009;
      final low = min(open, price) - rng.nextDouble() * price * .009;
      bars.add(Candle(day, open, high, low, price, 250000 + rng.nextInt(900000)));
    }
    return bars;
  }
}
