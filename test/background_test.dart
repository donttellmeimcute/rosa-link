// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rosa_link/main.dart';
import 'package:rosa_link/radio/protocol.dart';
import 'package:rosa_link/sstv/picture.dart';
import 'bench.dart';

void main() {
  for (final target in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'SSTV survives background, suspension notifications and resume on $target',
      (t) async {
        const service = MethodChannel('rosa/radio_session');
        final native = <String>[];
        final messenger = t.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(service, (call) async {
          native.add(call.method);
          return call.method == 'renew' ? true : null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(service, null));
        final p = BenchPipe()..index = 1;
        final app = demo(p);
        addTearDown(app.dispose);
        await t.pumpWidget(RosaLink(station: app, choose: () async => null));
        expect(native, isEmpty);
        await app.connect(samplePeer);
        await t.pumpAndSettle();
        expect(app.photoReady, isTrue);
        final photo = AirPicture(
          PictureMode.robot,
          Uint8List(2400),
          Uint8List(0),
        );
        var paused = false;
        void pauseInFlight() {
          if (paused || !app.uploading || app.progress <= 0) return;
          paused = true;
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        }

        app.addListener(pauseInFlight);
        await app.upload(photo);
        app.removeListener(pauseInFlight);
        expect(paused, isTrue);
        expect(app.status!.staged, isTrue);
        expect(p.picture, photo.payload);
        expect(p.commands, isNot(contains(Op.goodbye)));
        // Exercise the same progress states the peripheral reports after # and PTT.
        p.flags = 32;
        for (int i = 0; i < 35; i++) {
          await t.pump(const Duration(milliseconds: 1800));
        }
        expect(app.status!.sending, isTrue);
        expect(p.commands.where((v) => v == Op.status).length, greaterThan(30));
        expect(p.finish, 0);
        expect(p.hellos, 1);
        if (target == TargetPlatform.android) {
          expect(native.where((v) => v == 'start'), hasLength(1));
          expect(native.where((v) => v == 'renew'), hasLength(4));
        } else {
          expect(native, isEmpty);
        }
        p.flags = 0;
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        expect(app.online, isTrue);
        expect(app.imageBusy, isFalse);
        expect(p.hellos, 1);
        p.lost.add(null);
        await t.pumpAndSettle();
        expect(app.online, isFalse);
        if (target == TargetPlatform.android) expect(native.last, 'stop');
        final count = native.length;
        await t.pump(const Duration(seconds: 46));
        expect(native, hasLength(count));
        expect(p.hellos, 1);
      },
      variant: TargetPlatformVariant({target}),
    );
  }
  testWidgets('a real engine detach ends the radio session', (t) async {
    final p = BenchPipe();
    final app = demo(p);
    addTearDown(app.dispose);
    await t.pumpWidget(RosaLink(station: app, choose: () async => null));
    await app.connect(samplePeer);
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    await t.pump();
    expect(p.finish, 1);
    expect(app.online, isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
  });
}
