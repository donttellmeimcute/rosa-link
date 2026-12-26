// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:ui' as ui;
import 'package:rosa_link/main.dart';
import 'package:rosa_link/radio/memory.dart';
import 'package:rosa_link/radio/protocol.dart' show Op;
import 'package:rosa_link/views/appearance.dart';
import 'package:rosa_link/views/design.dart';
import 'package:rosa_link/views/editor.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:rosa_link/views/pair.dart';
import 'bench.dart';

final path = Platform.environment['ROSA_SCREENSHOTS'];
Future<void> frame(WidgetTester t, String name) async {
  if (path == null) return;
  await t.pump();
  final b = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('capture')),
  );
  await t.runAsync(() async {
    final out = await b.toImage(
      pixelRatio: Platform.environment.containsKey("ROSA_HD") ? 2 : 1,
    );
    final bytes = await out.toByteData(format: ui.ImageByteFormat.png);
    File('$path/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    out.dispose();
  });
}

Future<void> tap(WidgetTester t, String s) async {
  if (find.text(s).evaluate().isEmpty) {
    await t.scrollUntilVisible(
      find.text(s),
      240,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 12,
    );
  }
  final a = find.text(s).last;
  await t.ensureVisible(a);
  await t.pump();
  await t.tap(a);
  await t.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 6),
  );
}

Future<void> screen(WidgetTester t, Size size, double scale) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(() {
    t.view.resetDevicePixelRatio();
    t.view.resetPhysicalSize();
    t.platformDispatcher.clearTextScaleFactorTestValue();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final sdk = Platform.environment['FLUTTER_ROOT'];
    final folder = '$sdk/bin/cache/artifacts/material_fonts';
    final fonts =
        Platform.environment['ROSA_FONT'] ??
        (File('$folder/Roboto-Regular.ttf').existsSync()
            ? '$folder/Roboto-Regular.ttf;$folder/Roboto-Bold.ttf'
            : null);
    if (fonts != null) {
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
      for (final name in [
        'Roboto',
        'Segoe UI',
        '.SF Pro Text',
        '.SF Pro Display',
      ]) {
        final loader = FontLoader(name);
        for (final f in fonts.split(';')) {
          loader.addFont(
            Future.value(ByteData.sublistView(File(f).readAsBytesSync())),
          );
        }
        await loader.load();
      }
    }
  });
  test('settings and license page use the current release version', () {
    final release = RegExp(
      r'^version: (\S+)\+(\d+)$',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync().replaceAll('\r', ''))!;
    expect(releaseVersion, '${release[1]} (${release[2]})');
  });

  test('Genderfluid keeps five stripes and legible labels', () async {
    FlutterSecureStorage.setMockInitialValues({
      'rosa.appearance.v1': 'unknown',
    });
    expect(await RosaTheme.restore(), RosaTheme.light);
    for (final choice in RosaTheme.values) {
      expect(await choice.remember(), isTrue);
      expect(await RosaTheme.restore(), choice);
    }
    expect(GenderfluidFlag.stripes.map((c) => c.toARGB32()), [
      0xffff75a2,
      0xffffffff,
      0xffbe18d6,
      0xff000000,
      0xff333ebd,
    ]);
    final palette = makeTheme(
      Brightness.dark,
      genderfluid: true,
    ).extension<InkSet>()!;
    expect(palette.genderfluid, isTrue);
    for (final (a, b) in [
      for (final fg in [
        palette.ink,
        palette.soft,
        palette.brand,
        palette.ok,
        palette.danger,
      ])
        for (final bg in [palette.surface, palette.paper, palette.tint])
          (fg, bg),
      (palette.brand, palette.onBrand),
    ]) {
      final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
      expect(x > y ? x / y : y / x, greaterThanOrEqualTo(4.5));
    }
  });

  for (final size in [const Size(393, 852), const Size(320, 640)]) {
    testWidgets('Genderfluid setting, radio and DMR at ${size.width}', (
      t,
    ) async {
      FlutterSecureStorage.setMockInitialValues({});
      await screen(t, size, size.width < 360 ? 1.3 : 1);
      final p = BenchPipe()..firmware = '1.50e';
      final app = demo(p);
      addTearDown(app.dispose);
      await t.pumpWidget(
        RepaintBoundary(
          key: const Key('capture'),
          child: RosaLink(station: app),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(GenderfluidFlag), findsNothing);
      await t.tap(find.byTooltip('Ajustes'));
      await t.pumpAndSettle();
      await tap(t, 'Rosa claro');
      await tap(t, 'Genderfluid');
      expect(find.byType(GenderfluidFlag), findsOneWidget);
      expect(await RosaTheme.restore(), RosaTheme.genderfluid);
      final selected = t.element(find.byType(GenderfluidFlag)).colors;
      expect(selected.genderfluid, isTrue);
      expect(selected.paper, Colors.black);
      await frame(t, '11-Genderfluid-pair-${size.width.toInt()}');
      await tap(t, 'Buscar por Bluetooth');
      await tap(t, 'RT-950 Pro');
      expect(app.online, isTrue);
      await frame(t, '11-Genderfluid-radio-${size.width.toInt()}');
      await tap(t, 'DMR');
      await frame(t, '11-Genderfluid-DMR-${size.width.toInt()}');
      await t.tap(find.byTooltip('Ajustes'));
      await t.pumpAndSettle();
      await tap(t, 'Genderfluid');
      await tap(t, 'Oscuro');
      expect(find.byType(GenderfluidFlag), findsNothing);
      expect(await RosaTheme.restore(), RosaTheme.dark);
      expect(app.online, isTrue);
      expect(p.audio, isEmpty);
      app.disconnect();
      await t.pump();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('Waterfall modal and pause', (t) async {
    await screen(t, const Size(393, 852), 1);
    final p = BenchPipe()..firmware = '1.50d';
    final app = demo(p);
    addTearDown(app.dispose);
    await t.pumpWidget(
      RepaintBoundary(
        key: const Key('capture'),
        child: RosaLink(station: app),
      ),
    );
    await t.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 6),
    );
    expect(find.byType(PairPage), findsOneWidget);
    await tap(t, 'Buscar por Bluetooth');
    await tap(t, 'RT-950 Pro');
    await t.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 6),
    );
    expect(app.online, isTrue);
    expect(app.channels.length, 7);
    await tap(t, 'VFO A');
    await tap(t, 'Frecuencia y modo');
    await t.enterText(find.byType(TextField).last, '392,400');
    await tap(t, 'Aplicar en VFO A');
    expect(app.status!.rx, 392400000);

    await tap(t, 'Cascada RF');
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('−125'), findsOneWidget);
    expect(find.textContaining('Pico'), findsOneWidget);
    await tap(t, '25 kHz');
    await t.pump(const Duration(milliseconds: 400));
    await tap(t, 'Pausar y escuchar');
    expect(find.text('Reanudar barrido'), findsOneWidget);
    final requests = p.commands.where((op) => op == Op.waterfall).length;
    await t.pump(const Duration(milliseconds: 750));
    expect(p.commands.where((op) => op == Op.waterfall).length, requests);
    await t.tap(find.byTooltip('Cerrar cascada'));
    await t.pumpAndSettle();
    expect(find.text('Cascada RF'), findsOneWidget);
    app.disconnect();
    await t.pump();
    await t.pumpAndSettle();
  });
  testWidgets('search, link, tune an exact VFO, memories and screens', (
    t,
  ) async {
    await screen(t, const Size(393, 852), 1);
    final p = BenchPipe(), app = demo(p);
    addTearDown(app.dispose);
    await t.pumpWidget(
      RepaintBoundary(
        key: const Key('capture'),
        child: RosaLink(station: app),
      ),
    );
    await t.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 6),
    );
    expect(find.byType(PairPage), findsOneWidget);
    await frame(t, '01-Enlace');
    await tap(t, 'Buscar por Bluetooth');
    await tap(t, 'RT-950 Pro');
    await t.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 6),
    );
    expect(app.online, isTrue);
    expect(app.channels.length, 7);
    await frame(t, '02-Radio');
    await tap(t, 'VFO A');
    await tap(t, 'Frecuencia y modo');
    await t.enterText(find.byType(TextField).last, '392,400');
    await tap(t, 'Aplicar en VFO A');
    expect(app.status!.rx, 392400000);
    await t.ensureVisible(find.byTooltip('Subir un paso'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Subir un paso'));
    await t.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 6),
    );
    expect(app.status!.rx, 392412500);
    await t.drag(find.byType(ListView).first, const Offset(0, 400));
    await t.pumpAndSettle();
    await frame(t, '03-VFO');
    await tap(t, 'Canales');
    await frame(t, '04-Canales');
    final edit = find.byTooltip('Editar canal 7');
    await t.ensureVisible(edit);
    await t.tap(edit);
    await t.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 6),
    );
    expect(find.byType(MemoryEditor), findsOneWidget);
    await tap(t, 'Eco');
    await frame(t, '05-DSTAR');
    await tap(t, 'Revisar cambios');
    await frame(t, '06-Revisar');
    await tap(t, 'Enviar a la Radtel');
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 6),
    );
    expect(p.records[7]!.ur, '       E');
    expect(p.saves, 1);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 6),
    );
    await tap(t, 'DMR');
    await frame(t, '07-Hotspot');
    await tap(t, 'TGIF');
    expect(find.text('TGIF'), findsOneWidget);
    await tap(t, 'SSTV');
    await frame(t, '08-SSTV');
    await tap(t, 'PD120');
    await t.tap(find.byTooltip('Ajustes'));
    await t.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 6),
    );
    await frame(t, '09-Ajustes');
    t.state<NavigatorState>(find.byType(Navigator)).pop();
    await t.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 6),
    );
    app.disconnect();
    await t.pump();
    await t.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 6),
    );
    expect(find.text('Enlazar radio'), findsOneWidget);
  });
  testWidgets('split, power and simplex preserve routed D-STAR records', (
    t,
  ) async {
    await screen(t, const Size(393, 852), 1);
    final p = BenchPipe()..firmware = '1.47t';
    final app = demo(p);
    addTearDown(app.dispose);
    // This older codeplug stores lower-case ASCII and an unpadded suffix.
    final old = p.records[7]!
      ..route('E', 'N0TEST B', 'N0TEST G', 'AB')
      ..text(36, 10, 'n0test')
      ..text(72, 16, 'n0test bn0test g', pad: true)
      ..text(92, 4, 'ab')
      ..flag(16, true)
      ..bytes[101] = 99;
    await t.pumpWidget(
      RepaintBoundary(
        key: const Key('capture'),
        child: RosaLink(station: app),
      ),
    );
    await t.pumpAndSettle();
    await app.connect(samplePeer);
    await t.pumpAndSettle();
    await tap(t, 'Canales');
    Future<void> edit() async {
      final button = find.byTooltip('Editar canal 7');
      await t.ensureVisible(button);
      await t.tap(button);
      await t.pumpAndSettle();
    }

    Finder frequency(String label) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == label,
    );
    await edit();
    expect(frequency('TX en MHz'), findsNothing);
    await tap(t, 'Separar RX y TX');
    await t.enterText(frequency('TX en MHz'), '144,90001');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    final power = find.ancestor(
      of: find.text('Baja'),
      matching: find.byType(DropdownButtonFormField<int>),
    );
    await Scrollable.ensureVisible(t.element(power), alignment: .45);
    await t.pumpAndSettle();
    await t.tap(power);
    await t.pumpAndSettle();
    await t.tap(find.text('Media').last);
    await t.pumpAndSettle();
    await frame(t, '07-Repetidor');
    await tap(t, 'Revisar cambios');
    expect(find.text('144.90001 MHz · Media'), findsOneWidget);
    expect(p.saves, 0);
    await tap(t, 'Enviar a la Radtel');
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    final expected = old.copy()
      ..set32(8, 144900010)
      ..bytes[2] = 1;
    expect(p.records[7]!.bytes, expected.bytes);
    expect(app.channels[7]!.tx, expected.tx);
    expect(app.channels[7]!.power, 1);
    await edit();
    await t.enterText(frequency('RX en MHz'), '145.0125');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await tap(t, 'Separar RX y TX');
    expect(frequency('TX en MHz'), findsNothing);
    await tap(t, 'Revisar cambios');
    expect(find.text('145.0125 MHz · Media'), findsOneWidget);
    await frame(t, '08-Simplex');
    await tap(t, 'Enviar a la Radtel');
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expected
      ..set32(4, 145012500)
      ..set32(8, 145012500);
    expect(p.records[7]!.bytes, expected.bytes);
    expect(p.saves, 2);
    app.disconnect();
    await t.pumpAndSettle();
  });
  for (final (size, scale) in [
    (const Size(320, 568), 1.0),
    (const Size(375, 812), 2.0),
    (const Size(1024, 768), 1.0),
  ]) {
    testWidgets('usable navigation and editor $size text $scale', (t) async {
      await screen(t, size, scale);
      final p = BenchPipe(), app = demo(p);
      addTearDown(app.dispose);
      await t.pumpWidget(
        RepaintBoundary(
          key: const Key('capture'),
          child: RosaLink(station: app, initialTheme: RosaTheme.dark),
        ),
      );
      await t.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 6),
      );
      await app.connect(samplePeer);
      await t.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 6),
      );
      expect(app.online, isTrue);
      await frame(t, '10-Oscuro-${size.width.toInt()}');
      await tap(t, 'DMR');
      await tap(t, 'Servidor y conexión');
      await tap(t, 'SSTV');
      await tap(t, 'Canales');
      final filter = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Nombre, MHz o modo',
      );
      await t.enterText(filter, '432,000');
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      expect(find.text('TX 432.000 MHz'), findsOneWidget);
      expect(find.text('1 coincidencia'), findsOneWidget);
      expect(find.byTooltip('Editar canal 1'), findsNothing);
      await frame(t, '11-Filtro-TX-${size.width.toInt()}');
      await t.ensureVisible(find.byTooltip('Editar canal 2'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Editar canal 2'));
      await t.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 6),
      );
      expect(find.text('Editar canal'), findsOneWidget);
      t.state<NavigatorState>(find.byType(Navigator)).pop();
      await t.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 6),
      );
      app.disconnect();
      await t.pump();
      await t.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 6),
      );
    });
  }
  testWidgets(
    'BrandMeister chooses ODTP and clears the key on protocol or host change',
    (t) async {
      await screen(t, const Size(390, 844), 1);
      final p = BenchPipe(), app = demo(p);
      await t.pumpWidget(RosaLink(station: app));
      await t.pumpAndSettle();
      await tap(t, 'Buscar por Bluetooth');
      await tap(t, 'RT-950 Pro');
      await tap(t, 'DMR');
      expect(
        find.textContaining('3102  ·  ODTP  ·  UDP 54006'),
        findsOneWidget,
      );
      await tap(t, 'Servidor y conexión');
      Finder field(String label) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
      String value(String label) =>
          t.widget<TextField>(field(label)).controller!.text;
      expect(value('Puerto UDP'), '54006');
      expect(field('Sufijo ESSID'), findsNothing);
      expect(find.text('Ranura'), findsNothing);
      expect(value('ID destino'), '9990');
      await t.enterText(field('Clave de hotspot'), 'test-only');
      await tap(t, 'Terminal ODTP');
      await tap(t, 'Homebrew');
      expect(value('Puerto UDP'), '62031');
      expect(value('Sufijo ESSID'), '07');
      expect(value('Clave de hotspot'), isEmpty);
      await tap(t, 'Restablecer servidor');
      expect(value('Puerto UDP'), '54006');
      await t.enterText(field('Clave de hotspot'), 'test-only');
      await t.enterText(field('Servidor'), 'test.invalid');
      await t.pumpAndSettle();
      expect(value('Clave de hotspot'), isEmpty);
      FocusManager.instance.primaryFocus?.unfocus();
      Scrollable.of(
        t.element(find.text('Servidor y conexión')),
      ).position.jumpTo(0);
      await t.pumpAndSettle();
      await tap(t, 'TGIF');
      expect(value('Servidor'), 'tgif.network');
      expect(value('Puerto UDP'), '62031');
      expect(field('Sufijo ESSID'), findsOneWidget);
      await tap(t, 'BrandMeister');
      expect(value('Servidor'), '3102.master.brandmeister.network');
      expect(value('Puerto UDP'), '54006');
      expect(value('Clave de hotspot'), isEmpty);
      app.disconnect();
      await t.pump();
      await t.pumpAndSettle();
    },
  );
  testWidgets('all native modes can open without modifying the profile', (
    t,
  ) async {
    await screen(t, const Size(390, 844), 1);
    final p = BenchPipe(), app = demo(p);
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    app.connect(samplePeer);
    await t.pump();
    await t.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 6),
    );
    for (int i = 0; i < modeNames.length; i++) {
      final r = sample(9, 'Test', i, 145500000)..flag(2, true);
      await t.pumpWidget(
        MaterialApp(home: MemoryEditor(app, r, key: ValueKey(i))),
      );
      await t.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 6),
      );
      expect(find.text('Editar canal'), findsOneWidget);
    }
    expect(p.saves, 0);
    await t.pumpWidget(const SizedBox());
    app.dispose();
  });
}
