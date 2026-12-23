import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:rosa_link/dmr/bursts.dart';

Uint8List hex(String s) => Uint8List.fromList([
  for (int i = 0; i < s.length; i += 2)
    int.parse(s.substring(i, i + 2), radix: 16),
]);

void main() {
  test('identical to 128 ARM bursts, including every fragment and color', () {
    final vectors =
        jsonDecode(File('test/arm_vectors.json').readAsStringSync()) as List;
    expect(vectors.length, 16);
    for (final List v in vectors) {
      final codec = DmrBursts(
        source: v[0],
        target: v[1],
        color: v[2],
        private: v[4] == 1,
      );
      expect(codec.control(), hex(v[5]));
      expect(codec.control(end: true), hex(v[6]));
      for (int n = 0; n < 6; n++) {
        final audio = hex(v[7 + n][0]);
        final raw = codec.voice(n, audio);
        expect(raw, hex(v[7 + n][1]));
        expect(DmrBursts.extractVoice(raw), audio);
      }
    }
  });
  test('invalid params fail closed', () {
    expect(
      () => DmrBursts(source: 0, target: 1, color: 1, private: false),
      throwsArgumentError,
    );
    expect(() => DmrBursts.extractVoice(Uint8List(32)), throwsFormatException);
  });
}
