// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../controller.dart';
import '../radio/memory.dart';
import '../radio/protocol.dart';
import 'design.dart';
import 'waterfall.dart';

const vfoNames = ['A', 'B', 'C'];
const steps = <int, String>{
  1000: '1 kHz',
  2500: '2.5 kHz',
  5000: '5 kHz',
  6250: '6.25 kHz',
  10000: '10 kHz',
  12500: '12.5 kHz',
  25000: '25 kHz',
  50000: '50 kHz',
  100000: '100 kHz',
};

class ChannelLine extends StatelessWidget {
  const ChannelLine(
    this.item, {
    super.key,
    required this.current,
    required this.onTap,
    this.edit,
  });
  final Channel item;
  final bool current;
  final VoidCallback? onTap, edit;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final split = item.tx != 0 && item.tx != item.rx;
    return Material(
      color: current ? c.tint.withValues(alpha: .54) : Colors.transparent,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              selected: current,
              button: true,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(15, 14, 4, 14),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 37,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            memoryNo(item.index),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontFeatures: numbers,
                              color: current ? c.brand : c.soft,
                              fontSize: 18,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name.isEmpty
                                  ? 'Canal ${memoryNo(item.index)}'
                                  : item.name,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: current ? c.brand : c.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            if (split) ...[
                              Caption(
                                'RX ${formatMHz(item.rx)}  ·  ${modeName(item.mode)}',
                              ),
                              Caption('TX ${formatMHz(item.tx)} MHz'),
                            ] else
                              Caption(
                                '${formatMHz(item.rx)}  ·  ${modeName(item.mode)}${item.tx == 0 ? '  ·  Solo RX' : ''}',
                              ),
                          ],
                        ),
                      ),
                      if (current)
                        Icon(
                          Icons.check_circle_rounded,
                          color: c.brand,
                          size: 20,
                        ),
                      if (!current && edit == null)
                        Icon(
                          Icons.chevron_right_rounded,
                          color: c.soft,
                          size: 20,
                        ),
                      if (edit == null) const SizedBox(width: 13),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (edit != null)
            IconButton(
              tooltip: 'Editar canal ${item.index}',
              onPressed: edit,
              icon: const Icon(Icons.edit_outlined, size: 21),
            ),
        ],
      ),
    );
  }
}

class StationPage extends StatefulWidget {
  const StationPage(this.app, {super.key, required this.go});
  final RadioController app;
  final ValueChanged<int> go;
  @override
  State<StationPage> createState() => _StationPageState();
}

class _StationPageState extends State<StationPage> {
  int step = 12500;
  int? draft, start;
  double distance = 0;
  Future<void> shift(int delta) async {
    final s = widget.app.status;
    if (s == null || !s.isVfo || widget.app.locked) return;
    await act(context, () => widget.app.tune(s.vfo, s.rx + delta * step));
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app, s = app.status;
    if (s == null) return const SizedBox();
    final c = context.colors;
    final locked = app.locked, canTune = s.isVfo && !locked;
    final receiveOnly =
        app.current?.tx == 0 ||
        s.tx == 0 ||
        isTetra(s.mode) ||
        (s.mode >= 1 && s.mode <= 3) ||
        (!portableBand(s.tx) &&
            !(s.mode == 0 && s.tx >= 26965000 && s.tx <= 27405000));
    final title = s.isVfo
        ? 'VFO ${vfoNames[s.vfo]}'
        : app.current?.name ?? 'Canal ${memoryNo(s.memory)}';
    final freq = formatMHz(draft ?? s.rx);
    final cards = app.channels.values.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    void showTune() => sheet<void>(context, _Frequency(app, s));
    final tabs = <String, VoidCallback>{
      for (int i = 0; i < (s.vfoC ? 3 : 2); i++)
        'VFO ${vfoNames[i]}': () => act(context, () => app.tune(i, 0)),
      'Canales': () => widget.go(1),
    };
    final tuner = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Group(
          lines: false,
          padding: const EdgeInsets.fromLTRB(18, 15, 18, 14),
          children: [
            Row(
              children: [
                if (!s.isVfo) ...[
                  Text(
                    memoryNo(s.memory),
                    style: TextStyle(
                      fontSize: 16,
                      fontFeatures: numbers,
                      fontWeight: FontWeight.w800,
                      color: c.brand,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                      color: c.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  modeName(s.mode),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: c.brand,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 21),
            Semantics(
              button: true,
              label: 'Frecuencia de recepción $freq megahertz. Abrir VFO',
              excludeSemantics: true,
              child: InkWell(
                onTap: locked ? null : showTune,
                borderRadius: radius,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          freq,
                          style: TextStyle(
                            fontFeatures: numbers,
                            color: canTune && draft != null ? c.brand : c.ink,
                            fontSize: 56,
                            height: 1.06,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -2.6,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Text(
                          'MHz',
                          style: TextStyle(
                            fontSize: 18,
                            color: c.soft,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 9),
            Semantics(
              label: 'Regla de sintonía',
              value: freq,
              increasedValue: canTune ? formatMHz(s.rx + step) : null,
              decreasedValue: canTune ? formatMHz(s.rx - step) : null,
              onIncrease: canTune ? () => shift(1) : null,
              onDecrease: canTune ? () => shift(-1) : null,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: !canTune
                    ? null
                    : (e) {
                        start = s.rx;
                        distance = 0;
                      },
                onHorizontalDragUpdate: !canTune
                    ? null
                    : (e) {
                        if (start == null) return;
                        distance += e.delta.dx;
                        final target = (start! - step * (distance / 12).round())
                            .clamp(100000, 1300000000);
                        if (target != draft) {
                          HapticFeedback.selectionClick();
                          setState(() => draft = target);
                        }
                      },
                onHorizontalDragCancel: !canTune
                    ? null
                    : () {
                        setState(() {
                          start = null;
                          draft = null;
                        });
                      },
                onHorizontalDragEnd: !canTune
                    ? null
                    : (e) {
                        final target = draft;
                        setState(() {
                          start = null;
                          draft = null;
                        });
                        if (target != null && target != s.rx) {
                          act(context, () => app.tune(s.vfo, target));
                        }
                      },
                child: CustomPaint(
                  size: const Size(double.infinity, 59),
                  painter: _Ruler((draft ?? s.rx) ~/ step, c),
                ),
              ),
            ),
            if (s.isVfo) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton.filledTonal(
                    onPressed: canTune ? () => shift(-1) : null,
                    tooltip: 'Bajar un paso',
                    style: IconButton.styleFrom(
                      backgroundColor: c.tint,
                      foregroundColor: c.brand,
                    ),
                    icon: const Icon(Icons.remove_rounded),
                  ),
                  Flexible(
                    child: PopupMenuButton<int>(
                      enabled: canTune,
                      initialValue: step,
                      tooltip: 'Cambiar paso',
                      onSelected: (v) => setState(() => step = v),
                      itemBuilder: (_) => [
                        for (final e in steps.entries)
                          CheckedPopupMenuItem(
                            checked: e.key == step,
                            value: e.key,
                            child: Text(e.value),
                          ),
                      ],
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                steps[step]!,
                                style: TextStyle(
                                  color: c.brand,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 17,
                                ),
                              ),
                            ),
                            Icon(Icons.expand_more_rounded, color: c.brand),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton.filledTonal(
                    onPressed: canTune ? () => shift(1) : null,
                    tooltip: 'Subir un paso',
                    style: IconButton.styleFrom(
                      backgroundColor: c.tint,
                      foregroundColor: c.brand,
                    ),
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            const Divider(),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 10,
              runSpacing: 5,
              children: [
                Caption(
                  receiveOnly ? 'Solo RX' : 'TX  ${formatMHz(s.tx)} MHz',
                  bold: true,
                ),
                if (s.power < 3 && !receiveOnly)
                  Caption('Potencia ${powerNames[s.power].toLowerCase()}'),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (app.networkBusy || app.imageBusy)
          ActionButton(
            app.networkBusy ? 'Ver enlace DMR' : 'Ver imagen SSTV',
            () => widget.go(app.networkBusy ? 2 : 3),
            icon: app.networkBusy ? Icons.public_rounded : Icons.image_outlined,
          )
        else ...[
          if (!context.narrow && tabs.length == 3)
            Row(
              children: [
                for (final e in tabs.entries)
                  Expanded(
                    child: _Choice(
                      e.key,
                      selected: e.key == (s.isVfo ? title : 'Canales'),
                      onTap: locked ? null : e.value,
                    ),
                  ),
              ],
            )
          else
            Wrap(
              spacing: 5,
              runSpacing: 6,
              children: [
                for (final e in tabs.entries)
                  _Choice(
                    e.key,
                    selected: e.key == (s.isVfo ? title : 'Canales'),
                    onTap: locked ? null : e.value,
                  ),
              ],
            ),
          const SizedBox(height: 15),
          ActionButton(
            s.isVfo ? 'Frecuencia y modo' : 'Sintonizar en VFO',
            locked ? null : showTune,
            icon: Icons.tune_rounded,
            loading: app.working,
          ),
          const SizedBox(height: 10),
          if (hasSpectrum(s.version))
            ActionButton(
              'Cascada RF',
              locked ? null : () => sheet<void>(context, Waterfall(app, s)),
              icon: Icons.graphic_eq_rounded,
              secondary: true,
            )
          else
            const Caption(
              'Para ver la cascada y recibir TETRA en el VFO instala Rosa 1.50d o posterior.',
            ),
          if (!receiveOnly && s.mode < 13) ...[
            const SizedBox(height: 16),
            const Caption(
              'El control Bluetooth bloquea el PTT de voz por antena. Para hablar, cierra el enlace y pulsa Back en la radio con el PTT suelto.',
            ),
            const SizedBox(height: 8),
            ActionButton(
              'Desconectar para usar el PTT',
              locked
                  ? null
                  : () => app.disconnect(
                      reason:
                          'Con el PTT suelto, pulsa Back en la Radtel hasta volver a ${modeName(s.mode)}. Verifica la frecuencia antes de hablar.',
                    ),
              icon: Icons.bluetooth_disabled_rounded,
              secondary: true,
            ),
          ],
        ],
      ],
    );
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Section(
          'Memorias',
          action: TextButton(
            onPressed: () => widget.go(1),
            child: const Text('Ver todas'),
          ),
        ),
        if (cards.isNotEmpty)
          Group(
            children: [
              for (final a in cards.take(5))
                ChannelLine(
                  a,
                  current: a.index == s.memory,
                  onTap: locked ? null : () => app.select(a.index),
                ),
            ],
          )
        else if (!app.readingList)
          const Caption('Abre Canales para programar la primera memoria.'),
        if (app.readingList)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: LinearProgressIndicator(semanticsLabel: 'Leyendo canales'),
          ),
      ],
    );
    return PageBody(
      id: 'station',
      maxWidth: 1024,
      children: [
        Row(
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  s.callsign.isEmpty ? 'RT-950 Pro' : s.callsign,
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (s.battery <= 100) ...[
              Icon(
                s.battery < 15
                    ? Icons.battery_alert_rounded
                    : Icons.battery_std_rounded,
                color: s.battery < 15 ? c.danger : c.soft,
                size: 21,
              ),
              Text(
                '${s.battery} %',
                style: TextStyle(
                  color: c.soft,
                  fontFeatures: numbers,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
        Caption('RT-950 Pro   ·   Rosa ${s.version}'),
        const SizedBox(height: 19),
        if (app.message != null)
          Notice(app.message!, dismiss: app.clearMessage),
        if (app.networkBusy)
          const Notice(
            'Enlace por internet activo. La radio no emite por antena.',
            warning: false,
          ),
        LayoutBuilder(
          builder: (context, box) => box.maxWidth >= 740 && !context.big
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: tuner),
                    const SizedBox(width: 28),
                    Expanded(child: list),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [tuner, list],
                ),
        ),
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice(this.title, {required this.selected, this.onTap});
  final String title;
  final bool selected;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          backgroundColor: selected
              ? context.colors.tint
              : context.colors.surface,
          foregroundColor: selected
              ? context.colors.brand
              : context.colors.soft,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
        child: Text(title),
      ),
    ),
  );
}

class _Ruler extends CustomPainter {
  const _Ruler(this.step, this.c);
  final int step;
  final InkSet c;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.width / 2;
    for (int i = -(center ~/ 12); i <= center ~/ 12; i++) {
      if (i == 0) continue;
      final x = center + i * 12;
      final y = (step + i) % 5 == 0 ? 29.0 : 14.0;
      final f = math.max(.13, 1.0 - (i.abs() * 12 / center));
      canvas.drawLine(
        Offset(x, 23 - y / 2),
        Offset(x, 23 + y / 2),
        Paint()
          ..strokeWidth = y > 14 ? 2.2 : 1.4
          ..strokeCap = StrokeCap.round
          ..color = c.soft.withValues(alpha: f),
      );
    }
    canvas.drawLine(
      Offset(center, 7),
      Offset(center, 41),
      Paint()
        ..color = c.brand
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      Path()
        ..moveTo(center, 44)
        ..lineTo(center - 5, 51)
        ..lineTo(center + 5, 51)
        ..close(),
      Paint()..color = c.brand,
    );
  }

  @override
  bool shouldRepaint(_Ruler old) => step != old.step || c.dark != old.c.dark;
}

class _Frequency extends StatefulWidget {
  const _Frequency(this.app, this.view);
  final RadioController app;
  final Snapshot view;
  @override
  State<_Frequency> createState() => _FrequencyState();
}

class _FrequencyState extends State<_Frequency> {
  late final field = TextEditingController(text: formatMHz(widget.view.rx));
  late int v = widget.view.vfo, m = widget.view.mode;
  bool saving = false;
  String? warning;
  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    setState(() {
      saving = true;
      warning = null;
    });
    try {
      final hz = parseMHz(field.text);
      await widget.app.tune(v, hz, mode: m);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          warning = readable(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Headline('Sintonizar'),
      Entry(
        'Frecuencia en MHz',
        field,
        decimal: true,
        limit: 11,
        submit: save,
        enabled: !saving,
      ),
      const SizedBox(height: 14),
      FormPair(
        SelectField(
          'VFO',
          v,
          {for (int i = 0; i < (widget.view.vfoC ? 3 : 2); i++) i: vfoNames[i]},
          (i) => setState(() => v = i),
          enabled: !saving,
        ),
        SelectField(
          'Modo',
          m,
          (hasSpectrum(widget.view.version) || isTetra(m)
                  ? vfoModes
                  : modeNames)
              .asMap(),
          (i) => setState(() => m = i),
          enabled: !saving,
        ),
      ),
      const SizedBox(height: 15),
      if (isTetra(m))
        Caption(
          m == 15
              ? 'Solo RX · TMO usa una red TETRA. El audio se reproduce en la radio si hay voz en claro compatible.'
              : 'Solo RX · DMO recibe en modo directo entre radios.',
        ),
      if (!widget.view.isVfo)
        const Caption(
          'Este ajuste cambia el VFO y conserva la memoria seleccionada.',
        ),
      if (warning != null) Notice(warning!),
      const SizedBox(height: 15),
      ActionButton('Aplicar en VFO ${vfoNames[v]}', save, loading: saving),
    ],
  );
}
