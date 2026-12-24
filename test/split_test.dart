// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter_test/flutter_test.dart';
import 'package:rosa_link/radio/link.dart';
import 'package:rosa_link/radio/memory.dart';
import 'package:rosa_link/radio/protocol.dart';
import 'bench.dart';

const conventional = [0, 4, 5, 6, 7, 8, 9, 10, 11, 12];

Memory channel(int mode, int rx, int tx) {
  final row = sample(1, 'Test', mode, rx)
    ..set32(8, tx)
    ..flag(16, true)
    ..bytes[100] = 42;
  if ([5, 6, 7, 11, 12].contains(mode)) {
    row
      ..set32(12, 1234)
      ..set32(16, 9);
  }
  if (mode == 9) row.route('E', 'N0TEST B', 'N0TEST G', 'ABC');
  return row;
}

void main() {
  test('only a known capable firmware enables new repeater modes', () {
    for (final version in [
      null,
      '',
      'dev',
      '1.47',
      '1.46z',
      '1.47r',
      '1.47s1',
    ]) {
      for (final mode in [4, 7, 8, 9, 10]) {
        final split = channel(mode, 145500000, 144900000);
        expect(() => split.validate(firmware: version), throwsFormatException);
        split.set32(8, split.rx);
        split.validate(firmware: version);
      }
      for (final mode in [0, 5, 6, 11, 12]) {
        channel(mode, 430000000, 432000000).validate(firmware: version);
      }
    }
    for (final version in ['1.47t', '1.47t1', '1.47u', '1.48', '1.100']) {
      expect(hasExtendedSplits(version), isTrue);
    }
  });

  test('both repeater legs are in one calibrated band on a 10 Hz grid', () {
    for (final mode in conventional) {
      for (final (rx, tx) in [
        (136000000, 174000000),
        (480000000, 400000000),
        (430006250, 432000010),
      ]) {
        channel(mode, rx, tx).validate(firmware: '1.47t');
      }
      for (final (rx, tx) in [
        (145500000, 430000000),
        (430000000, 145500000),
        (220000000, 145500000),
        (300000000, 145500000),
        (480000010, 470000000),
        (430000000, 480000010),
        (145500000, 135999990),
        (145500001, 144900000),
        (145500000, 144900001),
      ]) {
        expect(
          () => channel(mode, rx, tx).validate(firmware: '1.47t'),
          throwsFormatException,
          reason: '${modeName(mode)} RX $rx TX $tx',
        );
      }
    }
    for (final mode in [1, 2, 3]) {
      final r = channel(mode, 145500000, 145500000);
      expect(() => r.validate(firmware: '1.47t'), throwsFormatException);
      r.flag(2, true);
      r.validate(firmware: '1.47t');
    }
    final rxOnly = channel(0, 300000000, 0)..flag(2, true);
    rxOnly.validate(firmware: '1.47t');
    expect(rxOnly.tx, 0);
    final exact = channel(8, 145500001, 145500001);
    exact.validate(firmware: '1.47t');
    expect(exact.tx, 145500001);
    exact.bytes[2] = 3;
    expect(() => exact.validate(firmware: '1.47t'), throwsFormatException);
  });

  test(
    'a proposal is checked against the BLE handshake and fresh memory',
    () async {
      final p = BenchPipe()..firmware = '1.47s';
      final link = await paired(p);
      addTearDown(link.close);
      final r = await link.readMemory(7);
      final split = r.copy()..set32(8, 144900000);
      split.validate(firmware: '1.47t');
      await expectLater(link.commit(r, split), throwsFormatException);
      expect(p.commands, isNot(contains(Op.propose)));
      final old = await link.readMemory(2);
      p.records[2]!.bytes[2] = 1;
      final power = old.copy()..bytes[2] = 2;
      await expectLater(link.commit(old, power), throwsA(isA<LinkError>()));
      expect(p.commands, isNot(contains(Op.propose)));
    },
  );

  test(
    'round trip only changes power and TX in all conventional modes',
    () async {
      final p = BenchPipe()..firmware = '1.47t';
      final link = await paired(p);
      addTearDown(link.close);
      for (final mode in conventional) {
        p.records[1] = channel(mode, 145500000, 145500000);
        final r = await link.readMemory(1);
        final next = r.copy()
          ..set32(8, parseMHz('144,90001'))
          ..bytes[2] = mode % 3;
        final saved = await link.commit(r, next);
        final expected = r.bytes.toList()
          ..setAll(8, le32(144900010))
          ..[2] = mode % 3;
        expect(saved.bytes, expected);
        expect(p.records[1]!.bytes, expected);
        expect(saved.lockout, isTrue);
        expect(saved.generation, isNot(r.generation));
      }
      expect(p.saves, conventional.length);
    },
  );
}
