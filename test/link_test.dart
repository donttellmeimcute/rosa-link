// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:rosa_link/controller.dart';
import 'package:rosa_link/device/ble.dart';
import 'package:rosa_link/dmr/network.dart';
import 'package:rosa_link/radio/link.dart';
import 'package:rosa_link/radio/memory.dart';
import 'package:rosa_link/radio/protocol.dart';
import 'bench.dart';
import 'network_test.dart' show LocalMaster, account, until;

class _TestVault extends Vault {
  int writes = 0;

  @override
  Future<void> save(RadioAccount a, String pwd) async {
    expect(pwd, 'test-only');
    writes++;
  }
}

void main() {
  test('TETRA VFO and 35-bin RSSI frame on a paired 1.50d', () async {
    final p = BenchPipe()..firmware = '1.50d';
    final link = RadioLink(p, session: 123);
    addTearDown(link.close);
    await link.handshake();
    for (final m in [15, 16]) {
      final s = await link.setVfo(0, 392725000, mode: m);
      expect(modeName(s.mode), m == 15 ? 'TETRA TMO' : 'TETRA DMO');
      final row = (await link.sweep(s.rx, 2))!;
      expect(row.sequence, 0x1234);
      expect(row.peak, 17);
      expect(row.dbm[17], -90);
      expect(row.dbm.first, -108);
      expect(await link.sweep(s.rx, 0), isNull);
    }
    expect(() => Sweep.decode(Uint8List(37), 1), throwsFormatException);
    expect(() => Sweep.decode(Uint8List(38), 2), throwsFormatException);
    expect(Sweep.decode(Uint8List(0), 1), isNull);
    expect(hasSpectrum('1.50c'), isFalse);
    expect(hasSpectrum('1.51'), isTrue);
    expect(hasSpectrum(null), isFalse);
  });
  test('legacy sessions never send unsupported requests', () async {
    final p = BenchPipe()..firmware = '1.50c';
    final link = RadioLink(p, session: 123);
    addTearDown(link.close);
    await link.handshake();
    await expectLater(
      link.setVfo(0, 392725000, mode: 15),
      throwsA(isA<LinkError>()),
    );
    await expectLater(link.sweep(392725000, 1), throwsA(isA<LinkError>()));
    expect(p.commands, isNot(contains(Op.waterfall)));
  });
  test('BLE recognises both data services, no arbitrary advertisements', () {
    expect(RadioBle.recognized('', ['FFE0']), isTrue);
    expect(
      RadioBle.recognized('', ['0000ff30-0000-1000-8000-00805f9b34fb']),
      isTrue,
    );
    expect(RadioBle.recognized('RT-950', []), isTrue);
    expect(RadioBle.recognized('Beacon', ['180d']), isFalse);
    expect(crc16('123456789'.codeUnits), 0x31c3);
    for (final hz in [145000000, 392400000, 432006250, 430007812]) {
      expect(parseMHz(formatMHz(hz)), hz);
    }
    expect(parseMHz('392,400'), 392400000);
    expect(() => parseMHz('1x.100'), throwsFormatException);
  });
  test('decoder recovers fragmented, concatenated and corrupt packets', () {
    final valid = Packet(2, 3, 4, [5, 6]).encode();
    final bad = Uint8List.fromList(valid)..[9] = 88;
    final f = Framer();
    expect(
      f.feed([0, 0x52, 0x4c, 0x81, 1, 255, ...bad, ...valid.take(8)]),
      isEmpty,
    );
    final frames = f.feed([...valid.skip(8), ...valid]).toList();
    expect(f.damaged, 2);
    expect(frames.length, 2);
    expect(frames[1].data, [5, 6]);
    expect(() => Packet(2, 1, 1, Uint8List(131)), throwsFormatException);
  });
  test('radio requires confirmation and ignores a stale session', () async {
    final p = BenchPipe()..approve = false;
    final link = RadioLink(p, session: 123);
    addTearDown(link.close);
    expect(link.code, '000123');
    await expectLater(link.select(3), throwsA(isA<LinkError>()));
    final pending = link.handshake();
    await until(() => p.hellos == 1);
    expect(link.active, isFalse);
    p.approve = true;
    expect((await pending).memory, 2);
    p.event(Op.ended, 4, [], token: 456);
    await Future<void>.delayed(Duration.zero);
    expect(link.active, isTrue);
    expect((await link.readChannel(6))!.index, 7);
    expect(await link.readChannel(9), isNull);
    expect((await link.setVfo(1, 392400000, mode: 0)).vfo, 1);
    expect((await link.select(7)).mode, 9);
    p.event(Op.ended, 4, []);
    await until(() => !link.active);
    expect(p.active, isFalse);
  });
  test('D-STAR echo, module routing and inactive byte preservation', () {
    expect(yourCall('e'), '       E');
    expect(yourCall('_______I'), '       I');
    expect(repeater('n0call b'), 'N0CALL B');
    final c = sample(7, 'D-STAR', 9, 145500000)..bytes[103] = 39;
    final b = c.copy()
      ..route('e', 'N0CALL B', 'N0CALL G', 'A1')
      ..validate();
    expect(b.ur, '       E');
    expect(b.rpt1, 'N0CALL B');
    expect(b.rpt2, 'N0CALL G');
    expect(b.suffix, 'A1');
    expect(b.bytes[103], 39);
    expect(() => b.route('U', 'DIRECT', 'N0CALL G', ''), throwsFormatException);
    expect(
      () => b.route('123456789', 'DIRECT', 'DIRECT', ''),
      throwsFormatException,
    );
    final blank = Memory(
      990,
      2,
      Uint8List(128)..[100] = 33,
    ).initialize(146520000);
    expect(blank.bytes[100], 33);
    expect(blank.rxOnly, isTrue);
    blank.validate();
    blank.setMode(12);
    blank.flag(2, false);
    expect(blank.validate, throwsFormatException);
    blank.set32(12, 1234);
    blank.set32(16, 9);
    blank.validate();
    blank.bytes[91] = 64;
    expect(blank.validate, throwsFormatException);
    blank.setMode(8);
    blank.flag(2, false);
    blank.set32(8, 147520000);
    expect(blank.validate, throwsFormatException);
  });
  test(
    'full read, one lost ACK, approval and byte-for-byte verification',
    () async {
      final p = BenchPipe()..dropEdit = true;
      final link = await paired(p);
      addTearDown(link.close);
      final a = await link.readMemory(7);
      final b = a.copy()..route('E', '', '', '');
      final c = await link.commit(a, b);
      expect(p.saves, 1);
      expect(c.ur, '       E');
      expect(c.same(b), isTrue);
      await expectLater(link.commit(a, b), throwsA(isA<LinkError>()));
      expect(p.saves, 1);
      p.deny = true;
      final d = await link.readMemory(990);
      final e = d.initialize(145500000);
      await expectLater(link.commit(d, e), throwsA(isA<LinkError>()));
      expect(p.saves, 1);
      p.deny = false;
      p.failVerification = true;
      await expectLater(
        link.commit(d, e),
        throwsA(predicate((e) => e.toString().contains('no coincide'))),
      );
    },
  );
  test('cancel proposed memory, upload and cancel image without PTT', () async {
    final p = BenchPipe();
    final link = await paired(p);
    addTearDown(link.close);
    final a = await link.readMemory(3);
    p.approve = false;
    await expectLater(
      link.commit(a, a.copy()..text(56, 16, 'Test'), proposed: link.cancelEdit),
      throwsA(isA<LinkError>()),
    );
    expect(p.saves, 0);
    expect(p.proposed, isNull);
    final raw = Uint8List(9920);
    await link.upload(1, raw, (n) => expect(n, inInclusiveRange(0, 1)));
    expect(p.picture, raw);
    expect(p.flags, 16);
    await link.cancelImage();
    expect(p.picture, isEmpty);
    await expectLater(
      link.upload(1, raw, (n) => link.cancelImage()),
      throwsA(isA<LinkError>()),
    );
    expect(p.picture, isEmpty);
    expect(p.flags, 0);
    expect(p.commands.every((x) => x <= 11 || x >= 32 && x <= 35), isTrue);
  });
  for (final provider in Provider.values) {
    test(
      '${provider.title} rejected RPTC leaves Bluetooth ready for a clean retry',
      () async {
        final master = await LocalMaster.start();
        addTearDown(master.udp.close);
        master.registrationReply = 'MSTNAK';
        final p = BenchPipe(), vault = _TestVault();
        final app = RadioController(
          vault: vault,
          open: (_) async => p,
          discover: (found, {cancel}) async {
            found(samplePeer);
          },
        );
        addTearDown(app.dispose);
        await app.scan();
        await app.connect(app.peers.values.single);
        await until(() => !app.readingList);
        final profile = account(master.udp.port, network: provider);
        await app.startNetwork(profile, 'test-only', remember: true);
        await until(() => app.phase == NetPhase.failed && !app.locked);
        expect(app.networkMessage, contains('MSTNAK tras RPTC'));
        expect(app.online, true);
        expect(app.live, false);
        expect(p.flags, 0);
        expect(p.commands, isNot(contains(Op.internet)));
        expect(master.voice, isEmpty);
        expect(vault.writes, 0);
        master.registrationReply = null;
        await app.startNetwork(profile, 'test-only', remember: true);
        await until(() => app.live && vault.writes == 1);
        expect(app.networkMessage, isNull);
        expect(master.requests.where((c) => c == 'RPTC'), hasLength(2));
        await app.stopNetwork();
        expect(app.online, true);
        expect(app.live, false);
        expect(p.flags, 0);
      },
    );
    test(
      '${provider.title} full local bridge, PTT, incoming, and lost BLE',
      () async {
        final master = await LocalMaster.start();
        addTearDown(master.udp.close);
        final p = BenchPipe();
        final app = demo(p);
        addTearDown(app.dispose);
        await app.scan();
        await app.connect(app.peers.values.single);
        await until(() => !app.readingList);
        expect(app.channels.keys, containsAll([1, 2, 3, 4, 5, 7, 8]));
        expect(app.state, RadioState.ready);
        await app.startNetwork(
          account(master.udp.port, network: provider),
          'test-only',
        );
        await until(() => app.live);
        app.visibilityChanged(false);
        await until(() => p.commands.contains(Op.status));
        expect(app.live, isTrue);
        expect(p.flags, 1);
        expect(app.locked, isTrue);
        p.event(Op.mic, 0, Uint8List(28));
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(master.voice, isEmpty);
        p.event(Op.pressed, 0, [7]);
        for (int i = 0; i < 5; i++) {
          p.event(Op.mic, i, [7, ...List.filled(27, i + 1)]);
        }
        p.event(Op.released, 5, [7]);
        await until(() => master.voice.length == 7);
        expect(DmrFrame.parse(master.voice.first)!.header, isTrue);
        expect(DmrFrame.parse(master.voice.last)!.end, isTrue);
        for (int i = 0; i < 5; i++) {
          expect(
            DmrFrame.parse(master.voice[i + 1])!.audio,
            List.filled(27, i + 1),
          );
        }
        for (final raw in master.voice) {
          final echo = Uint8List.fromList(raw)
            ..setAll(5, raw.sublist(8, 11))
            ..setAll(8, raw.sublist(5, 8))
            ..setAll(16, idBytes(900));
          master.send(echo);
        }
        await until(() => p.audio.length == 7);
        expect(p.audio.first.op, Op.incoming);
        expect(p.audio.last.op, Op.finish);
        expect(p.audio[3].data, List.filled(27, 3));
        expect(app.losses, 0);
        app.visibilityChanged(true);
        expect(app.live, isTrue);
        p.lost.add(null);
        await until(() => !app.online);
        expect(app.phase, NetPhase.offline);
        expect(app.live, isFalse);
        expect(app.channels, isEmpty);
        expect(app.status, isNull);
      },
    );
  }
}
