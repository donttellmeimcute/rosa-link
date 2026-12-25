// SPDX-License-Identifier: GPL-3.0-or-later
// Purely synthetic test fixture. No radio address, device identifier or codeplug.
import 'dart:async';
import 'dart:typed_data';
import 'package:rosa_link/controller.dart';
import 'package:rosa_link/device/ble.dart';
import 'package:rosa_link/radio/link.dart';
import 'package:rosa_link/radio/memory.dart';
import 'package:rosa_link/radio/protocol.dart';

const samplePeer = Peer('fixture-00000', 'RT-950 Pro', -52);

Memory sample(int index, String name, int mode, int hz) {
  final x = Memory(index, 1, Uint8List(128)).initialize(hz)..setMode(mode);
  x.text(56, 16, name);
  x.flag(2, false);
  return x;
}

class BenchPipe implements RadioPipe {
  final sink = StreamController<Uint8List>.broadcast();
  final lost = StreamController<void>.broadcast();
  @override
  Stream<Uint8List> get input => sink.stream;
  @override
  Stream<void> get loss => lost.stream;
  bool active = true,
      approve = true,
      deny = false,
      failVerification = false,
      dropEdit = false;
  int nonce = 0,
      flags = 0,
      vfo = 0,
      index = 2,
      gen = 1,
      saves = 0,
      hellos = 0,
      finish = 0;
  int frequency = 145500000, mode = 0, offset = 0, imageError = 0;
  String firmware = '1.47r';
  Uint8List? proposed;
  final picture = <int>[];
  final commands = <int>[];
  final audio = <Packet>[];
  final records = <int, Memory>{
    1: sample(1, 'Local VHF', 0, 145500000),
    2: sample(2, 'Hotspot', 5, 430000000)
      ..set32(8, 432000000)
      ..set32(16, 9990)
      ..flag(4, true)
      ..bytes[25] = 2,
    3: sample(3, 'Sierra', 7, 146520000),
    4: sample(4, 'Enlace norte', 12, 446125000)
      ..set32(12, 1234)
      ..set32(16, 9),
    5: sample(5, 'Montaña'.replaceAll('ñ', 'n'), 10, 145500000),
    7: sample(7, 'D-STAR', 9, 145500000),
    8: sample(8, 'M17 directo', 4, 145500000),
  };
  Uint8List snapshot() {
    final c = records[index];
    final b = Uint8List(38)
      ..[0] = 1
      ..[1] = vfo
      ..setAll(2, le16(index))
      ..setAll(4, le32(c?.rx ?? frequency))
      ..setAll(8, le32(c?.tx ?? (frequency + offset)))
      ..setAll(12, le32(1234567))
      ..[16] = c?.mode ?? mode
      ..[17] = 84
      ..[18] = c?.power ?? 0
      ..setAll(19, le16(990))
      ..[21] = flags
      ..[22] = 0
      ..setAll(23, 'N0TEST'.codeUnits)
      ..setAll(31, firmware.codeUnits);
    return b;
  }

  void event(int op, int seq, List<int> data, {int? token}) {
    final b = Packet(op, seq, token ?? nonce, data).encode();
    for (int i = 0; i < b.length; i += 7) {
      sink.add(b.sublist(i, (i + 7).clamp(0, b.length)));
    }
  }

  @override
  Future<void> write(Uint8List data) async {
    if (!active) throw StateError('closed');
    final q = Framer().feed(data).single;
    nonce = q.nonce;
    commands.add(q.op);
    void reply([List<int> d = const [], int status = 0]) =>
        event(q.op | 128, q.seq, [status, ...d]);
    final x = q.data;
    switch (q.op) {
      case Op.hello:
        hellos++;
        if (!approve) {
          reply([], 1);
          return;
        }
        reply(snapshot());
      case Op.status:
        reply(x.isEmpty ? snapshot() : [flags]);
      case Op.memory:
        if (!records.containsKey(u16(x, 0))) {
          reply([], 5);
          return;
        }
        index = u16(x, 0);
        reply(snapshot());
      case Op.waterfall:
        if (x.first == 0) {
          reply();
          return;
        }
        if (u32(x, 1) != frequency) {
          reply([], 3);
          return;
        }
        reply([
          x.first,
          0x34,
          0x12,
          ...List.generate(35, (i) => i == 17 ? 70 : 52),
        ]);
      case Op.vfo:
        vfo = x.first;
        index = 0;
        if (u32(x, 1) != 0) frequency = u32(x, 1);
        if (x.last != 255) mode = x.last;
        reply(snapshot());
      case Op.channel:
        final a = records.values.where((v) => v.index >= u16(x, 0)).toList()
          ..sort((a, b) => a.index.compareTo(b.index));
        if (a.isEmpty) {
          reply();
          return;
        }
        final c = a.first;
        reply([
          ...le16(c.index),
          ...le32(c.rx),
          ...le32(c.rxOnly ? 0 : c.tx),
          c.mode,
          c.power,
          ...c.bytes.sublist(56, 72),
        ]);
      case Op.readRecord:
        final c = records[u16(x, 0)]?.bytes ?? Uint8List(128);
        reply([...le32(gen), ...c.sublist(x[2] * 32, (x[2] + 1) * 32)]);
      case Op.propose:
        proposed = x;
        if (dropEdit) {
          dropEdit = false;
          return;
        }
        reply();
      case Op.result:
        if (deny) {
          reply([3]);
          return;
        }
        if (!approve) {
          reply([1]);
          return;
        }
        final i = u16(proposed!, 0);
        saves++;
        records[i] = Memory(i, ++gen, proposed!.sublist(2));
        if (failVerification) records[i]!.bytes[31] ^= 1;
        reply([2]);
      case Op.discard:
        proposed = null;
        reply([3]);
      case Op.internet:
        flags = x[0];
        reply(snapshot());
      case Op.incoming:
      case Op.play:
      case Op.finish:
        audio.add(q);
      case Op.image:
        if (imageError != 0) {
          reply([], imageError);
          return;
        }
        flags = 8;
        picture.clear();
        reply();
      case Op.pixels:
        if (u16(x, 0) == picture.length) picture.addAll(x.skip(2));
        reply(le16(picture.length));
      case Op.prepare:
        if (u16(x, 0) != crc16(picture)) {
          reply([], 7);
          return;
        }
        flags = 16;
        reply(snapshot());
      case Op.cancel:
        flags = 0;
        picture.clear();
        reply(snapshot());
      case Op.goodbye:
        finish++;
        flags = 0;
      default:
        throw StateError('Unexpected BLE command ${q.op}');
    }
  }

  @override
  Future<void> close() async {
    active = false;
    await sink.close();
    await lost.close();
  }
}

RadioController demo(BenchPipe pipe) => RadioController(
  open: (_) async => pipe,
  discover: (found, {cancel}) async {
    found(samplePeer);
  },
);
Future<RadioLink> paired(BenchPipe pipe) async {
  final link = RadioLink(pipe, session: 1234);
  await link.handshake();
  return link;
}
