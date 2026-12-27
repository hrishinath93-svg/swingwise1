import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import 'market_data.dart';

const _keyName='daily_feed_key', _listName='daily_feed_symbols';
const _cacheName='daily_feed_cache', _dayName='daily_feed_sync_day';
const _statusName='daily_feed_status', _task='swingwise_daily_prices';
const defaultFeedList='NSE:RELIANCE\nNSE:TCS';
const _secure=FlutterSecureStorage();

class FeedSymbol {
  const FeedSymbol(this.exchange,this.symbol);
  final Exchange exchange;
  final String symbol;
  String get id=>exchange.name.toUpperCase()+':'+symbol;
}

List<FeedSymbol> parseFeedList(String input){
  final result=<FeedSymbol>[];
  final seen=<String>{};
  for(final line in input.split(RegExp(r'[\n,]+'))){
    if(line.trim().isEmpty) continue;
    final parts=line.trim().toUpperCase().split(':');
    if(parts.length!=2 || !['NSE','BSE'].contains(parts[0]) ||
      !RegExp(r'^[A-Z0-9&._-]+$').hasMatch(parts[1]) ||
      (parts[0]=='BSE' && !RegExp(r'^\d{6}$').hasMatch(parts[1]))) {
      throw const FormatException('Use NSE:RELIANCE or BSE:500325, one per line.');
    }
    if(seen.add(parts.join(':'))) {
      result.add(FeedSymbol(parts[0]=='NSE'?Exchange.nse:Exchange.bse,parts[1]));
    }
  }
  if(result.isEmpty || result.length>25) throw const FormatException('Enter 1 to 25 stocks.');
  return result;
}

DateTime _indiaNow()=>DateTime.now().toUtc().add(const Duration(hours:5,minutes:30));
String _day(DateTime d)=>d.toIso8601String().substring(0,10);

class FeedSnapshot {
  const FeedSnapshot(this.series,this.status);
  final Map<Equity,List<Candle>> series;
  final String status;
}

class DailyFeed {
  final prefs=SharedPreferencesAsync();
  Future<String?> key()=>_secure.read(key:_keyName);
  Future<String> symbols() async=>await prefs.getString(_listName) ?? defaultFeedList;
  Future<bool> enabled() async=>(await key())?.isNotEmpty ?? false;

  Future<void> configure(String apiKey,String list) async {
    parseFeedList(list);
    final existing=await key();
    final resolved=apiKey.trim().isEmpty ? existing : apiKey.trim();
    if(resolved==null || resolved.isEmpty) throw const FormatException('Enter your DalalOS API key.');
    await _secure.write(key:_keyName,value:resolved);
    await prefs.setString(_listName,list.trim());
    await prefs.remove(_dayName);
    final now=_indiaNow();
    var next=DateTime.utc(now.year,now.month,now.day,19);
    if(!next.isAfter(now)) next=next.add(const Duration(days:1));
    await Workmanager().cancelByUniqueName(_task);
    await Workmanager().registerPeriodicTask(_task,_task,
      frequency:const Duration(hours:24),initialDelay:next.difference(now),
      constraints:Constraints(networkType:NetworkType.connected));
  }

  Future<void> disable() async {
    await Workmanager().cancelByUniqueName(_task);
    await _secure.delete(key:_keyName);
    await prefs.remove(_dayName);
    await prefs.remove(_cacheName);
    await prefs.remove(_statusName);
  }

  Future<FeedSnapshot> snapshot() async {
    final raw=await prefs.getString(_cacheName);
    final status=await prefs.getString(_statusName) ?? 'No daily prices downloaded yet.';
    final series=<Equity,List<Candle>>{};
    if(raw!=null){
      final data=jsonDecode(raw) as Map<String,dynamic>;
      for(final entry in data.entries){
        final symbol=parseFeedList(entry.key).single;
        final item=entry.value as Map<String,dynamic>;
        final bars=(item['bars'] as List).map((row)=>Candle(
          DateTime.parse(row[0] as String),(row[1] as num).toDouble(),
          (row[2] as num).toDouble(),(row[3] as num).toDouble(),
          (row[4] as num).toDouble(),(row[5] as num).round())).toList();
        series[Equity(symbol.symbol,item['name'] as String,symbol.exchange)]=bars;
      }
    }
    return FeedSnapshot(series,status);
  }

  /// Automatic attempts occur at most once per weekday after 19:00 IST.
  Future<void> sync({bool manual=false}) async {
    final token=await key();
    if(token==null || token.isEmpty) return;
    final now=_indiaNow(), today=_day(now);
    if(!manual && (now.weekday>5 || now.hour<19 || await prefs.getString(_dayName)==today)) return;
    final list=parseFeedList(await symbols());
    if(now.hour>=19) await prefs.setString(_dayName,today);
    final old=await prefs.getString(_cacheName);
    final cache=old==null ? <String,dynamic>{} : Map<String,dynamic>.from(jsonDecode(old) as Map);
    final allowed=list.map((s)=>s.id).toSet();
    cache.removeWhere((k,v)=>!allowed.contains(k));
    final errors=<String>[];
    var updated=0;
    for(var i=0;i<list.length;i++){
      final symbol=list[i];
      if(i>0) await Future<void>.delayed(const Duration(seconds:8));
      try {
        cache[symbol.id]=await _fetch(symbol,token);
        updated++;
      } catch(e) {
        errors.add(symbol.id+' · '+(e is FormatException ? e.message : 'Data request failed.'));
        if(e is FeedAccessException) break;
      }
    }
    await prefs.setString(_cacheName,jsonEncode(cache));
    await prefs.setString(_statusName,updated.toString()+'/'+list.length.toString()+
      ' stocks refreshed · '+today+(errors.isEmpty?'':' · '+errors.first));
  }

  Future<Map<String,dynamic>> _fetch(FeedSymbol symbol,String token) async {
    final client=HttpClient()..connectionTimeout=const Duration(seconds:20);
    try {
      final uri=Uri.https('mcp.dalalos.in','/v1/stocks/'+symbol.symbol+'/price-history',
        {'days':'420','interval':'daily','adjusted':'true'});
      final req=await client.getUrl(uri);
      req.headers.set(HttpHeaders.authorizationHeader,'Bearer '+token);
      final response=await req.close().timeout(const Duration(seconds:40));
      final body=await utf8.decoder.bind(response).join().timeout(const Duration(seconds:40));
      if([401,402,403,429].contains(response.statusCode)) {
        throw FeedAccessException('API key, credits or rate limit rejected the request ('+response.statusCode.toString()+').');
      }
      if(response.statusCode!=200) throw FormatException('Provider returned HTTP '+response.statusCode.toString()+'.');
      final json=jsonDecode(body) as Map<String,dynamic>;
      if(json['status']!='success' || json['data'] is! Map) {
        throw const FormatException('Provider returned no price history.');
      }
      if(json['redirect_notice']!=null) throw const FormatException('Symbol was redirected. Check the current symbol.');
      final source=(json['source'] ?? '').toString().toLowerCase();
      final expected=symbol.exchange==Exchange.nse?'nse':'bse';
      if(!source.contains(expected)) throw FormatException('Provider returned '+source+' instead of '+expected+' prices.');
      final data=json['data'] as Map<String,dynamic>;
      final rows=data['bars'];
      if(rows is! List) throw const FormatException('No daily candles returned.');
      final byDate=<String,List<dynamic>>{};
      for(final row in rows){
        if(row is! Map) continue;
        final date=DateTime.tryParse((row['date'] ?? '').toString());
        final o=row['open'], h=row['high'], l=row['low'], c=row['close'], v=row['volume'];
        if(date==null || o is! num || h is! num || l is! num || c is! num || v is! num ||
          l<=0 || h<o || h<c || l>o || l>c || v<0) continue;
        byDate[_day(date)]=[_day(date),o,h,l,c,v];
      }
      final bars=byDate.values.toList()..sort((a,b)=>(a[0] as String).compareTo(b[0] as String));
      if(bars.length<55) throw const FormatException('Fewer than 55 valid daily candles.');
      return {'name':(data['name'] ?? symbol.symbol).toString(),'bars':bars,'source':source};
    } finally {
      client.close(force:true);
    }
  }
}

class FeedAccessException extends FormatException {
  const FeedAccessException(super.message);
}

@pragma('vm:entry-point')
void dailyFeedDispatcher(){
  Workmanager().executeTask((task,inputData) async {
    if(task!=_task) return true;
    try { await DailyFeed().sync(); } catch (_) { return false; }
    return true;
  });
}
