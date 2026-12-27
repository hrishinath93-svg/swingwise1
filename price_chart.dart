import 'dart:math';
import 'package:flutter/material.dart';
import 'market_data.dart';
import 'strategy.dart';

const demandColor = Color(0xff35d6a0);
const supplyColor = Color(0xfff0b65b);
const stopColor = Color(0xffff7785);
const targetColor = Color(0xff82aaff);
String priceText(double value) => '₹' + value.toStringAsFixed(2);
String dateText(DateTime date) => date.year.toString() + '-' + date.month.toString().padLeft(2,'0') + '-' + date.day.toString().padLeft(2,'0');

class PriceChart extends StatefulWidget {
  const PriceChart({super.key, required this.bars, required this.signal});
  final List<Candle> bars;
  final Signal signal;
  @override State<PriceChart> createState() => _PriceChartState();
}

class _PriceChartState extends State<PriceChart> {
  int? selected;
  @override Widget build(BuildContext context) {
    final bars = widget.bars.sublist(max(0,widget.bars.length-40));
    final index = min(selected ?? bars.length-1,bars.length-1);
    final b = bars[index];
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(dateText(b.date) + '  ·  O ' + priceText(b.open) + '  H ' + priceText(b.high) +
        '  L ' + priceText(b.low) + '  C ' + priceText(b.close),
        style:const TextStyle(color:Colors.white70,fontSize:11)),
      const SizedBox(height:8),
      LayoutBuilder(builder:(context,constraints)=>GestureDetector(
        onTapDown:(details) {
          final width = max(1.0,constraints.maxWidth-72);
          setState(()=>selected = ((details.localPosition.dx/width)*bars.length).floor().clamp(0,bars.length-1).toInt());
        },
        child:SizedBox(height:240,width:double.infinity,child:CustomPaint(
          painter:_PricePainter(bars,widget.signal,index))))),
      const SizedBox(height:8),
      const Text('Tap a candle to inspect its prices.',style:TextStyle(color:Colors.white54,fontSize:11)),
      const SizedBox(height:12),
      Wrap(spacing:8,runSpacing:8,children:[
        _Level(widget.signal.confirmedZone?'Demand':'Support estimate',priceText(widget.signal.zoneLow)+' – '+priceText(widget.signal.zoneHigh),demandColor),
        _Level('Supply',priceText(widget.signal.supply),supplyColor),
        _Level('Entry',priceText(widget.signal.entry),Colors.white),
        _Level('Stop',priceText(widget.signal.stop),stopColor),
        _Level('Target 1',priceText(widget.signal.target1),targetColor),
        _Level('Target 2',priceText(widget.signal.target2),targetColor),
      ])
    ]);
  }
}

class _Level extends StatelessWidget {
  const _Level(this.name,this.value,this.color);
  final String name,value;
  final Color color;
  @override Widget build(BuildContext context)=>Container(
    padding:const EdgeInsets.symmetric(horizontal:9,vertical:6),
    decoration:BoxDecoration(color:color.withOpacity(.09),borderRadius:BorderRadius.circular(8)),
    child:Text(name+'  '+value,style:TextStyle(color:color,fontSize:11,fontWeight:FontWeight.w600)));
}

class _PricePainter extends CustomPainter {
  _PricePainter(this.bars,this.signal,this.selected);
  final List<Candle> bars;
  final Signal signal;
  final int selected;
  void _text(Canvas canvas,String text,Offset point,Color color) {
    final p=TextPainter(text:TextSpan(text:text,style:TextStyle(color:color,fontSize:10)),
      textDirection:TextDirection.ltr)..layout();
    p.paint(canvas,point);
  }
  @override void paint(Canvas canvas,Size size) {
    final width=max(1.0,size.width-72), height=max(1.0,size.height-24);
    var low=bars.map((b)=>b.low).reduce(min);
    var high=bars.map((b)=>b.high).reduce(max);
    for (final v in [signal.zoneLow,signal.zoneHigh,signal.supply,signal.entry,signal.stop,signal.target1,signal.target2]) {
      low=min(low,v); high=max(high,v);
    }
    final pad=max((high-low)*.06,.01); low-=pad; high+=pad;
    double y(double v)=>height-(v-low)/(high-low)*height;
    double x(int i)=>(i+.5)*width/bars.length;
    final paint=Paint();
    for (var i=0;i<=4;i++) {
      final v=low+(high-low)*i/4, yy=y(v);
      paint.color=const Color(0xff28384a); paint.strokeWidth=1;
      canvas.drawLine(Offset(0,yy),Offset(width,yy),paint);
      _text(canvas,v.toStringAsFixed(1),Offset(width+4,(yy-6).clamp(0.0,height-10).toDouble()),Colors.white54);
    }
    paint.color=demandColor.withOpacity(.13);
    canvas.drawRect(Rect.fromLTRB(0,y(signal.zoneHigh),width,y(signal.zoneLow)),paint);
    void line(double value,Color color) {
      paint.color=color.withOpacity(.85); paint.strokeWidth=1;
      for (var xx=0.0;xx<width;xx+=9) {
        canvas.drawLine(Offset(xx,y(value)),Offset(min(xx+5,width),y(value)),paint);
      }
    }
    line(signal.zoneLow,demandColor); line(signal.zoneHigh,demandColor);
    line(signal.supply,supplyColor); line(signal.entry,Colors.white);
    line(signal.stop,stopColor); line(signal.target1,targetColor); line(signal.target2,targetColor);
    final body=max(1.5,width/bars.length*.58);
    for (var i=0;i<bars.length;i++) {
      final b=bars[i], xx=x(i);
      paint.color=b.close>=b.open ? demandColor : stopColor; paint.strokeWidth=1;
      canvas.drawLine(Offset(xx,y(b.high)),Offset(xx,y(b.low)),paint);
      final top=min(y(b.open),y(b.close)), bottom=max(y(b.open),y(b.close));
      canvas.drawRect(Rect.fromLTRB(xx-body/2,top,xx+body/2,max(bottom,top+1)),paint);
    }
    paint.color=Colors.white.withOpacity(.25);
    canvas.drawLine(Offset(x(selected),0),Offset(x(selected),height),paint);
    _text(canvas,dateText(bars.first.date).substring(5),Offset(0,height+5),Colors.white54);
    _text(canvas,dateText(bars.last.date).substring(5),Offset(max(0.0,width-32),height+5),Colors.white54);
  }
  @override bool shouldRepaint(covariant _PricePainter oldDelegate)=>true;
}
