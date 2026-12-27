import 'package:flutter/material.dart';
import 'daily_feed.dart';

class FeedConfig {
  const FeedConfig(this.key,this.list);
  final String key,list;
}

class FeedSettings extends StatefulWidget {
  const FeedSettings({super.key,required this.list,required this.configured});
  final String list;
  final bool configured;
  @override State<FeedSettings> createState()=>_FeedSettingsState();
}

class _FeedSettingsState extends State<FeedSettings> {
  final key=TextEditingController();
  late final list=TextEditingController(text:widget.list);
  String? error;
  @override void dispose(){key.dispose();list.dispose();super.dispose();}
  void save(){
    try {
      parseFeedList(list.text);
      if(key.text.trim().isEmpty && !widget.configured) throw const FormatException('Enter your API key.');
      Navigator.pop(context,FeedConfig(key.text,list.text));
    } on FormatException catch(e){setState(()=>error=e.message);}
  }
  @override Widget build(BuildContext context)=>AlertDialog(
    title:const Text('Automatic daily prices'),
    content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,
      crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Use a DalalOS data key. No broker account is required. Data requests consume provider credits.'),
      const SizedBox(height:14),
      TextField(controller:key,obscureText:true,decoration:InputDecoration(
        labelText:widget.configured?'New API key (optional)':'DalalOS API key')),
      const SizedBox(height:14),
      TextField(controller:list,maxLines:6,onChanged:(_)=>setState((){}),decoration:const InputDecoration(
        labelText:'Stocks, one per line',hintText:'NSE:RELIANCE\nBSE:500325')),
      const SizedBox(height:10),
      Text('Approximately '+(list.text.split(RegExp(r'[\n,]+')).where((s)=>s.trim().isNotEmpty).length*22).toString()+
        ' history requests per 22 trading days, plus manual refreshes. Check your plan before enabling.'),
      const SizedBox(height:8),
      const Text('Background updates are requested around 7 PM IST. Android may delay them. BSE codes require BSE-sourced history from the provider.'),
      if(error!=null) Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,style:const TextStyle(color:Colors.redAccent))),
    ])),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
      FilledButton(onPressed:save,child:const Text('Save & sync'))]);
}
