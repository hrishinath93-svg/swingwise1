import 'dart:math';
import 'market_data.dart';

/// Invented prices for exploring the interface. These are not market quotes.
Map<Equity,List<Candle>> sampleSeries() {
  final result=<Equity,List<Candle>>{};
  final names=['ALPHA','BETA','GAMMA'];
  for (var n=0;n<names.length;n++) {
    final equity=Equity('DEMO'+names[n],'Fictional sample '+names[n],Exchange.nse);
    final days=<DateTime>[];
    var date=DateTime.now();
    while (days.length<260) {
      if (date.weekday<=5) days.add(DateTime(date.year,date.month,date.day));
      date=date.subtract(const Duration(days:1));
    }
    final rng=Random(42+n);
    final bars=<Candle>[];
    var previous=350.0+n*240;
    for (var i=0;i<260;i++) {
      final close=350+n*240+i*(.38+n*.07)+sin(i/4.8)*(3+n);
      final open=previous+(rng.nextDouble()-.5)*1.5;
      final high=max(open,close)+1+rng.nextDouble()*1.8;
      final low=min(open,close)-1-rng.nextDouble()*1.8;
      bars.add(Candle(days[259-i],open,high,low,close,700000+rng.nextInt(120000)));
      previous=close;
    }
    if (n==0) {
      final prior=bars[258];
      final high=bars.sublist(239,259).map((b)=>b.high).reduce(max);
      bars[259]=Candle(days.first,prior.close,high+2,prior.close-1,high+1,1400000);
    }
    result[equity]=bars;
  }
  return result;
}
