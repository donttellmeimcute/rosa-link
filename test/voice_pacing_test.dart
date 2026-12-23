// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:rosa_link/dmr/bridge.dart';
import 'package:rosa_link/dmr/bursts.dart';
import 'package:rosa_link/dmr/network.dart';
import 'package:rosa_link/radio/protocol.dart';
import 'network_test.dart' show account;

const _terminal = RadioAccount(
  provider: Provider.bm,
  server: '127.0.0.1',
  port: 54006,
  callsign: 'N0TEST',
  id: 1234567,
  destination: 9990,
  private: true,
);

class _Clock {
  int now = 0;
  final wires = <int>[], radio = <int>[], times = <int>[], samples = <int>[];
  late final VoiceBridge bridge = VoiceBridge(
    _terminal,
    timed: false,
    changed: () {},
    failure: fail,
    toRadio: (op, seq, a) async {
      radio.add(op);
      if (op == Op.play) {
        times.add(now);
        samples.add(a.first);
      }
    },
    toNetwork: (seq, id, f, a) {
      wires.add(f);
      if (a.length == 27) {
        times.add(now);
        samples.add(a.first);
      }
      return true;
    },
  );
  void advance(int ms) {
    while (now < ms) {
      now += 8;
      bridge.tick(now);
    }
  }

  void key(int id) => bridge.fromDevice(Packet(Op.pressed, 0, 1, [id]));
  void data(int id, int seq) => bridge.fromDevice(
    Packet(Op.mic, seq & 255, 1, [id, ...List.filled(27, seq & 255)]),
  );
  void release(int id, int seq) =>
      bridge.fromDevice(Packet(Op.released, seq & 255, 1, [id]));
  void verify(int n) {
    expect(bridge.state, TalkState.idle);
    expect(samples, List.generate(n, (i) => i & 255));
    expect(bridge.losses, 0);
    for (int i = 1; i < times.length; i++) {
      expect(
        times[i] - times[i - 1],
        inInclusiveRange(56, 64),
        reason: 'pacing at $i',
      );
    }
    expect(
      (times.last - times.first - 60 * (n - 1)).abs(),
      lessThanOrEqualTo(8),
    );
  }
}

void main() {
  test('long transmission survives a coarse 15.625 ms monotonic clock', () {
    final c = _Clock()..key(9);
    int i = 0;
    for (var k = 1; k < 1350; k++) {
      c.now = (k * 125) ~/ 8;
      c.bridge.tick(c.now);
      while (i < 320 && (i + 1) * 60 <= c.now) {
        c.data(9, i++);
        if (i == 320) c.release(9, i);
      }
    }
    expect(c.samples, List.generate(320, (j) => j & 255));
    expect(c.bridge.losses, 0);
    expect(c.bridge.state, TalkState.idle);
    expect(
      (c.times.last - c.times.first - 319 * 60).abs(),
      lessThanOrEqualTo(16),
    );
    c.bridge.dispose();
  });
  test(
    '9600-baud BLE groups retain order and a 60 ms cadence past sequence wrap',
    () {
      final c = _Clock()..key(11);
      // No real audio or device data. Simulate variable-sized notifications
      // that coalesce up to three successive messages, plus scheduling delay.
      int i = 0, group = 0;
      while (i < 293) {
        final size = [2, 1, 3, 2, 3, 3, 2, 3][group % 8];
        final jitter = [20, 5, 40, 0, 85, 5, 45, 20][group % 8];
        c.advance((i + size) * 60 + 105 + jitter);
        for (int k = 0; k < size && i < 293; k++) {
          c.data(11, i++);
        }
        group++;
      }
      c.release(11, i);
      c.advance(c.now + 620);
      expect(c.wires.first, 0x21);
      expect(c.wires.last, 0x22);
      expect(c.times.first, lessThanOrEqualTo(460));
      expect(c.bridge.sent, 293);
      expect(c.bridge.received, 0);
      c.verify(i);
      c.bridge.dispose();
    },
  );

  test(
    'buffered return handles a 220 ms interruption and reordered delivery',
    () async {
      final c = _Clock();
      final peer = account(62031, id: 9990, dst: _terminal.id);
      final codec = DmrBursts(
        source: 9990,
        target: _terminal.id,
        private: true,
        color: 1,
      );
      void feed(int seq) {
        final data = Uint8List.fromList(List.filled(27, seq));
        final v = peer.frame(seq, 99, 0x10, codec.voice(0, data));
        c.bridge.fromMaster(DmrFrame.parse(v)!);
      }

      int i = 0;
      for (int ms = 0; ms < 5200; ms += 8) {
        c.advance(ms);
        while (i < 69 && i * 60 + ((i >= 13 && i <= 16) ? 220 : 0) <= ms) {
          if (i == 26) {
            feed(27);
            feed(27);
            feed(26);
            i += 2;
          } else {
            feed(i++);
          }
        }
        if (ms == 4200) {
          c.bridge.fromMaster(
            DmrFrame.parse(peer.frame(69, 99, 0x22, codec.control(end: true)))!,
          );
        }
        await Future<void>.value();
      }
      expect(c.radio.first, Op.incoming);
      expect(c.radio.last, Op.finish);
      expect(c.times.first, inInclusiveRange(296, 312));
      expect(c.bridge.received, 69);
      expect(c.wires, isEmpty);
      c.verify(69);
      c.bridge.dispose();
    },
  );

  test('a bare key or stale microphone cannot open a network call', () {
    final c = _Clock();
    c.key(19);
    c.data(18, 0);
    c.advance(620);
    c.data(19, 0);
    c.release(19, 1);
    expect(c.wires, isEmpty);
    expect(c.bridge.state, TalkState.idle);
    c.key(20);
    c.data(20, 0);
    c.bridge.dispose();
    c.advance(1000);
    expect(c.wires, isEmpty);
  });

  test('a short phrase drains once and a stalled PTT expires', () {
    final c = _Clock()
      ..key(1)
      ..advance(95)
      ..data(1, 0)
      ..release(1, 1);
    c.advance(245);
    expect(c.wires, [0x21, 0x10, 0x22]);
    c.key(2);
    c.advance(425);
    c.data(2, 0);
    c.advance(1100);
    expect(c.bridge.state, TalkState.idle);
    expect(c.wires, [0x21, 0x10, 0x22, 0x21, 0x10, 0x22]);
    c.bridge.dispose();
  });
}
