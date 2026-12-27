import 'dart:math';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:file_picker/file_picker.dart';
import 'package:workmanager/workmanager.dart';
import 'csv_market_data.dart';
import 'daily_feed.dart';
import 'demo_data.dart';
import 'feed_settings.dart';
import 'history.dart';
import 'market_data.dart';
import 'price_chart.dart';
import 'strategy.dart';

const bg=Color(0xff0b1421);
const panel=Color(0xff132235);
const border=Color(0xff293d51);
const accent=Color(0xff4de0b0);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Workmanager().initialize(dailyFeedDispatcher);
  runApp(const SwingWiseApp());
}

class SwingWiseApp extends StatelessWidget {
  const SwingWiseApp({super.key});
  @override Widget build(BuildContext context)=>MaterialApp(
    title:'SwingWise',debugShowCheckedModeBanner:false,
    theme:ThemeData(useMaterial3:true,brightness:Brightness.dark,scaffoldBackgroundColor:bg,
      colorScheme:ColorScheme.fromSeed(seedColor:accent,brightness:Brightness.dark),
      cardTheme:const CardThemeData(color:panel,margin:EdgeInsets.zero),
      inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:panel,
        border:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:const BorderSide(color:border)))),
    home:const Dashboard());
}

class StockView {
  StockView(this.signal,this.bars);
  final Signal signal;
  final List<Candle> bars;
  HistoryResult? history;
  String get key=>signal.equity.exchange.name+':'+signal.equity.symbol;
  double? get recentAverageR {
    final trades=history?.holdout;
    if(trades==null || trades.length<5) return null;
    return HistoricalSimulation.totalR(trades)/trades.length;
  }
}

enum DataMode { reference, sample, imported, connected }

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override State<Dashboard> createState()=>_DashboardState();
}

class _DashboardState extends State<Dashboard> with WidgetsBindingObserver {
  Exchange exchange=Exchange.nse;
  StrategyRules rules=const StrategyRules();
  final csv=CsvMarketDataProvider();
  final feed=DailyFeed();
  Map<Equity,List<Candle>> connected={};
  bool feedEnabled=false, syncing=false;
  String feedStatus='Daily data is not configured.';
  final samples=sampleSeries();
  Map<Equity,List<Candle>> reference={};
  Map<Equity,List<Candle>> imported={};
  List<StockView> views=[];
  final saved=<String>{};
  DataMode mode=DataMode.sample;
  bool get demo=>mode==DataMode.sample;
  Map<Equity,List<Candle>> get activeData=>mode==DataMode.reference ? reference :
    mode==DataMode.imported ? imported : mode==DataMode.connected ? connected : samples;
  bool savedOnly=false, setupsOnly=false, loading=false, ranking=false, ranked=false;
  String query='';
  final search=TextEditingController();

  @override void initState(){
    super.initState(); WidgetsBinding.instance.addObserver(this);
    _recompute(); _start();
  }
  Future<void> _start() async {
    await _loadReference();
    await _loadFeed(select:true);
    await _syncFeed();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed){_loadFeed();_syncFeed();}
  }
  @override void dispose(){
    WidgetsBinding.instance.removeObserver(this);search.dispose();super.dispose();
  }
  Future<void> _loadFeed({bool select=false}) async {
    try {
      final enabled=await feed.enabled();
      final snap=await feed.snapshot();
      if(!mounted) return;
      setState((){
        feedEnabled=enabled; connected=snap.series;
        feedStatus=enabled?snap.status:'Daily data is not configured.';
        if(select && enabled && connected.isNotEmpty){
          mode=DataMode.connected;
          if(!connected.keys.any((e)=>e.exchange==exchange)) exchange=connected.keys.first.exchange;
        }
        if(mode==DataMode.connected) _recompute();
      });
    } catch (_) {
      if(mounted) setState(()=>feedStatus='Could not read daily data settings.');
    }
  }
  Future<void> _syncFeed({bool manual=false}) async {
    if(syncing) return;
    try {
      if(!await feed.enabled() || !mounted || syncing) return;
      setState(()=>syncing=true);
      await feed.sync(manual:manual);
      await _loadFeed(select:true);
    } catch (_) {
      if(mounted) setState(()=>feedStatus='Daily update failed. Check your connection and settings.');
    } finally {
      if(mounted) setState(()=>syncing=false);
    }
  }
  Future<void> _feedSettings() async {
    final list=await feed.symbols();
    if(!mounted) return;
    final config=await showDialog<FeedConfig>(context:context,
      builder:(context)=>FeedSettings(list:list,configured:feedEnabled));
    if(config==null || !mounted) return;
    try {
      await feed.configure(config.key,config.list);
      await _syncFeed(manual:true);
    } catch(e){
      _notify(e is FormatException?e.message:'Could not schedule daily updates.');
      await _loadFeed();
    }
  }
  Future<void> _disableFeed() async {
    try {
      await feed.disable();
      if(!mounted) return;
      setState((){if(mode==DataMode.connected){mode=DataMode.reference;exchange=Exchange.nse;_recompute();}});
      await _loadFeed();
    } catch (_) {_notify('Could not turn off daily updates.');}
  }
  Future<void> _loadReference() async {
    try {
      final contents=await rootBundle.loadString('assets/reliance_history_raw.csv');
      final provider=CsvMarketDataProvider();
      provider.importCsv(utf8.encode(contents),defaultExchange:Exchange.nse);
      final bars=await provider.fetchDaily(Exchange.nse,'RELIANCE',DateTime(1900),DateTime.now());
      if(!mounted || bars.length<55) return;
      setState((){
        reference={const Equity('RELIANCE','Reliance Industries Limited',Exchange.nse):bars};
        if(mode==DataMode.sample) mode=DataMode.reference;
        _recompute();
      });
    } catch (_) {
      // Keep the clearly labelled fictional preview available if the asset fails.
    }
  }
  void _recompute(){
    final data=activeData;
    final result=<StockView>[];
    for(final item in data.entries){
      if(item.key.exchange!=exchange || item.value.length<55) continue;
      final bars=item.value;
      final window=bars.sublist(max(0,bars.length-120));
      result.add(StockView(SignalEngine.analyze(item.key,window,rules),bars));
    }
    result.sort((a,b){
      if(a.signal.passed!=b.signal.passed) return a.signal.passed ? -1 : 1;
      return b.signal.relativeVolume.compareTo(a.signal.relativeVolume);
    });
    views=result; ranked=false;
  }
  Future<void> _rankHistory() async {
    final current=views;
    if(!current.any((v)=>v.signal.passed)){
      _notify('No confirmed setups to rank for this exchange.'); return;
    }
    setState(()=>ranking=true);
    for(var i=0;i<current.length;i++){
      if(!mounted || !identical(current,views)) break;
      final v=current[i];
      if(v.signal.passed) v.history=HistoricalSimulation.run(v.signal.equity,v.bars,rules);
      if(i%5==0) await Future<void>.delayed(Duration.zero);
    }
    if(!mounted) return;
    setState((){
      ranking=false;
      if(!identical(current,views)) return;
      views.sort((a,b){
        if(a.signal.passed!=b.signal.passed) return a.signal.passed ? -1 : 1;
        final ar=a.recentAverageR, br=b.recentAverageR;
        if(ar==null && br!=null) return 1;
        if(ar!=null && br==null) return -1;
        return (br ?? 0).compareTo(ar ?? 0);
      });
      ranked=true;
    });
  }
  void _notify(String message){
    if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));
  }
  Future<void> _import() async {
    try {
      final picked=await FilePicker.platform.pickFiles(type:FileType.custom,
        allowedExtensions:['csv'],allowMultiple:false,withData:true);
      if(picked==null) return;
      final bytes=picked.files.single.bytes;
      if(bytes==null){_notify('Unable to read this file.');return;}
      if(!mounted) return;
      setState(()=>loading=true);
      final result=csv.importCsv(bytes,defaultExchange:exchange);
      final data=<Equity,List<Candle>>{};
      for(final ex in Exchange.values){
        for(final e in csv.equities(ex)){
          data[e]=await csv.fetchDaily(ex,e.symbol,DateTime(1900),DateTime.now());
        }
      }
      if(!mounted) return;
      setState((){
        imported=data; mode=DataMode.imported; loading=false;
        if(!data.keys.any((e)=>e.exchange==exchange)) exchange=result.symbols.first.exchange;
        _recompute();
      });
      _notify('Imported '+result.rows.toString()+' daily rows.');
    } catch(e){
      if(mounted) setState(()=>loading=false);
      _notify('Import failed. '+e.toString());
    }
  }
  void _mode(DataMode next){
    setState((){
      mode=next;
      final data=activeData;
      if(!data.keys.any((e)=>e.exchange==exchange)) exchange=Exchange.nse;
      if(!data.keys.any((e)=>e.exchange==exchange) && data.isNotEmpty) exchange=data.keys.first.exchange;
      savedOnly=false; _recompute();
    });
  }
  Future<void> _rules() async {
    final next=await showModalBottomSheet<StrategyRules>(context:context,isScrollControlled:true,
      showDragHandle:true,builder:(context)=>RulesSheet(initial:rules));
    if(next!=null && mounted) setState((){rules=next;_recompute();});
  }
  void _details(StockView view){
    showModalBottomSheet<void>(context:context,isScrollControlled:true,showDragHandle:true,
      builder:(context)=>StockDetails(view:view,rules:rules,demo:demo));
  }
  @override Widget build(BuildContext context){
    final passed=views.where((v)=>v.signal.passed).length;
    final visible=views.where((v)=>
      (!savedOnly || saved.contains(v.key)) && (!setupsOnly || v.signal.passed) &&
      (v.signal.equity.symbol+' '+v.signal.equity.name).toLowerCase().contains(query.toLowerCase().trim())).toList();
    return Scaffold(
      appBar:AppBar(backgroundColor:bg,title:const Row(children:[
        _BrandMark(),SizedBox(width:10),Text('SwingWise',style:TextStyle(fontWeight:FontWeight.w800,letterSpacing:-.6))]),
        actions:[PopupMenuButton<DataMode>(tooltip:'Data source',onSelected:_mode,itemBuilder:(context)=>[
          if(connected.isNotEmpty) const PopupMenuItem(value:DataMode.connected,child:Text('Daily data')),
          if(reference.isNotEmpty) const PopupMenuItem(value:DataMode.reference,child:Text('Reliance historical example')),
          const PopupMenuItem(value:DataMode.sample,child:Text('Explore fictional sample data')),
          if(imported.isNotEmpty) const PopupMenuItem(value:DataMode.imported,child:Text('Show imported data')),
        ]),IconButton(tooltip:'Import CSV',onPressed:_import,icon:const Icon(Icons.file_upload_outlined))]),
      body:SafeArea(child:ListView(padding:const EdgeInsets.fromLTRB(18,8,18,24),children:[
        Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(
          gradient:const LinearGradient(colors:[Color(0xff173e4c),Color(0xff17263b)],begin:Alignment.topLeft,end:Alignment.bottomRight),
          borderRadius:BorderRadius.circular(22),border:Border.all(color:const Color(0xff285568))),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(children:[const Icon(Icons.radar,color:accent,size:18),const SizedBox(width:7),
              Text(demo?'FICTIONAL SAMPLE':mode==DataMode.reference?'HISTORICAL EXAMPLE':
                mode==DataMode.connected?'DAILY DATA':'CSV WORKSPACE',style:const TextStyle(color:accent,fontSize:11,fontWeight:FontWeight.w800,letterSpacing:1.3))]),
            const SizedBox(height:12),
            Text(savedOnly?'Saved stocks':'Market radar',style:const TextStyle(fontSize:30,fontWeight:FontWeight.w800,letterSpacing:-1)),
            const SizedBox(height:5),
            Text(demo?'Explore with fictional prices. Import your own CSV for real history.':mode==DataMode.reference?
              'Reliance historical candles · MarketScreen archive · Not live prices.':
              mode==DataMode.connected?'End-of-day prices · DalalOS · Not live quotes.':'Explore setups from your imported daily candles.',
              style:const TextStyle(color:Colors.white70,height:1.4,fontSize:13)),
            const SizedBox(height:16),
            Row(children:[_HeroStat(value:views.length.toString(),label:'Scanned'),
              const SizedBox(width:12),_HeroStat(value:passed.toString(),label:'Setups'),
              const SizedBox(width:12),_HeroStat(value:saved.length.toString(),label:'Saved')]),
            const SizedBox(height:16),
            FilledButton.icon(onPressed:syncing?null:_feedSettings,icon:const Icon(Icons.cloud_sync_outlined),
              label:Text(feedEnabled?'Daily data settings':'Set up automatic daily prices')),
            if(feedEnabled) ...[
              const SizedBox(height:8),
              Text(feedStatus,style:const TextStyle(color:Colors.white70,fontSize:12)),
              Wrap(children:[
                TextButton(onPressed:syncing?null:()=>_syncFeed(manual:true),child:Text(syncing?'Updating…':'Refresh now')),
                if(connected.isNotEmpty) TextButton(onPressed:()=>_mode(DataMode.connected),child:const Text('Show daily data')),
                TextButton(onPressed:syncing?null:_disableFeed,child:const Text('Turn off')),
              ])
            ],
            TextButton.icon(onPressed:loading?null:_import,icon:const Icon(Icons.upload_file),label:const Text('Import CSV instead'))
          ])),
        const SizedBox(height:22),
        Row(children:[const Expanded(child:Text('Stock explorer',style:TextStyle(fontSize:21,fontWeight:FontWeight.w800))),
          SegmentedButton<Exchange>(showSelectedIcon:false,segments:const [
            ButtonSegment(value:Exchange.nse,label:Text('NSE')),ButtonSegment(value:Exchange.bse,label:Text('BSE'))],
            selected:{exchange},onSelectionChanged:(s)=>setState((){exchange=s.first;_recompute();}))]),
        const SizedBox(height:12),
        TextField(controller:search,onChanged:(v)=>setState(()=>query=v),decoration:const InputDecoration(
          hintText:'Search symbol or company',prefixIcon:Icon(Icons.search),isDense:true)),
        const SizedBox(height:10),
        Wrap(spacing:8,children:[
          FilterChip(label:const Text('Setups only'),selected:setupsOnly,onSelected:(v)=>setState(()=>setupsOnly=v)),
          ActionChip(avatar:const Icon(Icons.tune,size:17),label:const Text('Strategy rules'),onPressed:_rules),
          ActionChip(avatar:const Icon(Icons.bar_chart,size:17),label:Text(ranked?'Ranked by history':'Rank by history'),
            onPressed:ranking?null:_rankHistory),
        ]),
        if(ranking) const LinearProgressIndicator(),
        if(ranked) const Padding(padding:EdgeInsets.only(top:8),child:Text(
          'Ranked by average net R in the last 30% of dates. At least 5 closed trades required for a score. This ranking is exploratory.',
          style:TextStyle(color:Colors.white60,fontSize:11,height:1.4))),
        const SizedBox(height:14),
        if(loading) const Center(child:CircularProgressIndicator())
        else if(visible.isEmpty) Container(padding:const EdgeInsets.all(22),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(16)),
          child:Text(savedOnly?'Save a stock using its bookmark button.':
            views.isEmpty?'No stocks with 55 daily candles for this exchange. Import more history or switch exchange.':
            'No stocks match this filter. Try showing all stocks.',style:const TextStyle(color:Colors.white70,height:1.5)))
        else ...visible.map((v)=>Padding(padding:const EdgeInsets.only(bottom:12),child:StockCard(
          view:v,saved:saved.contains(v.key),onOpen:()=>_details(v),
          onSave:()=>setState((){if(!saved.remove(v.key)) saved.add(v.key);})))),
        const SizedBox(height:8),
        const Text('Research only. Signals are not guaranteed or personalized financial advice. CSV prices may be delayed or incomplete. Trading can result in loss.',
          style:TextStyle(color:Colors.white54,fontSize:12,height:1.5))
      ])),
      bottomNavigationBar:NavigationBar(backgroundColor:panel,selectedIndex:savedOnly?1:0,
        onDestinationSelected:(i){if(i==2){_rules();} else {setState(()=>savedOnly=i==1);}},
        destinations:const [NavigationDestination(icon:Icon(Icons.radar),label:'Discover'),
          NavigationDestination(icon:Icon(Icons.bookmark_outline),selectedIcon:Icon(Icons.bookmark),label:'Saved'),
          NavigationDestination(icon:Icon(Icons.tune),label:'Rules')]));
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();
  @override Widget build(BuildContext context)=>Container(width:34,height:34,
    decoration:BoxDecoration(color:accent.withOpacity(.14),borderRadius:BorderRadius.circular(10)),
    child:const Icon(Icons.show_chart,color:accent));
}
class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.value,required this.label});
  final String value,label;
  @override Widget build(BuildContext context)=>Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(value,style:const TextStyle(fontSize:22,fontWeight:FontWeight.w800)),
    Text(label,style:const TextStyle(color:Colors.white60,fontSize:12))]));
}

class StockCard extends StatelessWidget {
  const StockCard({super.key,required this.view,required this.saved,required this.onOpen,required this.onSave});
  final StockView view;
  final bool saved;
  final VoidCallback onOpen,onSave;
  @override Widget build(BuildContext context){
    final s=view.signal;
    final change=view.bars.length>21 ? (s.price/view.bars[view.bars.length-21].close-1)*100 : 0.0;
    final tone=change>=0?accent:stopColor;
    return Material(color:panel,borderRadius:BorderRadius.circular(18),clipBehavior:Clip.antiAlias,
      child:InkWell(onTap:onOpen,child:Container(padding:const EdgeInsets.all(16),
        decoration:BoxDecoration(borderRadius:BorderRadius.circular(18),border:Border.all(color:border)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(s.equity.symbol,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800)),
            Text(s.equity.name,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white60,fontSize:12))])),
            IconButton(tooltip:saved?'Remove from saved':'Save stock',onPressed:onSave,
              icon:Icon(saved?Icons.bookmark:Icons.bookmark_border,color:saved?accent:Colors.white54))]),
          const SizedBox(height:8),
          Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(priceText(s.price),style:const TextStyle(fontSize:22,fontWeight:FontWeight.w800)),
            Text((change>=0?'+':'')+change.toStringAsFixed(1)+'% · 20 sessions',
              style:TextStyle(color:tone,fontSize:11,fontWeight:FontWeight.w600))])),
            SizedBox(width:105,height:42,child:CustomPaint(painter:_Spark(view.bars,tone)))]),
          const SizedBox(height:12),
          Row(children:[Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:5),
            decoration:BoxDecoration(color:(s.passed?accent:supplyColor).withOpacity(.12),borderRadius:BorderRadius.circular(8)),
            child:Text(s.passed?s.setup:'Setup incomplete',style:TextStyle(color:s.passed?accent:supplyColor,fontSize:11,fontWeight:FontWeight.w700))),
            const Spacer(),const Icon(Icons.chevron_right,color:Colors.white54,size:18)]),
          const SizedBox(height:8),
          Text('Close '+dateText(s.date)+'  ·  RSI '+s.rsi.toStringAsFixed(0)+'  ·  Vol '+s.relativeVolume.toStringAsFixed(1)+'×',
            style:const TextStyle(color:Colors.white54,fontSize:11)),
          if(view.history!=null) Padding(padding:const EdgeInsets.only(top:6),child:Text(
            view.recentAverageR==null?'History · Fewer than 5 recent closed trades':
              'Recent history · '+view.recentAverageR!.toStringAsFixed(2)+'R per trade',
            style:const TextStyle(color:accent,fontSize:11)))
        ]))));
  }
}

class _Spark extends CustomPainter {
  const _Spark(this.bars,this.color);
  final List<Candle> bars;
  final Color color;
  @override void paint(Canvas c,Size s){
    final vals=bars.sublist(max(0,bars.length-20)).map((b)=>b.close).toList();
    if(vals.length<2) return;
    final lo=vals.reduce(min), hi=vals.reduce(max), range=max(hi-lo,.01);
    final path=Path();
    for(var i=0;i<vals.length;i++){
      final x=i*s.width/(vals.length-1),y=s.height-3-(vals[i]-lo)/range*(s.height-6);
      if(i==0){path.moveTo(x,y);}else{path.lineTo(x,y);}
    }
    c.drawPath(path,Paint()..color=color..strokeWidth=2..style=PaintingStyle.stroke);
  }
  @override bool shouldRepaint(covariant _Spark oldDelegate)=>true;
}

class StockDetails extends StatefulWidget {
  const StockDetails({super.key,required this.view,required this.rules,required this.demo});
  final StockView view;
  final StrategyRules rules;
  final bool demo;
  @override State<StockDetails> createState()=>_StockDetailsState();
}
class _StockDetailsState extends State<StockDetails> {
  late HistoryResult? history=widget.view.history;
  @override Widget build(BuildContext context){
    final s=widget.view.signal;
    return FractionallySizedBox(heightFactor:.94,child:ListView(padding:const EdgeInsets.fromLTRB(20,4,20,28),children:[
      Text(s.equity.symbol,style:const TextStyle(fontSize:27,fontWeight:FontWeight.w800)),
      Text(s.equity.name+' · '+s.equity.exchange.name.toUpperCase()+(widget.demo?' · Fictional sample':''),
        style:const TextStyle(color:Colors.white60)),
      const SizedBox(height:16),
      Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(16)),
        child:PriceChart(bars:widget.view.bars,signal:s)),
      const SizedBox(height:18),
      Text(s.passed?s.setup:'Setup incomplete',style:TextStyle(fontSize:19,fontWeight:FontWeight.w800,color:s.passed?accent:supplyColor)),
      const SizedBox(height:8),
      ...s.checks.map((c)=>Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(
        crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(c.passed?Icons.check_circle_outline:Icons.info_outline,
          size:18,color:c.passed?accent:supplyColor),const SizedBox(width:9),Expanded(child:Text(c.description,
            style:const TextStyle(color:Colors.white70,fontSize:13)))]))),
      const SizedBox(height:12),
      Text('Indicative risk per share '+priceText(s.entry-s.stop)+' · Risk budget '+widget.rules.riskPct.toStringAsFixed(1)+'% of capital',
        style:const TextStyle(color:Colors.white60,fontSize:12)),
      const SizedBox(height:16),
      OutlinedButton.icon(onPressed:()=>setState(()=>history=HistoricalSimulation.run(s.equity,widget.view.bars,widget.rules)),
        icon:const Icon(Icons.history),label:const Text('Evaluate historical setups')),
      if(history!=null) ...[
        const SizedBox(height:12),_HistoryPanel(result:history!),
      ],
      const SizedBox(height:12),
      const Text('Levels are hypothetical until a next-session trigger fills. Gaps can change risk. Historical results do not guarantee future returns.',
        style:TextStyle(color:Colors.white54,fontSize:12,height:1.5))
    ]));
  }
}
class _HistoryPanel extends StatelessWidget {
  const _HistoryPanel({required this.result});
  final HistoryResult result;
  @override Widget build(BuildContext context){
    final trades=result.trades, hold=result.holdout;
    return Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Historical simulation',style:TextStyle(fontSize:17,fontWeight:FontWeight.w800)),
        const SizedBox(height:8),
        Text(trades.length.toString()+' closed trades · '+HistoricalSimulation.winRate(trades).toStringAsFixed(1)+'% wins'),
        Text('Net '+HistoricalSimulation.totalR(trades).toStringAsFixed(2)+'R · Max drawdown '+HistoricalSimulation.drawdownR(trades).toStringAsFixed(2)+'R'),
        Text('Last 30% of dates '+hold.length.toString()+' trades · '+HistoricalSimulation.totalR(hold).toStringAsFixed(2)+'R'),
        const SizedBox(height:8),
        const Text('Next-session trigger, first target exit, 20-session time limit. Assumes 10 bps fees and 5 bps slippage per side. Stop takes priority if both levels touch. Open trades are excluded. R is initial risk per share. Small samples are unreliable.',
          style:TextStyle(color:Colors.white60,fontSize:11,height:1.45))
      ]));
  }
}

class RulesSheet extends StatefulWidget {
  const RulesSheet({super.key,required this.initial});
  final StrategyRules initial;
  @override State<RulesSheet> createState()=>_RulesSheetState();
}
class _RulesSheetState extends State<RulesSheet> {
  late StrategyRules r=widget.initial;
  Widget slider(String title,double value,double minValue,double maxValue,int divisions,ValueChanged<double> change)=>
    Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(title,style:const TextStyle(fontWeight:FontWeight.w600)),
      Slider(value:value,min:minValue,max:maxValue,divisions:divisions,onChanged:(v)=>setState(()=>change(v)))]);
  @override Widget build(BuildContext context)=>SafeArea(child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(22,4,22,22),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Strategy rules',style:TextStyle(fontSize:24,fontWeight:FontWeight.w800)),
      const Text('Tune the daily setup and recalculate signals.',style:TextStyle(color:Colors.white60)),
      const SizedBox(height:16),
      slider('Entry buffer · '+r.entryBufferPct.toStringAsFixed(1)+'%',r.entryBufferPct,0,2,20,(v)=>r=r.copyWith(entryBufferPct:v)),
      slider('Stop distance · '+r.atrMultiple.toStringAsFixed(1)+'× ATR',r.atrMultiple,.5,3,25,(v)=>r=r.copyWith(atrMultiple:v)),
      slider('Target 1 · '+r.targetR.toStringAsFixed(1)+'R',r.targetR,2,4,20,(v)=>r=r.copyWith(targetR:v,secondTargetR:max(v+1,r.secondTargetR))),
      slider('Target 2 · '+r.secondTargetR.toStringAsFixed(1)+'R',r.secondTargetR,3,6,30,(v)=>r=r.copyWith(secondTargetR:max(v,r.targetR+.1))),
      slider('Relative volume · '+r.minRelativeVolume.toStringAsFixed(1)+'×',r.minRelativeVolume,1,3,20,(v)=>r=r.copyWith(minRelativeVolume:v)),
      slider('Risk budget · '+r.riskPct.toStringAsFixed(1)+'%',r.riskPct,.25,2,35,(v)=>r=r.copyWith(riskPct:v)),
      const SizedBox(height:10),FilledButton(onPressed:()=>Navigator.pop(context,r),child:const Text('Apply rules'))
    ])));
}
