import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'csv_market_data.dart';
import 'market_data.dart';
import 'strategy.dart';

void main() => runApp(const SwingWiseApp());

class SwingWiseApp extends StatelessWidget {
  const SwingWiseApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'SwingWise', debugShowCheckedModeBanner: false,
    theme: ThemeData(useMaterial3: true, brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xff0b1117), colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff35d6a0), brightness: Brightness.dark),
      cardTheme: const CardThemeData(color: Color(0xff131d25), margin: EdgeInsets.zero)),
    home: const Dashboard());
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  var exchange = Exchange.nse;
  StrategyRules rules = const StrategyRules();
  final csvProvider = CsvMarketDataProvider();
  late Future<List<Signal>> signals;

  @override void initState() { super.initState(); signals = _load(); }
  Future<List<Signal>> _load() async {
    final out = <Signal>[];
    for (final e in csvProvider.equities(exchange)) {
      final candles = await csvProvider.fetchDaily(exchange, e.symbol, DateTime.now().subtract(const Duration(days: 3650)), DateTime.now());
      if (candles.length >= 55) out.add(SignalEngine.analyze(e, candles, rules));
    }
    out.sort((a,b) => (b.passed ? 1 : 0).compareTo(a.passed ? 1 : 0));
    return out;
  }
  void _refresh() => setState(() => signals = _load());
  Future<void> _importCsv() async {
    final picked = await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['csv'],allowMultiple:false,withData:true);
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final bytes = file.bytes;
    if (bytes == null) { _message('Could not read that CSV file. Try choosing it again.'); return; }
    try {
      final result = csvProvider.importCsv(bytes, defaultExchange:exchange);
      setState(() => signals = _load());
      _message('Imported ${result.rows} daily rows for ${result.symbols.length} symbols. CSV data stays on this device for this session.');
    } on FormatException catch (e) { _message('CSV import failed: ${e.message}'); }
  }
  void _message(String value) { if (!mounted) return; ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(value))); }
  String rupee(double v) => '₹${v.toStringAsFixed(2)}';

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Row(children:[Icon(Icons.show_chart, color: Color(0xff35d6a0)), SizedBox(width:9), Text('SwingWise',style:TextStyle(fontWeight:FontWeight.w800))]),
      actions:[IconButton(tooltip:'Import CSV',onPressed:_importCsv, icon:const Icon(Icons.file_upload_outlined)),IconButton(onPressed:_refresh, icon:const Icon(Icons.refresh))]),
    body: SafeArea(child: RefreshIndicator(onRefresh:() async => _refresh(), child: ListView(padding:const EdgeInsets.fromLTRB(18,8,18,32), children:[
      Container(padding:const EdgeInsets.all(16), decoration:BoxDecoration(color:const Color(0xff322718),borderRadius:BorderRadius.circular(14),border:Border.all(color:const Color(0xff79551e))),
        child:const Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(Icons.info_outline,color:Color(0xffffc363)),SizedBox(width:12),Expanded(child:Text('CSV DATA · Import daily OHLCV history to scan it. Prices are only as current as the file you import; no live feed is connected.',style:TextStyle(color:Color(0xffffd898,height:1.4,fontSize:13))))])),
      const SizedBox(height:22),
      const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Swing watchlist',style:TextStyle(fontSize:24,fontWeight:FontWeight.w800)),SizedBox(height:3),Text('Daily timeframe · NSE & BSE',style:TextStyle(color:Colors.white60))]),
      const SizedBox(height:12),
      Align(alignment:Alignment.centerLeft,child:SegmentedButton<Exchange>(showSelectedIcon:false,segments:const[ButtonSegment(value:Exchange.nse,label:Text('NSE')),ButtonSegment(value:Exchange.bse,label:Text('BSE'))],selected:{exchange},onSelectionChanged:(s){setState(()=>exchange=s.first);_refresh();})),
      const SizedBox(height:18),
      Row(children:[_Metric(title:'MIN REWARD/RISK',value:'1 : ${rules.targetR.toStringAsFixed(0)}'),const SizedBox(width:10),_Metric(title:'RISK BUDGET',value:'${rules.riskPct.toStringAsFixed(1)}% / trade')]),
      const SizedBox(height:20),
      const Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text('Stock candidates',style:TextStyle(fontSize:18,fontWeight:FontWeight.w700)),Text('Rules-based · Explainable',style:TextStyle(color:Colors.white54,fontSize:12))]),
      const SizedBox(height:10),
      FutureBuilder<List<Signal>>(future:signals,builder:(context,snap){
        if(snap.connectionState==ConnectionState.waiting)return const Padding(padding:EdgeInsets.all(32),child:Center(child:CircularProgressIndicator()));
        if(snap.hasError)return Text('Unable to analyze these bars: ${snap.error}');
        if(snap.data!.isEmpty)return const Padding(padding:EdgeInsets.all(18),child:Text('No analyzable stocks yet. Import a CSV with at least 55 daily rows per stock. Use the upload icon above.'));
        return Column(children:snap.data!.map(_signalCard).toList());
      }),
      const SizedBox(height:20),
      const Text('How the screen works',style:TextStyle(fontSize:18,fontWeight:FontWeight.w700)),
      const SizedBox(height:10),
      const _MethodRow(icon:Icons.layers_outlined,title:'Demand and supply zones',detail:'Finds recent swing lows as a provisional demand area; zone rules should be calibrated and validated on adjusted historical bars.'),
      const _MethodRow(icon:Icons.trending_up,title:'Trend and momentum',detail:'EMA 20 above EMA 50, RSI between 50 and 70, and relative volume above the configured threshold.'),
      const _MethodRow(icon:Icons.tune,title:'Entry, stop and targets',detail:'Entry trigger is above price/zone; stop uses zone low or ATR. Targets are set at 2R and 3R.'),
      const SizedBox(height:14),
      const Text('Signals are not guaranteed and are not personalized financial advice. They are research candidates, not instructions to buy or sell. Verify prices, liquidity, corporate actions and risks independently. Trading may result in loss. This app does not place orders.',style:TextStyle(color:Colors.white54,fontSize:12,height:1.5)),
    ]))),
    bottomNavigationBar:NavigationBar(selectedIndex:0,destinations:const[NavigationDestination(icon:Icon(Icons.radar),label:'Screen'),NavigationDestination(icon:Icon(Icons.bookmark_outline),label:'Watchlist'),NavigationDestination(icon:Icon(Icons.settings_outlined),label:'Rules')],onDestinationSelected:(i){if(i==2) _showRules();}));

  Widget _signalCard(Signal s) => Padding(padding:const EdgeInsets.only(top:10),child:Card(child:ExpansionTile(
    tilePadding:const EdgeInsets.symmetric(horizontal:16,vertical:6),childrenPadding:const EdgeInsets.fromLTRB(16,0,16,16),
    title:Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(s.equity.symbol,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16)),Text(s.equity.name,style:const TextStyle(color:Colors.white54,fontSize:12))])),
      Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),decoration:BoxDecoration(color:s.passed?const Color(0xff163d32):const Color(0xff29343b),borderRadius:BorderRadius.circular(20)),child:Text(s.label,style:TextStyle(color:s.passed?const Color(0xff5ce0ad):Colors.white70,fontWeight:FontWeight.bold,fontSize:11)))]),
    subtitle:Padding(padding:const EdgeInsets.only(top:10),child:Text('Last close ${rupee(s.price)}   ·   RSI ${s.rsi.toStringAsFixed(0)}   ·   Vol ${s.relativeVolume.toStringAsFixed(1)}×',style:const TextStyle(color:Colors.white70,fontSize:12))),
    children:[
      const Divider(height:1),const SizedBox(height:12),
      Row(children:[_Price(label:'Entry trigger',value:rupee(s.entry),color:const Color(0xff35d6a0)),_Price(label:'Stop loss',value:rupee(s.stop),color:const Color(0xffff7777))]),
      const SizedBox(height:10),Row(children:[_Price(label:'Target 1 · ${rules.targetR.toStringAsFixed(1)}R',value:rupee(s.target1),color:Colors.white),_Price(label:'Target 2 · ${rules.secondTargetR.toStringAsFixed(1)}R',value:rupee(s.target2),color:Colors.white)]),
      const SizedBox(height:14),const Align(alignment:Alignment.centerLeft,child:Text('SIGNAL EXPLANATION',style:TextStyle(color:Colors.white54,fontSize:10,fontWeight:FontWeight.bold,letterSpacing:1))),
      const SizedBox(height:6),...s.reasons.map((r)=>Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Row(children:[const Icon(Icons.check_circle_outline,size:15,color:Color(0xff35d6a0)),const SizedBox(width:8),Expanded(child:Text(r,style:const TextStyle(fontSize:12,color:Colors.white70)))]))),
      const SizedBox(height:4),Text('Candidate status only. Entry requires a next-session trigger; gaps and slippage can change risk.',style:TextStyle(color:Colors.amber.shade200,fontSize:11))
    ])));

  void _showRules() => showModalBottomSheet(context:context,isScrollControlled:true,showDragHandle:true,builder:(ctx)=>StatefulBuilder(builder:(ctx,setSheet)=>Padding(padding:EdgeInsets.fromLTRB(24,12,24,24+MediaQuery.of(ctx).viewInsets.bottom),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('Strategy rules',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
    Text('Entry buffer  ${rules.entryBufferPct.toStringAsFixed(1)}%'),Slider(value:rules.entryBufferPct,min:0,max:2,divisions:20,label:'${rules.entryBufferPct.toStringAsFixed(1)}%',onChanged:(v)=>setSheet(()=>rules=StrategyRules(entryBufferPct:v,atrMultiple:rules.atrMultiple,targetR:rules.targetR,secondTargetR:rules.secondTargetR,minRelativeVolume:rules.minRelativeVolume,riskPct:rules.riskPct))),
    Text('Stop distance  ${rules.atrMultiple.toStringAsFixed(1)}× ATR'),Slider(value:rules.atrMultiple,min:.5,max:3,divisions:25,label:'${rules.atrMultiple.toStringAsFixed(1)}×',onChanged:(v)=>setSheet(()=>rules=StrategyRules(entryBufferPct:rules.entryBufferPct,atrMultiple:v,targetR:rules.targetR,secondTargetR:rules.secondTargetR,minRelativeVolume:rules.minRelativeVolume,riskPct:rules.riskPct))),
    Text('Target 1  ${rules.targetR.toStringAsFixed(1)}R'),Slider(value:rules.targetR,min:2,max:4,divisions:20,label:'${rules.targetR.toStringAsFixed(1)}R',onChanged:(v)=>setSheet(()=>rules=StrategyRules(entryBufferPct:rules.entryBufferPct,atrMultiple:rules.atrMultiple,targetR:v,secondTargetR:max(v+1,rules.secondTargetR),minRelativeVolume:rules.minRelativeVolume,riskPct:rules.riskPct))),
    Text('Target 2  ${rules.secondTargetR.toStringAsFixed(1)}R'),Slider(value:rules.secondTargetR,min:3,max:6,divisions:30,label:'${rules.secondTargetR.toStringAsFixed(1)}R',onChanged:(v)=>setSheet(()=>rules=StrategyRules(entryBufferPct:rules.entryBufferPct,atrMultiple:rules.atrMultiple,targetR:rules.targetR,secondTargetR:max(v,rules.targetR+0.1),minRelativeVolume:rules.minRelativeVolume,riskPct:rules.riskPct))),
    Text('Minimum relative volume  ${rules.minRelativeVolume.toStringAsFixed(1)}×'),Slider(value:rules.minRelativeVolume,min:1,max:3,divisions:20,label:'${rules.minRelativeVolume.toStringAsFixed(1)}×',onChanged:(v)=>setSheet(()=>rules=StrategyRules(entryBufferPct:rules.entryBufferPct,atrMultiple:rules.atrMultiple,targetR:rules.targetR,secondTargetR:rules.secondTargetR,minRelativeVolume:v,riskPct:rules.riskPct))),
    Text('Risk budget  ${rules.riskPct.toStringAsFixed(1)}% of capital'),Slider(value:rules.riskPct,min:.25,max:2,divisions:35,label:'${rules.riskPct.toStringAsFixed(2)}%',onChanged:(v)=>setSheet(()=>rules=StrategyRules(entryBufferPct:rules.entryBufferPct,atrMultiple:rules.atrMultiple,targetR:rules.targetR,secondTargetR:rules.secondTargetR,minRelativeVolume:rules.minRelativeVolume,riskPct:v))),
    const SizedBox(height:10),FilledButton(onPressed:(){Navigator.pop(ctx);_refresh();},child:const Text('Apply rules')),
  ]))));
}

class _Metric extends StatelessWidget { const _Metric({required this.title,required this.value}); final String title,value; @override Widget build(BuildContext context)=>Expanded(child:Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:const Color(0xff131d25),borderRadius:BorderRadius.circular(12)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(color:Colors.white54,fontSize:9,letterSpacing:.7)),const SizedBox(height:5),Text(value,style:const TextStyle(fontSize:15,fontWeight:FontWeight.bold))]))); }
class _Price extends StatelessWidget { const _Price({required this.label,required this.value,required this.color}); final String label,value; final Color color; @override Widget build(BuildContext context)=>Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,style:const TextStyle(color:Colors.white54,fontSize:11)),const SizedBox(height:3),Text(value,style:TextStyle(fontWeight:FontWeight.w700,color:color))])); }
class _MethodRow extends StatelessWidget { const _MethodRow({required this.icon,required this.title,required this.detail}); final IconData icon; final String title,detail; @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(icon,color:const Color(0xff35d6a0),size:19),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(fontWeight:FontWeight.w700)),const SizedBox(height:3),Text(detail,style:const TextStyle(color:Colors.white54,fontSize:12,height:1.4))]))])); }
