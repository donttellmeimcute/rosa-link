// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';
import 'dart:typed_data';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:rosa_link/sstv/picture.dart';

void main() {
  for (final mode in PictureMode.values) {
    test(
      '${mode.title} encodes full-size 8 bars, odd crop and real preview',
      () {
        final w = mode.width, h = mode.height;
        final s = img.Image(width: w, height: h);
        const colors = [
          0xffffff,
          0xff0000,
          0x00ff00,
          0x0000ff,
          0xffff00,
          0x00ffff,
          0xff00ff,
          0,
        ];
        for (int y = 0; y < h; y++) {
          for (int x = 0; x < w; x++) {
            final v = colors[x * 8 ~/ w];
            s.setPixelRgb(x, y, v >> 16, (v >> 8) & 255, v & 255);
          }
        }
        final pic = preparePicture(
          PhotoInput(s.getBytes(order: img.ChannelOrder.rgba), w, h, mode),
        );
        final q = img.decodePng(pic.preview)!;
        expect(q.width, w);
        expect(q.height, h);
        for (final y in [0, h - 1]) {
          for (int i = 0; i < 8; i++) {
            final p = q.getPixel(w * (2 * i + 1) ~/ 16, y), v = colors[i];
            expect((p.r - (v >> 16)).abs(), lessThanOrEqualTo(3));
            expect((p.g - ((v >> 8) & 255)).abs(), lessThanOrEqualTo(3));
            expect((p.b - (v & 255)).abs(), lessThanOrEqualTo(3));
          }
        }
        expect(
          pic.payload.length,
          inInclusiveRange(mode.minLength, maxPictureBytes),
        );
        final output = Platform.environment['ROSA_TEST_VECTORS'];
        if (output != null) {
          File('$output/${mode.name}.rl').writeAsBytesSync(pic.payload);
        }
        final visible = preparePicture(
          PhotoInput(
            s.getBytes(order: img.ChannelOrder.rgba),
            w,
            h,
            mode,
            label: 'N0CALL',
          ),
        );
        expect(visible.payload, isNot(orderedEquals(pic.payload)));
        if (output != null) {
          File(
            '$output/${mode.name}-label.rl',
          ).writeAsBytesSync(visible.payload);
        }
      },
    );
    test('${mode.title} fits and crops portraits with a hard byte ceiling', () {
      final r = Random(73),
          rgba = Uint8List.fromList(
            List.generate(
              397 * 601 * 4,
              (i) => i % 4 == 3 ? 255 : r.nextInt(256),
            ),
          );
      for (final fit in [false, true]) {
        final a = preparePicture(
          PhotoInput(rgba, 397, 601, mode, cover: fit, x: 1, y: 0),
        );
        expect(
          a.payload.length,
          inInclusiveRange(mode.minLength, maxPictureBytes),
        );
        final preview = decodeRaster(mode, a.payload);
        expect(preview.width, mode.width);
        final edge = preview.getPixel(3, 6);
        if (!fit) expect(edge.r, closeTo(35, 4));
        expect(
          () => decodeRaster(mode, a.payload.sublist(0, a.payload.length - 1)),
          throwsFormatException,
        );
        final output = Platform.environment['ROSA_TEST_VECTORS'];
        if (output != null && fit) {
          File('$output/${mode.name}-noise.rl').writeAsBytesSync(a.payload);
        }
      }
    });
    test('${mode.title} rejects incorrect size and malformed coefficients', () {
      final raw = Uint8List(mode.minLength + 2)..[0] = 128;
      expect(() => decodeRaster(mode, raw), throwsFormatException);
      expect(() => decodeRaster(mode, Uint8List(5)), throwsFormatException);
    });
  }
}
