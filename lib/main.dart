import 'package:flutter/material.dart';
import 'device/ble.dart';

void main()=>runApp(const MaterialApp(home:Scanner(),debugShowCheckedModeBanner:false));

class Scanner extends StatefulWidget {
  const Scanner({super.key});
  @override State<Scanner> createState()=>_ScannerState();
}

class _ScannerState extends State<Scanner>{
  final peers=<String,Peer>{};
  bool scanning=false;
  String text='Abre * → 0 en la radio y acerca tu teléfono.';
  Future<void> scan()async{
    setState((){scanning=true;peers.clear();text='Buscando la Radtel…';});
    try{
      await RadioBle.scan((p){if(mounted)setState(()=>peers[p.id]=p);});
      text=peers.isEmpty?'No se detectó el puerto Bluetooth de la Radtel.':'Equipos cercanos';
    }catch(_){text='Comprueba los permisos de Bluetooth.';}
    if(mounted)setState(()=>scanning=false);
  }
  @override Widget build(BuildContext context)=>Scaffold(
    backgroundColor:const Color(0xfffff5f8),
    body:SafeArea(child:ListView(padding:const EdgeInsets.all(24),children:[
      const Text('RT-950 PRO',style:TextStyle(color:Color(0xff963654),fontWeight:FontWeight.bold)),
      const Text('Rosa Link',style:TextStyle(fontSize:40,fontWeight:FontWeight.w700)),
      const SizedBox(height:30),Text(text),const SizedBox(height:20),
      FilledButton.icon(onPressed:scanning?null:scan,icon:const Icon(Icons.bluetooth_searching),label:const Text('Buscar radio')),
      for(final peer in peers.values)ListTile(title:Text(peer.name),subtitle:Text(peer.shortId)),
    ])),
  );
}
