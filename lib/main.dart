// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:image_picker/image_picker.dart';
import 'controller.dart';
import 'device/background.dart';
import 'views/appearance.dart';
import 'views/design.dart';
import 'views/mark.dart';
import 'views/memories.dart';
import 'views/pair.dart';
import 'views/radio.dart';
import 'views/hotspot.dart';
import 'views/sstv.dart';

const releaseVersion = '0.1.0 (11)';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(RosaLink(initialTheme: await RosaTheme.restore()));
}

class RosaLink extends StatefulWidget {
  const RosaLink({
    super.key,
    this.station,
    this.choose,
    this.initialTheme = RosaTheme.light,
  });
  final RadioController? station;
  final Future<XFile?> Function()? choose;
  final RosaTheme initialTheme;
  @override
  State<RosaLink> createState() => _RosaLinkState();
}

class _RosaLinkState extends State<RosaLink> with WidgetsBindingObserver {
  late final app = widget.station ?? RadioController();
  late RosaTheme mode = widget.initialTheme;

  Future<void> selectTheme(RosaTheme next) async {
    setState(() => mode = next);
    if (!await next.remember() && mounted && mode == next) {
      app.tell('El tema se aplicó solo a esta sesión.');
    }
  }

  late final background = RadioBackground(() {
    if (mounted && app.online) {
      app.tell(
        'El sistema no pudo mantener el servicio Bluetooth. Deja la app visible.',
      );
    }
  });
  bool visible = true;
  void syncSession() =>
      background.sync(online: app.online, foreground: visible);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    app.addListener(syncSession);
    syncSession();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    visible = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.detached) {
      app.disconnect();
    } else if (state == AppLifecycleState.paused || visible) {
      app.visibilityChanged(visible);
      syncSession();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    app.removeListener(syncSession);
    background.stop();
    if (widget.station == null) app.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Rosa Link',
    theme: makeTheme(Brightness.light),
    darkTheme: makeTheme(
      Brightness.dark,
      genderfluid: mode == RosaTheme.genderfluid,
    ),
    themeMode: mode.mode,
    locale: const Locale('es', 'MX'),
    supportedLocales: const [Locale('es', 'MX')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: _Home(
      app: app,
      choose: widget.choose,
      mode: mode,
      change: selectTheme,
    ),
  );
}

class _Home extends StatefulWidget {
  const _Home({
    required this.app,
    required this.mode,
    required this.change,
    this.choose,
  });
  final RadioController app;
  final Future<XFile?> Function()? choose;
  final ValueChanged<RosaTheme> change;
  final RosaTheme mode;
  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  int tab = 0;
  void go(int i) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => tab = i);
  }

  void settings() {
    final app = widget.app;
    sheet<void>(
      context,
      StatefulBuilder(
        builder: (ctx, rebuild) => ListenableBuilder(
          listenable: app,
          builder: (ctx, _) {
            final info = app.status;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Headline('Rosa Link'),
                if (info != null) ...[
                  Group(
                    children: [
                      ListTile(
                        leading: Icon(
                          Icons.bluetooth_connected_rounded,
                          color: ctx.colors.ok,
                        ),
                        title: Text(app.peer?.name ?? 'RT-950 Pro'),
                        subtitle: Caption(
                          'Rosa ${info.version}  ·  ${info.callsign}',
                        ),
                      ),
                      ListTile(
                        title: const Text('ID DMR'),
                        trailing: Text(
                          '${info.id}',
                          style: const TextStyle(fontFeatures: numbers),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ActionButton(
                    'Desconectar radio',
                    () {
                      Navigator.pop(ctx);
                      app.disconnect();
                      go(0);
                    },
                    secondary: true,
                    icon: Icons.bluetooth_disabled_rounded,
                  ),
                ] else ...[
                  const Caption(
                    'Compatible con RT-950 Pro y el menú Rosa Link. Abre * → 0 y comprueba el código en la radio.',
                  ),
                ],
                const Section('Apariencia'),
                SelectField(
                  'Tema',
                  widget.mode,
                  {for (final theme in RosaTheme.values) theme: theme.label},
                  (v) {
                    widget.change(v);
                    Navigator.pop(ctx);
                  },
                ),
                const Section('Segundo plano'),
                const Caption(
                  'El enlace sigue activo al cambiar de app o bloquear la pantalla. Para cerrarlo, pulsa Desconectar radio. Si el sistema suspende la conexión, vuelve a enlazar con el PTT suelto.',
                ),
                const Section('Privacidad'),
                const Text(
                  'El teléfono no usa su micrófono. La voz sale del PTT de la radio. Las fotos se procesan en este dispositivo.',
                ),
                const SizedBox(height: 10),
                const Caption(
                  'Al cerrar el enlace, el PTT queda bloqueado hasta que sueltes el botón y vuelvas con Back. La red DMR recibe los datos de tu estación y tu voz cuando la utilizas.',
                ),
                const Section('Acerca de'),
                Group(
                  children: [
                    ListTile(
                      title: const Text('Rosa Link $releaseVersion'),
                      subtitle: const Caption(
                        'GPLv3 · DMR basado en Rosa y Hertzz58',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => showLicensePage(
                        context: ctx,
                        applicationName: 'Rosa Link',
                        applicationVersion: releaseVersion,
                        applicationIcon: const RoseMark(size: 70),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final app = widget.app, c = context.colors;
      final pairing =
          app.state == RadioState.opening || app.state == RadioState.confirming;
      final active = pairing ? 0 : tab;
      final state = app.live
          ? 'Sin RF'
          : app.online
          ? 'Enlazada'
          : pairing
          ? 'Enlazando'
          : 'Sin enlace';
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  context.narrow ? 17 : 23,
                  6,
                  13,
                  4,
                ),
                child: Row(
                  children: [
                    const RoseMark(size: 33),
                    const SizedBox(width: 7),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Rosa Link',
                              style: TextStyle(
                                color: c.ink,
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -.75,
                              ),
                            ),
                            if (c.genderfluid) ...[
                              const SizedBox(width: 8),
                              const GenderfluidFlag(),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (!context.big)
                      TextButton.icon(
                        onPressed: settings,
                        style: TextButton.styleFrom(
                          foregroundColor: app.online ? c.ok : c.soft,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        icon: Icon(
                          app.live
                              ? Icons.public_rounded
                              : app.online
                              ? Icons.bluetooth_connected_rounded
                              : Icons.bluetooth_rounded,
                          size: 19,
                        ),
                        label: Text(
                          state,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    else
                      IconButton(
                        tooltip: state,
                        onPressed: settings,
                        icon: Icon(
                          app.online
                              ? Icons.bluetooth_connected_rounded
                              : Icons.bluetooth_rounded,
                        ),
                      ),
                    IconButton(
                      tooltip: 'Ajustes',
                      onPressed: settings,
                      icon: Icon(Icons.more_horiz_rounded, color: c.ink),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: IndexedStack(
                  index: active,
                  children: [
                    app.online ? StationPage(app, go: go) : PairPage(app),
                    MemoriesPage(app, go: go),
                    HotspotPage(app, key: ValueKey(app.online), go: go),
                    PicturePage(app, go: go, choose: widget.choose),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            color: c.surface,
            border: Border(top: BorderSide(color: c.contour, width: .8)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 5, 6, 6),
              child: Row(
                children: [
                  for (final (i, e) in const [
                    (Icons.graphic_eq_rounded, 'Radio'),
                    (Icons.format_list_bulleted_rounded, 'Canales'),
                    (Icons.public_rounded, 'DMR'),
                    (Icons.panorama_outlined, 'SSTV'),
                  ].indexed)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == active,
                        label: e.$2,
                        excludeSemantics: true,
                        onTap: () => go(i),
                        child: InkWell(
                          onTap: pairing ? null : () => go(i),
                          borderRadius: BorderRadius.circular(15),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  e.$1,
                                  size: 27,
                                  color: i == active ? c.brand : c.soft,
                                ),
                                const SizedBox(height: 3),
                                SizedBox(
                                  height: context.big ? 25 : 19,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      e.$2,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: i == active
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: i == active ? c.brand : c.soft,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
