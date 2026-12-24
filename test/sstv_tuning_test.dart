// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rosa_link/main.dart';
import 'package:rosa_link/radio/link.dart';
import 'package:rosa_link/radio/protocol.dart';
import 'package:rosa_link/sstv/picture.dart';
import 'bench.dart';

void main() {
  for (final mode in PictureMode.values) {
    test(
      'SSTV ${mode.title} from digital memory and back, including hidden VFO',
      () async {
        final pipe = BenchPipe()
          ..index = 1
          ..frequency = 146520000
          ..mode = 4;
        pipe.records[1] = sample(1, 'Digital', 8, 145000000);
        final app = demo(pipe);
        addTearDown(app.dispose);
        final original = pipe.records[1]!.bytes.toList();
        await app.connect(samplePeer);
        expect(app.photoReady, isFalse);
        await app.prepareFm(145000000);
        expect(app.photoReady, isTrue);
        expect(app.photoSource!.memory, 1);
        expect(pipe.mode, 0);
        expect(pipe.frequency, 145000000);
        expect(pipe.picture, isEmpty);
        final photo = preparePicture(
          PhotoInput(Uint8List.fromList([18, 31, 255, 255]), 1, 1, mode),
        );
        await app.upload(photo);
        expect(app.message, isNull);
        expect(app.status!.staged, isTrue);
        expect(pipe.picture, photo.payload);
        expect(app.status!.sending, isFalse);
        expect(app.locked, isTrue);
        await app.cancelImage();
        await app.restoreTuning();
        expect(pipe.flags, 0);
        expect(app.status!.memory, 1);
        expect(app.status!.mode, 8);
        expect(pipe.frequency, 146520000);
        expect(pipe.mode, 4);
        expect(pipe.records[1]!.bytes, original);
        expect(app.photoSource, isNull);
        expect(
          pipe.commands.toSet().difference({
            Op.hello,
            Op.status,
            Op.channel,
            Op.vfo,
            Op.memory,
            Op.image,
            Op.pixels,
            Op.prepare,
            Op.cancel,
          }),
          isEmpty,
        );
        await app.disconnect();
      },
    );
  }
  test(
    'invalid, offset, stale, and radio-rejected targets never send pixels',
    () async {
      final pipe = BenchPipe()..offset = 600000;
      final app = demo(pipe);
      addTearDown(app.dispose);
      await app.connect(samplePeer);
      for (final hz in [143999990, 145000001, 148000000, 430000000]) {
        await expectLater(app.prepareFm(hz), throwsFormatException);
      }
      expect(pipe.commands, isNot(contains(Op.vfo)));
      await expectLater(app.prepareFm(145000000), throwsA(isA<LinkError>()));
      expect(app.photoReady, isFalse);
      await app.restoreTuning();
      expect(app.status!.memory, 2);
      pipe.offset = 0;
      await app.prepareFm(145000000);
      final image = AirPicture(PictureMode.pd, Uint8List(9920), Uint8List(0));
      pipe.frequency = 145100000;
      await app.upload(image);
      expect(pipe.commands, isNot(contains(Op.image)));
      pipe.imageError = 9;
      await app.upload(image);
      expect(app.message, contains('128 s'));
      expect(app.message, contains('PD120'));
      expect(pipe.commands, isNot(contains(Op.pixels)));
      expect(app.locked, isFalse);
      await app.disconnect();
      expect(app.photoSource, isNull);
    },
  );
  test(
    'a receive-only FM memory cannot upload, even when status reports simplex',
    () async {
      final pipe = BenchPipe()..index = 1;
      pipe.records[1]!.flag(2, true);
      final app = demo(pipe);
      addTearDown(app.dispose);
      await app.connect(samplePeer);
      while (app.readingList) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(app.current!.tx, 0);
      expect(app.photoReady, isFalse);
      await app.upload(
        AirPicture(PictureMode.robot, Uint8List(2400), Uint8List(0)),
      );
      expect(pipe.commands, isNot(contains(Op.image)));
      await app.disconnect();
    },
  );

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'SSTV tunes from YSF and restores it on $platform',
      (t) async {
        final pipe = BenchPipe()..index = 1;
        pipe.records[1] = sample(1, 'Digital', 8, 145000000);
        final app = demo(pipe);
        addTearDown(app.dispose);
        await t.pumpWidget(RosaLink(station: app, choose: () async => null));
        await app.connect(samplePeer);
        await t.pumpAndSettle();
        Future<void> tap(String text) async {
          final f = find.text(text);
          if (f.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              f,
              200,
              scrollable: find.byType(Scrollable).first,
            );
          }
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        await tap('SSTV');
        await t.scrollUntilVisible(
          find.text('Preparar FM en VFO A'),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          t.widget<TextField>(find.byType(TextField)).controller!.text,
          '145.000',
        );
        await tap('Preparar FM en VFO A');
        expect(app.photoReady, isTrue);
        expect(find.text('Pasar a la Radtel'), findsOneWidget);
        await tap('Volver al canal 01 · YSF DN');
        expect(pipe.index, 1);
        await tap('Radio');
        await tap('Desconectar para usar el PTT');
        expect(pipe.finish, 1);
        expect(find.textContaining('pulsa Back en la Radtel'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
      variant: TargetPlatformVariant(<TargetPlatform>{platform}),
    );
  }
}
