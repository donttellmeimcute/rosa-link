// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'package:flutter/material.dart';
import '../controller.dart';
import '../radio/protocol.dart';
import 'design.dart';

class Waterfall extends StatefulWidget {
  const Waterfall(this.app, this.source, {super.key});
  final RadioController app;
  final Snapshot source;
  @override
  State<Waterfall> createState() => _WaterfallState();
}

class _WaterfallState extends State<Waterfall> with WidgetsBindingObserver {
  int step = 1, epoch = 0;
  bool running = false;
  String? error;
  Timer? timer;
  List<Sweep> rows = const [];
  static const depth = 64;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && running) setState(stop);
  }

  void stop() {
    epoch++;
    timer?.cancel();
    if (running) unawaited(release());
    running = false;
  }

  Future<void> release() async {
    try {
      await widget.app.sweep(widget.source, 0);
    } catch (_) {
      /* The radio also releases an idle sweep after two seconds. */
    }
  }

  void start() {
    error = null;
    running = true;
    unawaited(read(++epoch));
  }

  Future<void> read(int token) async {
    try {
      final row = await widget.app.sweep(widget.source, step);
      if (!mounted || token != epoch) return;
      if (row != null &&
          (rows.isEmpty || rows.first.sequence != row.sequence)) {
        setState(() => rows = [row, ...rows.take(depth - 1)]);
      }
      timer = Timer(const Duration(milliseconds: 320), () => read(token));
    } catch (e) {
      if (mounted && token == epoch) {
        setState(() {
          stop();
          error = readable(e);
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hz = widget.source.rx;
    final delta = Sweep.spacing[step];
    String label(int bin) => formatMHz(hz + (bin - Sweep.count ~/ 2) * delta);
    final row = rows.firstOrNull;
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Cascada RF',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              tooltip: 'Cerrar cascada',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        Caption('Barrido del Radtel · 35 puntos · MHz'),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: ColoredBox(
            color: const Color(0xff0b1129),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: Column(
                children: [
                  Row(
                    children: [
                      for (final i in [0, 17, 34])
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: i == 0
                                ? Alignment.centerLeft
                                : i == 17
                                ? Alignment.center
                                : Alignment.centerRight,
                            child: Text(
                              label(i),
                              style: TextStyle(
                                fontFeatures: numbers,
                                fontWeight: FontWeight.w600,
                                color: i == 17
                                    ? const Color(0xff83f4ef)
                                    : Colors.white,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 208,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _Heat(rows, depth),
                      child: row == null
                          ? Center(
                              child: Text(
                                running ? 'Midiendo…' : 'Sin muestras',
                                style: const TextStyle(color: Colors.white70),
                              ),
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Row(
                    children: [
                      Text(
                        '−125  ',
                        style: TextStyle(fontSize: 12, color: Colors.white70),
                      ),
                      Expanded(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: _Heat.colors),
                          ),
                          child: SizedBox(height: 6),
                        ),
                      ),
                      Text(
                        '  −70 dBm',
                        style: TextStyle(fontSize: 12, color: Colors.white70),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (row != null)
          Text(
            'Pico  ${label(row.peak)} MHz  ·  ${row.dbm[row.peak]} dBm',
            style: TextStyle(
              color: c.brand,
              fontWeight: FontWeight.w700,
              fontFeatures: numbers,
            ),
          ),
        if (error != null) Notice(error!),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final option in [1, 2])
              ChoiceChip(
                label: Text(option == 1 ? '12,5 kHz' : '25 kHz'),
                selected: step == option,
                onSelected: (_) {
                  if (step == option) return;
                  setState(() {
                    final resume = running;
                    stop();
                    step = option;
                    rows = [];
                    error = null;
                    if (resume) start();
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
        ActionButton(
          running ? 'Pausar y escuchar' : 'Reanudar barrido',
          () => setState(running ? stop : start),
          icon: running ? Icons.pause_rounded : Icons.play_arrow_rounded,
        ),
        const SizedBox(height: 10),
        const Caption(
          'La fila superior es la más reciente. El nivel es aproximado. El barrido interrumpe el audio. Pausa o cierra para volver a la frecuencia central.',
        ),
      ],
    );
  }
}

class _Heat extends CustomPainter {
  _Heat(this.rows, this.depth);
  final List<Sweep> rows;
  final int depth;
  static const colors = [
    Color(0xff101735),
    Color(0xff234591),
    Color(0xff048cb9),
    Color(0xff50edd0),
    Color(0xffffd25b),
    Color(0xffff597e),
  ];
  static final palette = List.generate(56, (i) {
    final pos = i * (colors.length - 1) / 55;
    final a = pos.floor();
    return Color.lerp(colors[a], colors[pos.ceil()], pos - a)!;
  });
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / Sweep.count, h = size.height / depth;
    final p = Paint()..isAntiAlias = false;
    for (int y = 0; y < rows.length; y++) {
      final bins = rows[y].dbm;
      for (int x = 0; x < bins.length; x++) {
        p.color = palette[(bins[x] + 125).clamp(0, 55)];
        canvas.drawRect(Rect.fromLTWH(x * w, y * h, w + .1, h + .1), p);
      }
    }
    p.color = Colors.white24;
    for (int i = 0; i <= 4; i++) {
      final x = i * size.width / 4;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    if (rows.isNotEmpty) {
      p.color = Colors.white;
      canvas.drawRect(Rect.fromLTWH(rows.first.peak * w, 0, w, 2), p);
    }
  }

  @override
  bool shouldRepaint(_Heat old) => old.rows != rows;
}
