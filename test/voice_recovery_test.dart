// SPDX-License-Identifier: GPL-3.0-or-later
// Local, deterministic 60 ms datagrams. Never opens a radio or a socket.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rosa_link/dmr/bridge.dart';
import 'package:rosa_link/dmr/bursts.dart';
import 'package:rosa_link/dmr/network.dart';
import 'package:rosa_link/radio/memory.dart';
import 'package:rosa_link/radio/protocol.dart';

import 'network_test.dart' show account;

final _peer = account(62031, id: 9990, dst: 1234567);
final _codec = DmrBursts(
  source: 9990,
  target: 1234567,
  private: true,
  color: 1,
);

class _Bench {
  _Bench({this.repair = true});
  final bool repair;
  int now = 0;
  final play = <int>[], firstBytes = <int>[], times = <int>[], end = <int>[];
  final output = <int>[], data = <Uint8List>[];
  int starts = 0;

  late final b = VoiceBridge(
    account(62031),
    timed: false,
    radioRecoversLoss: repair,
    changed: () {},
    failure: fail,
    toRadio: (op, seq, bytes) async {
      if (op == Op.incoming) starts++;
      if (op == Op.finish) end.add(seq);
      if (op == Op.play) {
        play.add(seq);
        firstBytes.add(bytes.first);
        times.add(now);
        data.add(bytes);
      }
    },
    toNetwork: (seq, stream, op, bytes) {
      output.add(op);
      return true;
    },
  );

  Future<void> wait(int ms) async {
    final target = now + ms;
    while (now < target) {
      now += 5;
      b.tick(now);
      await Future<void>.value();
    }
  }

  void send(int seq, {int? tag, int stream = 71, bool silent = false}) {
    final v = silent
        ? DmrBursts.silentVoice()
        : Uint8List.fromList(List.filled(27, (tag ?? seq) & 255));
    final raw = _peer.frame(seq & 255, stream, 0x10, _codec.voice(0, v));
    b.fromMaster(DmrFrame.parse(raw)!);
  }

  void control(int seq, {bool stop = true, int stream = 71}) {
    b.fromMaster(
      DmrFrame.parse(
        _peer.frame(
          seq & 255,
          stream,
          stop ? 0x22 : 0x21,
          _codec.control(end: stop),
        ),
      )!,
    );
  }

  void done(int blocks, int lost) {
    expect(b.state, TalkState.idle);
    expect(starts, 1);
    expect(end, [blocks & 255]);
    expect(b.losses, lost);
    expect(b.received, play.length);
    expect(output, isEmpty);
    b.dispose();
  }
}

void main() {
  test(
    'isolated drops separated by one burst do not shorten the call',
    () async {
      final t = _Bench()
        ..send(0)
        ..send(2)
        ..send(4)
        ..send(6)
        ..send(7)
        ..control(8);
      await t.wait(710);
      expect(t.play, [0, 2, 4, 6, 7]);
      expect(t.times.map((v) => v - t.times.first), [0, 60, 180, 300, 420]);
      t.done(8, 3);
    },
  );

  test(
    'a valid final 20 ms silence marker forbids concealing with old speech',
    () async {
      final t = _Bench();
      final v = Uint8List.fromList([
        ...List.filled(18, 34),
        ...DmrBursts.silence,
      ]);
      t.b.fromMaster(
        DmrFrame.parse(_peer.frame(0, 71, 0x10, _codec.voice(0, v)))!,
      );
      t
        ..send(2)
        ..control(3);
      await t.wait(400);
      expect(t.play, [0, 1, 2]);
      expect(t.data[1], DmrBursts.silentVoice());
      t.done(3, 1);
    },
  );

  test('concealment is restricted to known supporting versions', () {
    for (final v in [
      null,
      '',
      'dev',
      '1.47t',
      '1.50',
      '1.50d',
      '1.50d1',
      'dev1.50e',
    ]) {
      expect(hasDmrRecovery(v), isFalse, reason: v);
    }
    for (final v in ['1.50e', '1.50E', '1.50e2', '1.51']) {
      expect(hasDmrRecovery(v), isTrue, reason: v);
    }
  });

  test(
    'one lost voice burst reserves a sequence, keeps the original playout clock',
    () async {
      final t = _Bench()
        ..send(0)
        ..send(2)
        ..send(3)
        ..send(4)
        ..control(5);
      await t.wait(500);
      expect(t.play, [0, 2, 3, 4]);
      expect(t.firstBytes, [0, 2, 3, 4]);
      expect(t.times.map((v) => v - t.times.first), [0, 60, 180, 240]);
      t.done(5, 1);
    },
  );

  test('older receivers still get canonical silence', () async {
    final t = _Bench(repair: false)
      ..send(0)
      ..send(2)
      ..control(3);
    await t.wait(450);
    expect(t.play, [0, 1, 2]);
    expect(t.data[1], DmrBursts.silentVoice());
    t.done(3, 1);
  });

  test('neither leading silence nor a double loss replays voice', () async {
    final t = _Bench()
      ..control(0, stop: false)
      ..send(2)
      ..send(3, silent: true)
      ..send(5)
      ..send(8)
      ..control(9);
    await t.wait(630);
    expect(t.play, List.generate(8, (i) => i));
    for (final k in [0, 2, 3, 5, 6]) {
      expect(t.data[k], DmrBursts.silentVoice());
    }
    t.done(8, 4);
  });

  test(
    'terminator can pass buffered packets, not change the call or extend the end',
    () async {
      final t = _Bench()
        ..send(254)
        ..send(0)
        ..control(1);
      await t.wait(20);
      t
        ..control(2)
        ..control(4, stop: false)
        ..send(255, stream: 45)
        ..send(1)
        ..send(255)
        ..send(255, tag: 8);
      await t.wait(600);
      expect(t.firstBytes, [254, 255, 0]);
      t.done(3, 0);
    },
  );

  test('just one payload arriving after its terminator still plays', () async {
    final t = _Bench()
      ..control(45, stop: false)
      ..control(47);
    await t.wait(45);
    t
      ..send(46)
      ..send(47);
    await t.wait(300);
    expect(t.firstBytes, [46]);
    t.done(1, 0);
  });

  test('a header alone expires silently and rejects a stale tail', () async {
    final t = _Bench()
      ..control(45, stop: false)
      ..control(47);
    await t.wait(65);
    expect(t.b.state, TalkState.idle);
    t.send(46);
    await t.wait(620);
    expect(t.play, isEmpty);
    expect(t.end, isEmpty);
    expect(t.starts, 0);
    t.b.dispose();
  });

  test(
    'the terminator stops at its bound even if another packet is queued',
    () async {
      final t = _Bench()
        ..send(0)
        ..send(2)
        ..control(2);
      await t.wait(450);
      expect(t.play, [0, 1]);
      expect(t.data[1], DmrBursts.silentVoice());
      t.done(2, 1);
    },
  );

  test(
    'sequence 255 and a missing packet after wrap preserve cadence',
    () async {
      final t = _Bench();
      for (int k = 0; k < 265; k++) {
        if (k != 255 && k != 258) t.send(k);
        await t.wait(60);
      }
      t.control(265);
      await t.wait(800);
      final expected = [
        for (int k = 0; k < 265; k++)
          if (k != 255 && k != 258) k & 255,
      ];
      expect(t.firstBytes, expected);
      expect(t.play, expected);
      expect(t.times.last - t.times.first, 264 * 60);
      t.done(265, 2);
    },
  );

  test(
    'microphone packets still require PTT, keep uplink sequence and silence rules',
    () async {
      final t = _Bench();
      void voice(int n) =>
          t.b.fromDevice(Packet(Op.mic, n, 1, [8, ...List.filled(27, n)]));
      voice(1);
      await t.wait(80);
      expect(t.output, isEmpty);
      t.b.fromDevice(Packet(Op.pressed, 0, 1, [8]));
      voice(0);
      voice(2);
      t.b.fromDevice(Packet(Op.released, 3, 1, [8]));
      voice(1);
      await t.wait(700);
      expect(t.output, [0x21, 0x10, 1, 2, 0x22]);
      expect(t.b.losses, 1);
      expect(t.play, isEmpty);
      t.b.dispose();
    },
  );
}
