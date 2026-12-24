// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../controller.dart';
import '../radio/memory.dart';
import '../radio/protocol.dart';
import 'design.dart';

String _hex(int n, int digits) =>
    n.toRadixString(16).toUpperCase().padLeft(digits, '0');
String _tone(int i) =>
    i < ctcss.length ? '${(ctcss[i] / 10).toStringAsFixed(1)} Hz' : 'Ninguno';
String _dcs(int i) => i < dcs.length ? dcs[i] : 'Ninguno';
String _label(Memory r) =>
    r.rxOnly ? 'Solo RX' : '${formatMHz(r.tx)} MHz · ${powerNames[r.power]}';
bool _nxdn(int m) => m == 11 || m == 12;
bool _ysf(int m) => m == 8 || m == 10;
bool _dmr(int m) => m == 5 || m == 6 || m == 14;
bool _p25(int m) => m == 7 || m == 13;
bool _ids(int m) => _dmr(m) || _p25(m) || _nxdn(m);

Map<String, String> _describe(Memory r) {
  if (!r.valid) return {};
  final m = r.mode, b = r.bytes;
  String yes(bool value) => value ? 'Sí' : 'No';
  return {
    'Nombre': r.name,
    'Modo': modeName(m),
    'Recepción': '${formatMHz(r.rx)} MHz',
    'Transmisión': _label(r),
    if (_ids(m)) ...{
      'ID local': r.source == 0 ? 'Del perfil' : r.source.toString(),
      r.private ? 'Privada' : 'Grupo': r.dest.toString(),
    },
    if (_dmr(m)) 'DMR': 'CC ${b[24]} · TS ${b[25]}',
    if (_p25(m))
      'NAC RX / TX':
          '${r.rxNac == 65535 ? 'Auto' : _hex(r.rxNac, 3)} / ${_hex(r.txNac, 3)}',
    if (_nxdn(m)) 'RAN': '${b[91]}',
    if (_ysf(m)) 'DG-ID RX / TX': '${b[90]} / ${b[26]}',
    if (_ysf(m) || m == 4 || m == 9)
      'Indicativo': r.call.isEmpty ? 'Del perfil' : r.call,
    if (m == 4) ...{'Destino': r.target, 'CAN': '${b[27]}'},
    if (m == 9) ...{
      'YOURCALL': r.ur.replaceAll(' ', '_'),
      'RPT1': r.rpt1,
      'RPT2': r.rpt2,
      'Sufijo': r.suffix,
    },
    if (m >= 13) 'Sistema': _hex(u32(b, 92), 4),
    if (m == 14) ...{
      'Frecuencia base': formatMHz(u32(b, 120)),
      'Canal base': '${u16(b, 124)}',
      'Índice de paso': '${b[126]}',
    },
    if (m == 0) ...{
      'Ancho': b[3] == 1 ? 'Ancho' : 'Estrecho',
      'CTCSS RX': _tone(b[29]),
      'CTCSS TX': _tone(b[30]),
      'DCS': '${_dcs(b[31])}${b[33] == 3 ? ' inv.' : ''}',
    },
    'Squelch': '${b[28]}',
    'En escaneo': yes(r.scan),
    'Bloqueo ocupado': yes(r.lockout),
    if (m >= 4) 'Ajuste digital': '${r.gain}',
  };
}

class MemoryEditor extends StatefulWidget {
  const MemoryEditor(this.app, this.original, {super.key});
  final RadioController app;
  final Memory original;
  @override
  State<MemoryEditor> createState() => _MemoryEditorState();
}

class _MemoryEditorState extends State<MemoryEditor> {
  late final row = widget.original.initialize(
    widget.app.status?.rx ?? 146520000,
  );
  final f = <String, TextEditingController>{};
  final scroll = ScrollController();
  bool saving = false;
  bool separateTx = false;
  String? error;
  Memory? review;
  @override
  void initState() {
    super.initState();
    for (final name in [
      'name',
      'rx',
      'tx',
      'dest',
      'id',
      'txNac',
      'rxNac',
      'call',
      'ur',
      'r1',
      'r2',
      'suffix',
      'gain',
      'network',
      'base',
      'first',
    ]) {
      f[name] = TextEditingController();
    }
    f['name']!.text = row.name;
    f['rx']!.text = formatMHz(row.rx);
    populate();
  }

  void populate() {
    separateTx = row.mode >= 13 || row.tx != 0 && row.tx != row.rx;
    f['tx']!.text = separateTx && row.tx != 0 ? formatMHz(row.tx) : '';
    f['dest']!.text = '${row.dest}';
    f['id']!.text = '${row.source}';
    f['txNac']!.text = _hex(row.txNac, 3);
    f['rxNac']!.text = row.rxNac == 65535 ? '' : _hex(row.rxNac, 3);
    f['call']!.text = row.call;
    f['ur']!.text = row.mode == 9 ? row.ur.replaceAll(' ', '_') : row.target;
    f['r1']!.text = row.rpt1;
    f['r2']!.text = row.rpt2;
    f['suffix']!.text = row.suffix;
    f['gain']!.text = '${row.gain}';
    f['network']!.text = _hex(u32(row.bytes, 92), 4);
    f['base']!.text = u32(row.bytes, 120) == 0
        ? ''
        : formatMHz(u32(row.bytes, 120));
    f['first']!.text = '${u16(row.bytes, 124)}';
  }

  @override
  void dispose() {
    for (final field in f.values) {
      field.dispose();
    }
    scroll.dispose();
    super.dispose();
  }

  String getText(String k) => f[k]!.text.trim();
  void top() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void pickMode(int i) {
    if (row.mode == i) return;
    setState(() {
      error = null;
      if (row.sharesSettingsWith(i)) {
        // Inversion, voice width and NXDN rate keep the same channel fields.
        row.setMode(i);
        return;
      }
      if (widget.original.valid &&
          (i == widget.original.mode ||
              widget.original.sharesSettingsWith(i))) {
        final base = widget.original.bytes;
        row.bytes.setRange(12, 28, base, 12);
        row.bytes.setRange(29, 56, base, 29);
        row.bytes.setRange(72, 96, base, 72);
        row.bytes.setRange(120, 128, base, 120);
        row.bytes[1] = i;
        row.flag(4, widget.original.private);
        row.flag(2, widget.original.rxOnly);
        row.set32(8, widget.original.tx);
      } else {
        row.setMode(i);
        if (row.rxOnly) row.set32(8, 0);
      }
      populate();
    });
  }

  Memory compose() {
    final r = row.copy(), b = r.bytes, m = r.mode;
    int value(
      String field,
      int max,
      String label, {
      int low = 0,
      int radix = 10,
    }) => decimal(getText(field), low, max, label, radix: radix);
    if (getText('name').isEmpty &&
        (!widget.original.valid || widget.original.name.isNotEmpty)) {
      throw const FormatException('Escribe un nombre para el canal');
    }
    r.text(56, 16, getText('name'));
    r.set32(4, parseMHz(getText('rx')));
    if (!r.rxOnly) {
      final tx = separateTx ? parseMHz(getText('tx')) : r.rx;
      if (separateTx && tx == r.rx && m < 13) {
        throw const FormatException(
          'Introduce otra frecuencia TX o desactiva «Separar RX y TX»',
        );
      }
      r.set32(8, tx);
    }
    if (_ids(m)) {
      final id = value('id', 0xffffff, 'ID local'),
          dst = value('dest', 0xffffff, 'Destino');
      if (!r.rxOnly && dst == 0 && widget.original.dest != 0) {
        throw const FormatException('Indica el grupo o el ID de destino');
      }
      if (!r.rxOnly && dst == 0 && !widget.original.valid) {
        throw const FormatException('Indica el grupo o el ID de destino');
      }
      r.set32(12, id);
      r.set32(16, dst);
      if (dst != widget.original.dest || r.private != widget.original.private) {
        r.set16(88, 0);
        r.bytes.fillRange(72, 88, 0);
      }
    }
    if (_p25(m)) {
      r.set16(20, value('txNac', 4095, 'NAC TX', radix: 16));
      r.set16(
        22,
        getText('rxNac').isEmpty
            ? 65535
            : value('rxNac', 4095, 'NAC RX', radix: 16),
      );
    }
    if (m >= 13) {
      r.set32(
        92,
        value('network', m == 13 ? 0xffffffff : 65535, 'Sistema', radix: 16),
      );
      if (m == 14) {
        r.set32(120, getText('base').isEmpty ? 0 : parseMHz(getText('base')));
        r.set16(124, value('first', 4094, 'Canal base'));
      }
    }
    if (_ysf(m) || m == 9 || m == 4) {
      final call = getText('call').toUpperCase();
      if (call.length >
              (m == 4
                  ? 9
                  : m == 9
                  ? 8
                  : 10) ||
          !RegExp(r'^[A-Z0-9/ -]*$').hasMatch(call)) {
        throw const FormatException('Revisa tu indicativo');
      }
      if (getText('call') != r.call) r.text(36, 10, call);
    }
    if (m == 9) {
      r.route(f['ur']!.text, getText('r1'), getText('r2'), getText('suffix'));
    }
    if (m == 4) {
      final to = getText('ur').toUpperCase();
      if (to.length > 9 || !RegExp(r'^[A-Z0-9@/ .-]*$').hasMatch(to)) {
        throw const FormatException('Revisa el destino M17');
      }
      if (getText('ur') != r.target) r.text(46, 10, to);
    }
    if (m >= 4) {
      ByteData.sublistView(b).setInt16(
        34,
        value('gain', 128, 'Ajuste digital', low: -128),
        Endian.little,
      );
    }
    r.validate(firmware: widget.app.status?.version);
    return r;
  }

  void prepare() {
    FocusScope.of(context).unfocus();
    try {
      final b = compose();
      if (b.same(widget.original)) {
        throw const FormatException('No hay cambios para guardar');
      }
      setState(() {
        review = b;
        error = null;
      });
      top();
    } catch (e) {
      setState(() => error = readable(e));
      top();
    }
  }

  Future<void> confirm() async {
    if (saving || review == null) return;
    setState(() {
      saving = true;
      error = null;
    });
    top();
    try {
      await widget.app.save(widget.original, review!);
      if (!mounted) return;
      setState(() => saving = false);
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = readable(e);
          saving = false;
        });
      }
    }
  }

  SelectField<int> option(
    String name,
    int offset,
    Map<int, String> choices, {
    ValueChanged<int>? change,
  }) => SelectField(
    name,
    row.bytes[offset],
    choices,
    (v) => setState(() {
      row.bytes[offset] = v;
      change?.call(v);
    }),
  );
  Widget toggle(String label, int bit, {bool enabled = true}) =>
      SwitchListTile.adaptive(
        title: Text(label),
        value: row.bytes[0] & bit != 0,
        activeTrackColor: context.colors.brand,
        onChanged: enabled
            ? (v) => setState(() {
                row.flag(bit, v);
              })
            : null,
      );
  Map<int, String> range(int n, {int first = 0}) => {
    for (int i = first; i < n + first; i++) i: '$i',
  };
  Entry field(
    String label,
    String id, {
    bool number = false,
    bool mhz = false,
    int? limit,
    bool upper = false,
    String? hint,
  }) => Entry(
    label,
    f[id]!,
    numeric: number,
    decimal: mhz,
    limit: limit,
    upper: upper,
    hint: hint,
  );
  List<Widget> get fields {
    const gap = SizedBox(height: 14);
    final m = row.mode, b = row.bytes;
    final firmware = widget.app.status?.version;
    final canSplit = supportsSplit(m, firmware);
    final power = option('Potencia', 2, powerNames.asMap());
    return [
      field('Nombre', 'name', limit: 16),
      gap,
      SelectField('Modo', m, modeNames.asMap(), pickMode),
      gap,
      field('RX en MHz', 'rx', mhz: true, limit: 11),
      const SizedBox(height: 10),
      Group(
        children: [
          toggle('Solo recepción', 2, enabled: m == 0 || m >= 4),
          if (!row.rxOnly && m != 1 && m != 2 && m != 3)
            toggle('Bloquear si está ocupado', 16),
          toggle('Incluir en escaneo', 8),
          if (!row.rxOnly && m < 13 && (canSplit || separateTx))
            SwitchListTile.adaptive(
              title: const Text('Separar RX y TX'),
              subtitle: Text(separateTx ? 'Repetidor' : 'TX sigue a RX'),
              activeTrackColor: context.colors.brand,
              value: separateTx,
              onChanged: (v) => setState(() => separateTx = v),
            ),
        ],
      ),
      if (!row.rxOnly) ...[
        gap,
        if (separateTx) ...[
          FormPair(field('TX en MHz', 'tx', mhz: true, limit: 11), power),
          const SizedBox(height: 6),
          const Caption(
            'RX y TX en la misma banda, 136–174 o 400–480 MHz, en pasos de 10 Hz.',
          ),
        ] else
          power,
        if (!canSplit && m >= 4) ...[
          const SizedBox(height: 6),
          Caption(
            'Para separar RX y TX en ${modeName(m)} usa Rosa 1.47t o posterior.',
          ),
        ],
        if (m >= 4 && !hasExtendedSplits(firmware)) ...[
          const SizedBox(height: 6),
          const Caption(
            'La potencia se guarda en la memoria. Rosa la aplica en digital desde la versión 1.47t.',
          ),
        ],
      ],
      if (m != widget.original.mode &&
          widget.original.valid &&
          !widget.original.sharesSettingsWith(m))
        const Notice(
          'Al cambiar de modo se reinician las opciones digitales del canal. Verifica los datos antes de guardar.',
          warning: false,
        ),
      if (_ids(m)) ...[
        Section(modeName(m)),
        if (m == 5 || m == 6 || m == 7) ...[
          Group(children: [toggle('Llamada privada', 4)]),
          gap,
        ],
        FormPair(
          field(
            row.private ? 'ID destino' : 'Grupo',
            'dest',
            number: true,
            limit: 8,
          ),
          field('ID local', 'id', number: true, limit: 8),
        ),
        if (m <= 7) ...[
          const SizedBox(height: 6),
          const Caption('El ID local 0 utiliza el del perfil.'),
        ],
      ],
      if (_dmr(m)) ...[
        gap,
        FormPair(
          option('Color', 24, range(16)),
          option('Ranura', 25, {1: 'TS1', 2: 'TS2'}),
        ),
      ],
      if (_p25(m)) ...[
        gap,
        FormPair(
          field('NAC RX', 'rxNac', upper: true, limit: 3, hint: 'Auto'),
          field('NAC TX', 'txNac', upper: true, limit: 3),
        ),
        const SizedBox(height: 5),
        const Caption(
          'En hexadecimal. Deja NAC RX vacío para recepción automática.',
        ),
      ],
      if (_nxdn(m)) ...[gap, option('RAN', 91, range(64))],
      if (m >= 13) ...[
        gap,
        field(
          m == 13 ? 'WACN + sistema en hexadecimal' : 'Sistema en hexadecimal',
          'network',
          upper: true,
          limit: m == 13 ? 8 : 4,
        ),
        if (m == 14) ...[
          gap,
          field('Frecuencia base en MHz', 'base', mhz: true),
          gap,
          FormPair(
            field('Canal base', 'first', number: true, limit: 4),
            option('Índice paso', 126, range(8)),
          ),
        ],
      ],
      if (_ysf(m) || m == 9 || m == 4) ...[
        Section(modeName(m)),
        field(
          'Mi indicativo',
          'call',
          upper: true,
          limit: m == 4
              ? 9
              : m == 9
              ? 8
              : 10,
          hint: 'Del perfil',
        ),
      ],
      if (_ysf(m)) ...[
        gap,
        FormPair(
          option('DG-ID RX', 90, range(100)),
          option('DG-ID TX', 26, range(100)),
        ),
      ],
      if (m == 4) ...[
        gap,
        FormPair(
          field('Destino', 'ur', upper: true, limit: 9, hint: '@ALL'),
          option('CAN', 27, range(16)),
        ),
      ],
      if (m == 9) ...[
        gap,
        field('YOURCALL', 'ur', limit: 8, upper: true),
        const SizedBox(height: 6),
        const Caption(
          'Cada guion bajo representa un espacio. E, I y U ocupan la octava posición.',
        ),
        Wrap(
          spacing: 4,
          children: [
            for (final e in const {
              'CQ': 'CQCQCQ__',
              'Eco': '_______E',
              'Info': '_______I',
              'Desenlazar': '_______U',
            }.entries)
              TextButton(
                onPressed: () => f['ur']!.text = e.value,
                child: Text(e.key),
              ),
          ],
        ),
        FormPair(
          field('RPT1', 'r1', upper: true, limit: 8),
          field('RPT2', 'r2', upper: true, limit: 8),
        ),
        gap,
        field('Sufijo', 'suffix', upper: true, limit: 4),
      ],
      if (m == 0) ...[
        const Section('FM'),
        option('Ancho de banda', 3, {0: 'Estrecho', 1: 'Ancho'}),
        gap,
        FormPair(
          option(
            'CTCSS RX',
            29,
            {
              255: 'Ninguno',
              for (int i = 0; i < ctcss.length; i++) i: _tone(i),
            },
            change: (v) {
              if (v != 255) {
                b[31] = b[32] = 255;
                b[33] = 0;
              }
            },
          ),
          option(
            'CTCSS TX',
            30,
            {
              255: 'Ninguno',
              for (int i = 0; i < ctcss.length; i++) i: _tone(i),
            },
            change: (v) {
              if (v != 255) {
                b[31] = b[32] = 255;
                b[33] = 0;
              }
            },
          ),
        ),
        gap,
        option(
          'DCS en RX y TX',
          31,
          {255: 'Ninguno', ...dcs.asMap()},
          change: (v) {
            b[32] = v;
            if (v != 255) {
              b[29] = b[30] = 255;
            } else {
              b[33] = 0;
            }
          },
        ),
        if (b[31] != 255) ...[
          gap,
          option('Polaridad', 33, {0: 'Normal', 3: 'Invertida'}),
        ],
      ],
      const Section('Ajustes del canal'),
      option('Squelch', 28, range(10)),
      if (m >= 4) ...[
        gap,
        field('Ajuste digital (−128 a 128)', 'gain', limit: 4),
      ],
      const SizedBox(height: 23),
      ActionButton(
        'Revisar cambios',
        widget.app.online ? prepare : null,
        icon: Icons.checklist_rounded,
      ),
    ];
  }

  List<Widget> confirmation(BuildContext context) {
    final before = _describe(widget.original),
        after = _describe(review!),
        c = context.colors;
    final keys = {
      ...after.keys,
      ...before.keys,
    }.where((k) => after[k] != before[k]);
    final app = widget.app;
    return [
      Text(review!.name, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 4),
      Caption('${modeName(review!.mode)}  ·  RX ${formatMHz(review!.rx)} MHz'),
      const SizedBox(height: 17),
      if (!saving) ...[
        Group(
          children: [
            for (final k in keys)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Caption(k),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (before.containsKey(k)) ...[
                          Text(
                            before[k]!.isEmpty ? 'Vacío' : before[k]!,
                            style: TextStyle(color: c.soft),
                          ),
                          Icon(
                            Icons.arrow_forward_rounded,
                            color: c.soft,
                            size: 17,
                          ),
                        ],
                        Text(
                          (after[k] ?? '').isEmpty ? 'Vacío' : after[k]!,
                          style: TextStyle(
                            color: c.brand,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        const Caption(
          'El teléfono enviará la propuesta. Revisa la pantalla de la Radtel y pulsa # para guardarla o Back para descartarla.',
        ),
        const SizedBox(height: 19),
        ActionButton(
          'Enviar a la Radtel',
          app.online ? confirm : null,
          icon: Icons.bluetooth_rounded,
        ),
        TextButton(
          onPressed: () {
            setState(() {
              review = null;
              error = null;
            });
            top();
          },
          child: const Text('Seguir editando'),
        ),
      ] else ...[
        const LinearProgressIndicator(),
        const SizedBox(height: 28),
        Semantics(
          liveRegion: true,
          child: Text(
            app.awaitingSave
                ? 'Confirma con # en la radio'
                : 'Verificando la memoria…',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Deja la radio encendida. Tras guardar, Rosa Link vuelve a leer el canal y compara los 128 bytes.',
        ),
        const SizedBox(height: 23),
        TextButton(
          onPressed: app.cancelEdit,
          child: const Text('Cancelar solicitud'),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) => PopScope(
      canPop: !saving,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !saving,
          title: Text('Canal ${memoryNo(row.index)}'),
        ),
        body: PageBody(
          scroll: scroll,
          children: [
            Headline(
              review != null
                  ? 'Revisar cambios'
                  : widget.original.valid
                  ? 'Editar canal'
                  : 'Nuevo canal',
            ),
            if (!widget.app.online)
              const Notice(
                'Se cerró el enlace. Vuelve a leer el canal al reconectar.',
              ),
            if (error != null)
              Notice(error!, dismiss: () => setState(() => error = null)),
            if (review == null) ...fields else ...confirmation(context),
          ],
        ),
      ),
    ),
  );
}
