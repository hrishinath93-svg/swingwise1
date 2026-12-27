import 'dart:convert';
import 'market_data.dart';

class CsvImportResult {
  const CsvImportResult({required this.rows, required this.symbols});
  final int rows;
  final List<Equity> symbols;
}

/// Imports normalized daily candles from CSV. Imported data stays in memory for
/// this app session. It is not a live feed and is never sent anywhere.
class CsvMarketDataProvider implements MarketDataProvider {
  final Map<String, Equity> _equities = {};
  final Map<String, List<Candle>> _candles = {};

  static String _key(Exchange exchange, String symbol) => '${exchange.name}:${symbol.toUpperCase()}';

  CsvImportResult importCsv(List<int> bytes, {required Exchange defaultExchange}) {
    final text = utf8.decode(bytes, allowMalformed: true).replaceFirst('\uFEFF', '');
    final rows = _parseCsv(text);
    if (rows.length < 2) throw const FormatException('CSV must include a header and at least one data row.');
    final headers = rows.first.map(_normal).toList();
    int col(List<String> aliases, {bool required = true}) {
      final i = headers.indexWhere(aliases.contains);
      if (i < 0 && required) throw FormatException('Missing CSV column: ${aliases.first}. See README for the required format.');
      return i;
    }
    final exCol = col(['exchange','market'], required: false);
    final symbolCol = col(['symbol','ticker','tradingsymbol','tckrsymb','securityid','sccode']);
    final nameCol = col(['name','company','scname','securityname','fininstrmnm'], required: false);
    final dateCol = col(['date','tradedate','tradingdate','traddt','bizdt']);
    final openCol = col(['open','openprice','opnpric']);
    final highCol = col(['high','highprice','hghpric']);
    final lowCol = col(['low','lowprice','lwpric']);
    final closeCol = col(['close','closingprice','closeprice','clspric']);
    final volumeCol = col(['volume','tradedvolume','ttltradgvol','ttltrdqty','ttltradqty','noofshrs','tradedquantity']);
    String cell(List<String> row, int i) => i < 0 || i >= row.length ? '' : row[i].trim();
    double number(String v, String field) {
      final parsed = double.tryParse(v.replaceAll(',', '').replaceAll('₹', '').trim());
      if (parsed == null || !parsed.isFinite) throw FormatException('Invalid $field value "$v".');
      return parsed;
    }
    DateTime parseDate(String raw) {
      final iso = DateTime.tryParse(raw);
      if (iso != null) return DateTime(iso.year, iso.month, iso.day);
      if (RegExp(r'^\d{8}$').hasMatch(raw)) return DateTime(int.parse(raw.substring(0,4)), int.parse(raw.substring(4,6)), int.parse(raw.substring(6,8)));
      final parts = raw.split(RegExp(r'[-/]'));
      if (parts.length == 3) {
        final a = int.tryParse(parts[0]), c = int.tryParse(parts[2]);
        final monthNames = {'jan':1,'feb':2,'mar':3,'apr':4,'may':5,'jun':6,'jul':7,'aug':8,'sep':9,'oct':10,'nov':11,'dec':12};
        final month = parts[1].toLowerCase();
        final b = int.tryParse(month) ?? (month.length >= 3 ? monthNames[month.substring(0,3)] : null);
        if (a != null && b != null && c != null) {
          if (parts[0].length == 4) return DateTime(a, b, c);
          return DateTime(c < 100 ? 2000 + c : c, b, a);
        }
      }
      throw FormatException('Invalid date "$raw". Use YYYY-MM-DD.');
    }
    final nextEquities = Map<String, Equity>.of(_equities);
    final nextCandles = {for (final e in _candles.entries) e.key: List<Candle>.of(e.value)};
    var accepted = 0;
    for (final row in rows.skip(1)) {
      if (row.every((v) => v.trim().isEmpty)) continue;
      try {
        final symbol = cell(row, symbolCol).toUpperCase();
        if (symbol.isEmpty) continue;
        final exchangeText = exCol < 0 ? defaultExchange.name : cell(row, exCol).toLowerCase();
        final exchange = exchangeText.startsWith('nse') ? Exchange.nse : exchangeText.startsWith('bse') ? Exchange.bse : (exCol < 0 ? defaultExchange : throw FormatException('Exchange must be NSE or BSE.'));
        final key = _key(exchange, symbol);
        final name = nameCol < 0 || cell(row, nameCol).isEmpty ? symbol : cell(row, nameCol);
        final date = parseDate(cell(row, dateCol));
        final candle = Candle(date, number(cell(row, openCol), 'open'), number(cell(row, highCol), 'high'), number(cell(row, lowCol), 'low'), number(cell(row, closeCol), 'close'), number(cell(row, volumeCol), 'volume').round());
        if (candle.low <= 0 || candle.high < candle.open || candle.high < candle.close || candle.low > candle.open || candle.low > candle.close || candle.volume < 0) {
          throw FormatException('Invalid price or volume for $symbol on ${cell(row, dateCol)}.');
        }
        nextEquities[key] = Equity(symbol, name, exchange);
        (nextCandles[key] ??= []).removeWhere((c) => c.date == date);
        nextCandles[key]!.add(candle);
        accepted++;
      } on FormatException { rethrow; } catch (_) { throw FormatException('Could not read CSV row ${rows.indexOf(row) + 1}.'); }
    }
    if (accepted == 0) throw const FormatException('No usable daily candle rows found.');
    for (final bars in nextCandles.values) { bars.sort((a,b) => a.date.compareTo(b.date)); }
    _equities..clear()..addAll(nextEquities);
    _candles..clear()..addAll(nextCandles);
    return CsvImportResult(rows: accepted, symbols: _equities.values.toList());
  }

  List<Equity> equities(Exchange exchange) => _equities.values.where((e) => e.exchange == exchange).toList()..sort((a,b)=>a.symbol.compareTo(b.symbol));
  int candleCount(Exchange exchange, String symbol) => _candles[_key(exchange, symbol)]?.length ?? 0;

  @override
  Future<List<Candle>> fetchDaily(Exchange exchange, String symbol, DateTime from, DateTime to) async =>
      (_candles[_key(exchange, symbol)] ?? const <Candle>[]).where((c) => !c.date.isBefore(from) && !c.date.isAfter(to)).toList();

  static String _normal(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');

  static List<List<String>> _parseCsv(String input) {
    final rows = <List<String>>[];
    var row = <String>[], field = StringBuffer(), quoted = false;
    for (var i=0; i<input.length; i++) {
      final c = input[i];
      if (quoted) {
        if (c == '"' && i+1 < input.length && input[i+1] == '"') { field.write('"'); i++; }
        else if (c == '"') quoted = false;
        else field.write(c);
      } else if (c == '"') { quoted = true; }
      else if (c == ',') { row.add(field.toString()); field = StringBuffer(); }
      else if (c == '\n' || c == '\r') {
        if (c == '\r' && i+1 < input.length && input[i+1] == '\n') i++;
        row.add(field.toString()); field = StringBuffer();
        if (row.any((v)=>v.trim().isNotEmpty)) rows.add(row);
        row = <String>[];
      } else { field.write(c); }
    }
    row.add(field.toString());
    if (row.any((v)=>v.trim().isNotEmpty)) rows.add(row);
    if (quoted) throw const FormatException('CSV has an unclosed quoted field.');
    return rows;
  }
}
