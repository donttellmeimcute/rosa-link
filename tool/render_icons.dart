// SPDX-License-Identifier: GPL-3.0-or-later
// flutter test tool/render_icons.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:rosa_link/views/mark.dart';

Future<void> render(
  String where,
  int n, {
  bool launcher = true,
  bool foreground = false,
}) async {
  final recorder = ui.PictureRecorder(),
      bounds = ui.Rect.fromLTWH(0, 0, n.toDouble(), n.toDouble());
  final canvas = ui.Canvas(recorder, bounds);
  if (foreground) {
    canvas.translate(n * .21, n * .21);
    canvas.scale(.58);
  }
  SignalMark(
    const ui.Color(0xff981442),
    const ui.Color(0xfffff4f8),
    icon: launcher,
  ).paint(canvas, bounds.size);
  final picture = recorder.endRecording(), frame = await picture.toImage(n, n);
  final bytes = (await frame.toByteData(
    format: ui.ImageByteFormat.rawStraightRgba,
  ))!;
  var output = img.Image.fromBytes(
    width: n,
    height: n,
    bytes: bytes.buffer,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  if (launcher) output = output.convert(numChannels: 3);
  File(where)
    ..createSync(recursive: true)
    ..writeAsBytesSync(img.encodePng(output));
  frame.dispose();
  picture.dispose();
}

void main() {
  test('Render Rosa launcher and startup glyphs', () async {
    const dir = 'ios/Runner/Assets.xcassets', app = '$dir/AppIcon.appiconset';
    final sizes =
        jsonDecode(File('$app/Contents.json').readAsStringSync())['images']
            as List;
    for (final s in sizes) {
      final px =
          (double.parse(s['size'].split('x').first) * int.parse(s['scale'][0]))
              .round();
      await render('$app/${s['filename']}', px);
    }
    for (int i = 1; i <= 3; i++) {
      await render(
        '$dir/LaunchImage.imageset/LaunchImage${i == 1 ? '' : '@${i}x'}.png',
        76 * i,
        launcher: false,
      );
    }
    const res = 'android/app/src/main/res';
    for (final e in const {
      'mdpi': 48,
      'hdpi': 72,
      'xhdpi': 96,
      'xxhdpi': 144,
      'xxxhdpi': 192,
    }.entries) {
      await render('$res/mipmap-${e.key}/ic_launcher.png', e.value);
      await render(
        '$res/drawable-${e.key}/mark.png',
        e.value * 3 ~/ 2,
        launcher: false,
      );
      await render(
        '$res/drawable-${e.key}/rosa_foreground.png',
        e.value * 9 ~/ 4,
        launcher: false,
        foreground: true,
      );
    }
  });
}
