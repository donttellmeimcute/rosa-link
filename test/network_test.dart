import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rosa_link/dmr/bursts.dart';
import 'package:rosa_link/dmr/network.dart';

class LocalMaster {
  final RawDatagramSocket udp;
  final List<String> requests = [];
  final List<Uint8List> voice = [];
  Datagram? peer;
  bool nak = false, pong = true, silent = false;
  LocalMaster(this.udp) {
    udp.writeEventsEnabled = false;
    udp.listen((event) {
      if (event == RawSocketEvent.write) flush();
      if (event != RawSocketEvent.read) return;
      Datagram? packet;
      while ((packet = udp.receive()) != null) {
        peer = packet!;
        final data = packet.data;
        final cmd = ascii.decode(data.sublist(0, data.length == 9 ? 5 : 4));
        requests.add(cmd);
        if (silent) continue;
        final id = idBytes(123456707);
        switch (cmd) {
          case 'RPTL':
            expect(data.sublist(4), id);
            send([
              ...ascii.encode('RPTACK'),
              1,
              2,
              3,
            ]); // Truncation must not authenticate.
            send([...ascii.encode('RPTACK'), 1, 2, 3, 4]);
          case 'RPTK':
            final digest = sha256.convert([
              1,
              2,
              3,
              4,
              ...ascii.encode('test-only'),
            ]);
            expect(data.sublist(4, 8), id);
            expect(data.sublist(8), digest.bytes);
            send([...ascii.encode(nak ? 'MSTNAK' : 'RPTACK'), ...id]);
          case 'RPTC':
            expect(data.length, 302);
            expect(ascii.decode(data.sublist(8, 16)), 'N0TEST  ');
            expect(data[97], 50);
            send([...ascii.encode('RPTACK'), ...id]);
          case 'RPTP':
            expect(data, [...ascii.encode('RPTPING'), ...id]);
            if (pong) send([...ascii.encode('MSTPONG'), ...id]);
          case 'DMRD':
            voice.add(data);
          case 'RPTCL':
            break;
        }
      }
    });
  }
  final pending = <List<int>>[];
  void send(List<int> data) {
    pending.add(data);
    flush();
  }

  void flush() {
    while (pending.isNotEmpty) {
      if (udp.send(pending.first, peer!.address, peer!.port) == 0) {
        udp.writeEventsEnabled = true;
        return;
      }
      pending.removeAt(0);
    }
  }

  static Future<LocalMaster> start() async => LocalMaster(
    await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0),
  );
}

RadioAccount account(
  int port, {
  bool private = true,
  int id = 1234567,
  int dst = 9990,
  int slot = 2,
  Provider network = Provider.bm,
}) => RadioAccount(
  provider: network,
  server: '127.0.0.1',
  port: port,
  callsign: 'N0TEST',
  id: id,
  essid: 7,
  destination: dst,
  private: private,
  slot: slot,
);

Future<void> until(bool Function() condition) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsedMilliseconds > 2800) {
      fail('Se agotó el tiempo de la prueba local');
    }
    await Future<void>.delayed(const Duration(milliseconds: 4));
  }
}

void main() {
  for (final network in Provider.values) {
    group(network.title, () {
      late LocalMaster m;
      late Homebrew h;
      late RadioAccount cfg;
      late List<DmrFrame> received;
      late List<NetPhase> states;
      setUp(() async {
        m = await LocalMaster.start();
        cfg = account(m.udp.port, network: network);
        received = [];
        states = [];
        h = Homebrew(
          cfg,
          onState: (state, why) => states.add(state),
          onFrame: received.add,
          retry: const Duration(milliseconds: 100),
          heartbeat: const Duration(milliseconds: 55),
        );
      });
      tearDown(() {
        h.close();
        m.udp.close();
      });
      test(
        'login, challenge, heartbeat, destination filtering and close',
        () async {
          await h.connect('test-only');
          await until(
            () => m.requests.where((cmd) => cmd == 'RPTP').length >= 4,
          );
          expect(states, [
            NetPhase.resolving,
            NetPhase.login,
            NetPhase.authenticating,
            NetPhase.configuring,
            NetPhase.online,
          ]);
          final audio = Uint8List.fromList(List.generate(27, (n) => n * 7));
          final codec = DmrBursts(
            source: cfg.id,
            target: 9990,
            private: true,
            color: 1,
          );
          expect(h.send(13, 0xabcdef12, 0x10, codec.voice(0, audio)), isTrue);
          await until(() => m.voice.isNotEmpty);
          final outgoing = DmrFrame.parse(m.voice.single)!;
          expect(outgoing.source, cfg.id);
          expect(outgoing.destination, 9990);
          expect(outgoing.terminal, cfg.terminal);
          expect(outgoing.stream, 0xabcdef12);
          expect(outgoing.private, true);
          expect(outgoing.audio, audio);
          final incoming = account(
            m.udp.port,
            id: 9990,
            dst: cfg.id,
          ).frame(14, 1234, 0x10, codec.voice(0, audio));
          final other = await RawDatagramSocket.bind(
            InternetAddress.loopbackIPv4,
            0,
          );
          other.send(incoming, m.peer!.address, m.peer!.port);
          other.close();
          m.send(incoming.sublist(0, 52));
          m.send(m.voice.first);
          m.send(Uint8List.fromList(incoming)..[15] = 0x50);
          m.send(Uint8List.fromList(incoming)..[15] = 0x90);
          m.send(Uint8List.fromList(incoming)..[7] = 0);
          m.send(incoming);
          await until(() => received.isNotEmpty);
          expect(received.single.audio, audio);
          h.close();
          await until(() => m.requests.last == 'RPTCL');
          expect(h.connected, isFalse);
          expect(h.send(3, 77, 0x10, codec.voice(0, audio)), false);
        },
      );
      test('NAK prevents configuration and closes the client', () async {
        m.nak = true;
        await h.connect('test-only');
        await until(() => h.phase == NetPhase.failed);
        expect(m.requests, ['RPTL', 'RPTK']);
      });
      test('lost server tears down voice session', () async {
        m.pong = false;
        await h.connect('test-only');
        await until(() => h.phase == NetPhase.failed);
        expect(states, contains(NetPhase.online));
      });
      test('silent server and retries never enable PTT', () async {
        m.silent = true;
        await h.connect('test-only');
        await until(() => h.phase == NetPhase.failed);
        expect(m.requests, ['RPTL', 'RPTL', 'RPTL']);
        expect(states, isNot(contains(NetPhase.online)));
      });
    });
  }
  test('group and private filtering never leak across slots', () {
    final c = account(62031, private: false, dst: 91);
    final other = account(62031, private: false, id: 7654321, dst: 91);
    final f = other.frame(1, 3, 1, Uint8List(33));
    expect(c.accepts(DmrFrame.parse(f)!), true);
    f[15] = 1;
    expect(c.accepts(DmrFrame.parse(f)!), false);
    f[15] = 0x81;
    f[10] = 93;
    expect(c.accepts(DmrFrame.parse(f)!), false);
    expect(() => account(0).validate(), throwsFormatException);
    expect(() => account(62031, id: 0).validate(), throwsFormatException);
  });
}
