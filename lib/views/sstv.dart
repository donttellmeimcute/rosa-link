// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../controller.dart';
import '../radio/memory.dart';
import '../radio/protocol.dart';
import 'radio.dart' show vfoNames;
import '../sstv/picture.dart';
import 'design.dart';

Future<(Uint8List, int, int)> loadPicture(XFile file) async {
  if (await file.length() > 40000000) {
    throw const FormatException('Elige una imagen de menos de 40 MB');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(
    await file.readAsBytes(),
  );
  try {
    final desc = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (desc.width <= 0 ||
          desc.height <= 0 ||
          desc.width * desc.height > 120000000) {
        throw const FormatException('Resolución demasiado grande');
      }
      final maxDim = desc.width > desc.height ? desc.width : desc.height;
      final factor = maxDim > 1600 ? 1600 / maxDim : 1.0;
      final codec = await desc.instantiateCodec(
        targetWidth: (factor * desc.width).round().clamp(1, 1600),
        targetHeight: (factor * desc.height).round().clamp(1, 1600),
      );
      try {
        final image = (await codec.getNextFrame()).image;
        try {
          final bytes = await image.toByteData(
            format: ui.ImageByteFormat.rawStraightRgba,
          );
          if (bytes == null) {
            throw const FormatException('No se puede leer esta foto');
          }
          return (
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
            image.width,
            image.height,
          );
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      desc.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

class PicturePage extends StatefulWidget {
  const PicturePage(
    this.app, {
    super.key,
    required this.go,
    required this.picking,
    this.choose,
  });
  final RadioController app;
  final ValueChanged<int> go;
  final ValueChanged<bool> picking;
  final Future<XFile?> Function()? choose;
  @override
  State<PicturePage> createState() => _PicturePageState();
}

class _PicturePageState extends State<PicturePage> {
  final tag = TextEditingController();
  PictureMode mode = PictureMode.robot;
  bool cover = false, label = false, preparing = false, choosing = false;
  double crop = .5;
  int request = 0;
  bool outOfDate = false;
  String? error;
  AirPicture? picture;
  (Uint8List, int, int)? original;
  bool get busy => preparing || choosing || widget.app.imageBusy;
  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid && widget.choose == null) _recover();
  }

  Future<void> _recover() async {
    try {
      final result = await ImagePicker().retrieveLostData();
      if (mounted &&
          result.files?.isNotEmpty == true &&
          original == null &&
          !busy) {
        await _use(result.files!.first);
      }
    } catch (_) {}
  }

  Future<void> _use(XFile file) async {
    final photo = await loadPicture(file);
    if (!mounted) return;
    original = photo;
    crop = .5;
    await prepare();
  }

  Future<void> pick() async {
    if (busy || widget.app.networkBusy) return;
    setState(() {
      error = null;
      choosing = true;
    });
    widget.picking(true);
    try {
      final file =
          await (widget.choose?.call() ??
              ImagePicker().pickImage(
                source: ImageSource.gallery,
                maxWidth: 1600,
                maxHeight: 1600,
                requestFullMetadata: false,
                imageQuality: 97,
              ));
      if (file != null && mounted) await _use(file);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'No se pudo abrir la foto. Prueba con JPEG o PNG.',
        );
      }
    } finally {
      widget.picking(false);
      if (mounted) setState(() => choosing = false);
    }
  }

  Future<void> prepare() async {
    final source = original;
    if (source == null) return;
    final n = ++request;
    setState(() {
      preparing = true;
      error = null;
    });
    try {
      final input = PhotoInput(
        source.$1,
        source.$2,
        source.$3,
        mode,
        cover: cover,
        label: label ? tag.text.trim() : '',
        x: crop,
        y: crop,
      );
      final p = await compute(preparePicture, input, debugLabel: 'SSTV');
      if (mounted && n == request) {
        setState(() {
          picture = p;
          outOfDate = false;
        });
      }
    } catch (_) {
      if (mounted && n == request) {
        setState(() {
          picture = null;
          error =
              'No se pudo preparar la imagen. Revisa la foto y el indicativo.';
        });
      }
    } finally {
      if (mounted && n == request) setState(() => preparing = false);
    }
  }

  void clear() {
    request++;
    setState(() {
      original = null;
      picture = null;
      cover = false;
      label = false;
      error = null;
      tag.clear();
    });
  }

  @override
  void dispose() {
    tag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app, s = app.status, c = context.colors;
    final p = picture;
    final staged = s?.staged == true, sending = s?.sending == true;
    final transfer = app.uploading;
    final previous = app.photoSource;
    final online = app.online;
    final locked = busy || app.networkBusy;
    return PageBody(
      id: 'sstv',
      children: [
        Headline(
          'Imagen SSTV',
          action: original == null || locked
              ? null
              : IconButton(
                  onPressed: clear,
                  icon: const Icon(Icons.delete_outline_rounded),
                  tooltip: 'Quitar foto',
                ),
        ),
        if (p == null)
          Material(
            color: c.tint,
            shape: RoundedRectangleBorder(borderRadius: radius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: locked ? null : pick,
              child: Column(
                children: [
                  const SizedBox(height: 18),
                  CustomPaint(
                    size: const Size(170, 116),
                    painter: _PhotoArt(c),
                  ),
                  const SizedBox(height: 7),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_rounded, color: c.brand),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          choosing || preparing ? 'Preparando…' : 'Elegir foto',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: c.brand,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                ],
              ),
            ),
          )
        else ...[
          Semantics(
            image: true,
            label: 'Vista previa SSTV, ${p.mode.title}',
            child: AspectRatio(
              aspectRatio: p.mode.width / p.mode.height,
              child: ColoredBox(
                color: Colors.black,
                child: Image.memory(
                  p.preview,
                  gaplessPlayback: true,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Caption(
                '${p.mode.width} × ${p.mode.height} px   ·   ${(p.payload.length / 1000).toStringAsFixed(1)} kB',
              ),
              TextButton(
                onPressed: locked ? null : pick,
                child: const Text('Cambiar foto'),
              ),
            ],
          ),
        ],
        if (choosing || preparing)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(
              semanticsLabel: 'Calculando vista previa',
            ),
          ),
        if (outOfDate && original != null && !busy)
          const Notice(
            "Pulsa ✓ para actualizar la vista previa.",
            warning: false,
          ),
        if (error != null)
          Notice(error!, dismiss: () => setState(() => error = null)),
        if (app.message != null)
          Notice(app.message!, dismiss: app.clearMessage),
        if (transfer ||
            staged ||
            sending ||
            s?.aborted == true ||
            (s?.imageProgress == 100 && p != null && app.progress == 1)) ...[
          Section(
            transfer
                ? 'Pasando a la radio'
                : staged
                ? 'Lista en la Radtel'
                : sending
                ? 'Transmitiendo por antena'
                : s?.aborted == true
                ? 'Transmisión detenida'
                : 'Imagen transmitida',
          ),
          if (transfer || sending) ...[
            LinearProgressIndicator(
              value: transfer ? app.progress : s!.imageProgress / 100,
              minHeight: 7,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 10),
            Caption(
              '${transfer ? (app.progress * 100).round() : s!.imageProgress} %   ·   ${transfer ? 'Bluetooth' : 'SSTV'}',
            ),
          ],
          if (staged)
            Text(
              'Comprueba ${formatMHz(s!.rx)} MHz. Solo con el canal libre y autorizado, suelta el PTT, pulsa # en la Radtel y en los siguientes 15 s mantén pulsado el PTT principal hasta el 100 %. Suéltalo para parar. Mantén la app abierta.',
            ),
          if (sending)
            const Text(
              'Suelta el PTT de la Radtel para parar. Mantén la app abierta.',
            ),
          if (!sending) ...[
            const SizedBox(height: 16),
            ActionButton(
              transfer
                  ? 'Cancelar transferencia'
                  : staged
                  ? 'Descartar en la radio'
                  : 'Terminar',
              app.cancelImage,
              secondary: true,
            ),
          ],
        ] else ...[
          const Section('Formato'),
          Group(
            children: [
              for (final m in PictureMode.values)
                Semantics(
                  selected: m == mode,
                  child: ListTile(
                    enabled: !locked,
                    leading: Icon(
                      m == mode
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: m == mode ? c.brand : c.soft,
                    ),
                    title: Text(
                      m.title,
                      style: TextStyle(
                        fontWeight: m == mode
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: m == mode ? c.brand : c.ink,
                      ),
                    ),
                    subtitle: Caption(
                      '${m.width} × ${m.height} píxeles   ·   ${m == PictureMode.robot ? '36 s' : '2 min 6 s'}',
                    ),
                    onTap: locked
                        ? null
                        : () {
                            if (mode != m) {
                              setState(() => mode = m);
                              prepare();
                            }
                          },
                  ),
                ),
            ],
          ),
          if (original != null) ...[
            const Section('Encuadre'),
            Group(
              children: [
                SwitchListTile.adaptive(
                  value: cover,
                  onChanged: locked
                      ? null
                      : (v) {
                          setState(() {
                            cover = v;
                            crop = .5;
                          });
                          prepare();
                        },
                  title: const Text('Llenar el cuadro'),
                  subtitle: Caption(
                    cover
                        ? 'Se recortan los bordes.'
                        : 'Se conserva la foto completa.',
                  ),
                ),
                if (cover)
                  Slider(
                    value: crop,
                    label: 'Posición',
                    onChanged: locked ? null : (v) => setState(() => crop = v),
                    onChangeEnd: (_) => prepare(),
                  ),
                SwitchListTile.adaptive(
                  value: label,
                  onChanged: locked
                      ? null
                      : (v) {
                          if (tag.text.isEmpty) tag.text = s?.callsign ?? '';
                          setState(() => label = v);
                          prepare();
                        },
                  title: const Text('Añadir indicativo'),
                ),
                if (label)
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Entry(
                      'Indicativo',
                      tag,
                      upper: true,
                      limit: 10,
                      enabled: !locked,
                      submit: prepare,
                      onChanged: (_) {
                        if (mounted) setState(() => outOfDate = true);
                      },
                      action: IconButton(
                        onPressed: locked ? null : prepare,
                        icon: const Icon(Icons.check_rounded),
                        tooltip: 'Aplicar indicativo',
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          if (!online || s == null) ...[
            const Caption(
              'La foto se prepara en el teléfono y no se sube a un servidor. Enlaza la radio para transferirla.',
            ),
            const SizedBox(height: 14),
            ActionButton(
              'Enlazar radio',
              () => widget.go(0),
              secondary: true,
              icon: Icons.bluetooth_rounded,
            ),
          ] else if (app.networkBusy) ...[
            const Notice(
              'Desconecta la red de voz para usar SSTV.',
              warning: false,
            ),
            ActionButton('Ir a DMR', () => widget.go(2), secondary: true),
          ] else if (!app.photoReady) ...[
            _PhotoTuning(
              app,
              s,
              key: ValueKey((s.vfo, s.memory, s.rx, s.mode)),
              onRadio: () => widget.go(0),
            ),
          ] else ...[
            Caption(
              'FM simplex  ·  ${formatMHz(s.rx)} MHz  ·  Potencia baja',
              bold: true,
            ),
            const SizedBox(height: 10),
            ActionButton(
              'Pasar a la Radtel',
              p == null || busy || outOfDate || app.locked
                  ? null
                  : () => app.upload(p),
              icon: Icons.bluetooth_rounded,
            ),
            const SizedBox(height: 10),
            Caption(
              p == null
                  ? 'Elige una foto para activar la transferencia.'
                  : 'La foto se carga en la memoria temporal de la radio. Para emitir se necesitan # y el PTT físico.',
            ),
          ],
          if (previous != null && !app.networkBusy) ...[
            const SizedBox(height: 12),
            ActionButton(
              previous.isVfo
                  ? 'Volver a ${modeName(previous.mode)} · ${formatMHz(previous.rx)} MHz'
                  : 'Volver al canal ${memoryNo(previous.memory)} · ${modeName(previous.mode)}',
              app.locked || busy ? null : app.restoreTuning,
              icon: Icons.undo_rounded,
              secondary: true,
            ),
          ],
        ],
      ],
    );
  }
}

class _PhotoTuning extends StatefulWidget {
  const _PhotoTuning(this.app, this.view, {super.key, required this.onRadio});
  final RadioController app;
  final Snapshot view;
  final VoidCallback onRadio;

  @override
  State<_PhotoTuning> createState() => _PhotoTuningState();
}

class _PhotoTuningState extends State<_PhotoTuning> {
  late final field = TextEditingController(
    text:
        RadioController.validPhotoHz(widget.view.rx) &&
            widget.view.rx == widget.view.tx &&
            widget.app.current?.tx != 0
        ? formatMHz(widget.view.rx)
        : '',
  );

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  Future<void> prepare() async {
    final app = widget.app;
    if (app.locked) return;
    FocusScope.of(context).unfocus();
    try {
      await app.prepareFm(parseMHz(field.text));
    } catch (e) {
      if (app.online) app.tell(readable(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.view, app = widget.app;
    final name = s.isVfo
        ? 'VFO ${vfoNames[s.vfo]}'
        : 'Canal ${memoryNo(s.memory)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Caption(
          '$name  ·  ${modeName(s.mode)}  ·  ${formatMHz(s.rx)} MHz',
          bold: true,
        ),
        const SizedBox(height: 8),
        const Caption(
          'Robot 36 y PD120 usan FM simplex. Elige una frecuencia autorizada de 144 a menos de 148 MHz. Tus canales se conservan.',
        ),
        const SizedBox(height: 16),
        Entry(
          'Frecuencia SSTV en MHz',
          field,
          decimal: true,
          limit: 10,
          enabled: !app.locked,
          submit: prepare,
        ),
        const SizedBox(height: 12),
        ActionButton(
          'Preparar FM en VFO ${vfoNames[s.vfo]}',
          app.locked ? null : prepare,
          icon: Icons.tune_rounded,
          loading: app.working,
        ),
        const SizedBox(height: 8),
        const Caption(
          'Solo cambia la sintonía. La radio no emite al preparar FM.',
        ),
        TextButton(
          onPressed: app.locked ? null : widget.onRadio,
          child: const Text('Elegir otro VFO o canal'),
        ),
      ],
    );
  }
}

class _PhotoArt extends CustomPainter {
  const _PhotoArt(this.c);
  final InkSet c;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()..style = PaintingStyle.fill;
    canvas.save();
    canvas.translate(85, 61);
    canvas.rotate(.16);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-47, -42, 113, 84),
        const Radius.circular(9),
      ),
      ink..color = c.brand.withValues(alpha: .25),
    );
    canvas.rotate(-.27);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-65, -45, 118, 90),
        const Radius.circular(9),
      ),
      ink..color = const Color(0xff4b2037),
    );
    final frame = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-60, -40, 108, 80),
      const Radius.circular(6),
    );
    canvas.clipRRect(frame);
    canvas.drawRRect(frame, ink..color = const Color(0xffffc9cf));
    canvas.drawCircle(
      const Offset(19, -17),
      11,
      ink..color = const Color(0xfffff1c8),
    );
    canvas.drawPath(
      Path()
        ..moveTo(-64, 11)
        ..lineTo(-31, -16)
        ..lineTo(13, 22)
        ..lineTo(52, -4)
        ..lineTo(52, 41)
        ..lineTo(-64, 41)
        ..close(),
      ink..color = const Color(0xffde7198),
    );
    canvas.drawPath(
      Path()
        ..moveTo(-64, 34)
        ..lineTo(3, -4)
        ..lineTo(55, 21)
        ..lineTo(55, 44)
        ..lineTo(-64, 44)
        ..close(),
      ink..color = const Color(0xff9f2555),
    );
    for (int i = 0; i < 19; i++) {
      canvas.drawRect(
        Rect.fromLTWH(-60, -39 + i * 4.3, 108, .6),
        ink..color = Colors.white.withValues(alpha: .35),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PhotoArt old) => c.dark != old.c.dark;
}
