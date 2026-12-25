// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import '../device/ble.dart';
import 'protocol.dart';
import 'memory.dart';
import '../sstv/picture.dart' show PictureMode, maxPictureBytes;

class LinkError implements Exception {
  const LinkError(this.message, {this.statusCode});
  final int? statusCode;
  final String message;
  @override
  String toString() => message;
  static const reasons = [
    'Listo',
    'Confirma el código en la Radtel',
    'Sesión cerrada. Vuelve a enlazar',
    'Ese valor no es válido para la Radtel',
    'La radio está ocupada',
    'Memoria vacía',
    'El firmware no admite esa función',
    'La radio detectó datos incompletos',
    'Suelta el PTT para continuar',
    'Selecciona una frecuencia FM de radioaficionado en la Radtel',
    'Enlace de voz no disponible',
    'Carga la batería antes de programar canales',
  ];
  factory LinkError.code(int code) => LinkError(
    code >= 0 && code < reasons.length
        ? reasons[code]
        : 'La radio rechazó la solicitud',
    statusCode: code,
  );
}

class RadioLink {
  RadioLink(this.pipe, {int? session})
    : nonce = session ?? 1 + Random.secure().nextInt(0xfffffffe) {
    _rx = pipe.input.listen(
      _bytes,
      onError: (Object _) => _lose(),
      onDone: _lose,
    );
    _lost = pipe.loss.listen((_) => _lose());
  }
  final RadioPipe pipe;
  final int nonce;
  String get code => (nonce % 1000000).toString().padLeft(6, '0');
  final Framer framing = Framer();
  late final StreamSubscription<Uint8List> _rx;
  late final StreamSubscription<void> _lost;
  final _events = StreamController<Packet>.broadcast();
  Stream<Packet> get events => _events.stream;
  void Function()? onLost;
  void Function(Snapshot)? onStatus;
  String? _firmware;
  bool _closed = false,
      _paired = false,
      _uploading = false,
      _cancel = false,
      _linked = false;
  bool get active => _paired && !_closed;
  bool get transferring => _uploading;
  bool get linked => _linked;
  Timer? _ping;
  int _next = 0, _errors = 0;
  Completer<Packet>? _reply;
  int _wantedOp = 0, _wantedSeq = 0;
  bool get busy => _reply != null;
  Future<void> _ordered = Future.value();

  void _bytes(Uint8List bytes) {
    if (_closed) return;
    for (final p in framing.feed(bytes)) {
      if (p.nonce != nonce) continue;
      if (p.op == Op.ended && _paired) {
        _lose();
        return;
      }
      if (p.op == _wantedOp &&
          p.seq == _wantedSeq &&
          p.data.isNotEmpty &&
          _reply != null &&
          !_reply!.isCompleted) {
        _reply!.complete(p);
      } else if (_paired &&
          _linked &&
          [Op.pressed, Op.mic, Op.released].contains(p.op)) {
        _events.add(p);
      }
    }
  }

  void _lose() {
    if (_closed) return;
    unawaited(close(notify: false));
    onLost?.call();
  }

  Future<Uint8List> _request(
    int op,
    List<int> data, {
    int attempts = 3,
    int timeout = 870,
    void Function(int)? sequence,
  }) {
    final r = _ordered.then((_) => _run(op, data, attempts, timeout, sequence));
    _ordered = r.then<void>((_) {}).catchError((Object _) {});
    return r;
  }

  Future<Uint8List> _run(
    int op,
    List<int> data,
    int attempts,
    int timeout,
    void Function(int)? sequence,
  ) async {
    if (_closed || (!_paired && op != Op.hello)) {
      throw const LinkError('Vuelve a enlazar la Radtel');
    }
    _next = (_next + 1) & 255;
    final request = Packet(op, _next, nonce, data);
    sequence?.call(request.seq);
    _wantedOp = op | 0x80;
    _wantedSeq = request.seq;
    try {
      for (int i = 0; i < attempts; i++) {
        if (_closed) throw const LinkError('Se cerró la sesión');
        final reply = _reply = Completer<Packet>();
        try {
          await pipe
              .write(request.encode())
              .timeout(const Duration(seconds: 3));
          final p = await reply.future.timeout(Duration(milliseconds: timeout));
          if (p.data.first != 0) throw LinkError.code(p.data.first);
          return p.data.sublist(1);
        } on TimeoutException {
          if (i == attempts - 1) rethrow;
        }
      }
    } finally {
      _reply = null;
    }
    throw const LinkError('No hubo respuesta');
  }

  Future<Snapshot> handshake({
    Duration timeout = const Duration(seconds: 50),
  }) async {
    final watch = Stopwatch()..start();
    while (!_closed && watch.elapsed < timeout) {
      try {
        final raw = await _request(Op.hello, [1], attempts: 1, timeout: 600);
        final view = Snapshot.parse(raw);
        _firmware = view.version;
        _paired = true;
        _linked = view.linked;
        _ping = Timer.periodic(
          const Duration(milliseconds: 1800),
          (_) => checkSession(),
        );
        onStatus?.call(view);
        return view;
      } on LinkError catch (e) {
        if (e.message != LinkError.reasons[1]) rethrow;
      } on TimeoutException {
        // The UART may be switching between 9600 and 115200 while searching.
      }
      await Future<void>.delayed(const Duration(milliseconds: 380));
    }
    throw const LinkError(
      'La Radtel no confirmó el código. Abre * → 0 y vuelve a intentar.',
    );
  }

  Future<void> checkSession() async {
    if (!active || busy || _uploading) return;
    try {
      if (_linked) {
        final short = await _request(Op.status, [1], attempts: 1);
        if (short.length != 1 || short.first & 1 == 0) {
          _lose();
          return;
        }
      } else {
        await refresh(attempts: 1);
      }
      _errors = 0;
    } catch (_) {
      if (++_errors >= 2) _lose();
    }
  }

  Snapshot _status(Uint8List data) {
    final view = Snapshot.parse(data);
    if (view.linked != _linked) {
      throw const LinkError('Cambió el modo en la radio');
    }
    onStatus?.call(view);
    return view;
  }

  Future<Snapshot> refresh({int attempts = 3}) async =>
      _status(await _request(Op.status, [], attempts: attempts));
  Future<Snapshot> select(int index) async {
    if (index < 1 || index > 990) throw LinkError.code(3);
    return _status(await _request(Op.memory, le16(index)));
  }

  Future<Snapshot> setVfo(int index, int hz, {int? mode}) async {
    if (index < 0 ||
        index > 2 ||
        hz < 0 ||
        hz > 1300000000 ||
        (mode != null &&
            (mode < 0 ||
                mode >= vfoModes.length ||
                (isTetra(mode) && !hasSpectrum(_firmware))))) {
      throw LinkError.code(3);
    }
    return _status(await _request(Op.vfo, [index, ...le32(hz), mode ?? 255]));
  }

  Future<Sweep?> sweep(int center, int step) async {
    if (!hasSpectrum(_firmware)) throw LinkError.code(6);
    if (step < 0 || step >= Sweep.spacing.length) throw LinkError.code(3);
    if (!active || _linked || _uploading || editing) throw LinkError.code(4);
    final data = await _request(Op.waterfall, [
      step,
      if (step != 0) ...le32(center),
    ], attempts: 1);
    return Sweep.decode(data, step);
  }

  Future<Channel?> readChannel(int from) async {
    if (from < 1 || from > 990) throw LinkError.code(3);
    final raw = await _request(Op.channel, le16(from));
    if (raw.isEmpty) return null;
    final channel = Channel.parse(raw);
    if (channel.index < from || channel.index > 990) {
      throw const LinkError('Índice incorrecto');
    }
    return channel;
  }

  Future<Memory> readMemory(int index) async {
    if (!active || _linked || _uploading) throw LinkError.code(4);
    if (index < 1 || index > 990) throw LinkError.code(3);
    final bytes = Uint8List(128);
    int? gen;
    for (int part = 0; part < 4; part++) {
      final raw = await _request(Op.readRecord, [...le16(index), part]);
      if (raw.length != 36) throw LinkError.code(7);
      gen ??= u32(raw, 0);
      if (gen != u32(raw, 0)) {
        throw const LinkError('El perfil cambió durante la lectura');
      }
      bytes.setRange(part * 32, part * 32 + 32, raw, 4);
    }
    return Memory(index, gen!, bytes);
  }

  bool _editing = false, _cancelEdit = false;
  bool get editing => _editing;
  void cancelEdit() {
    _cancelEdit = true;
  }

  Future<Memory> commit(
    Memory original,
    Memory changed, {
    void Function()? proposed,
  }) async {
    if (_editing || _linked || _uploading || !active) throw LinkError.code(4);
    if (original.index != changed.index ||
        changed.generation != original.generation) {
      throw LinkError.code(7);
    }
    final next = changed.copy()..validate(firmware: _firmware);
    if (original.same(next)) {
      throw const LinkError('No hay cambios para guardar');
    }
    _editing = true;
    _cancelEdit = false;
    int? seq;
    bool confirmed = false;
    try {
      final current = await readMemory(original.index);
      if (current.generation != original.generation ||
          !current.same(original)) {
        throw const LinkError(
          'La memoria cambió en la radio. Vuelve a leerla antes de guardar',
        );
      }
      if (_cancelEdit) throw const LinkError('Cambio cancelado');
      await _request(Op.propose, [
        ...le16(next.index),
        ...next.bytes,
      ], sequence: (value) => seq = value);
      proposed?.call();
      final elapsed = Stopwatch()..start();
      while (active && elapsed.elapsed.inSeconds < 52) {
        if (!_cancelEdit) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
        final raw = await _request(_cancelEdit ? Op.discard : Op.result, [
          ...le16(next.index),
          seq!,
        ], timeout: 2400);
        if (raw.length != 1) throw LinkError.code(7);
        if (raw[0] == 1) continue;
        confirmed = true;
        if (raw[0] == 3) {
          throw const LinkError('Cambio cancelado o sin confirmar');
        }
        if (raw[0] != 2) {
          throw const LinkError(
            'No se pudo guardar. Revisa la memoria en la Radtel',
          );
        }
        final check = await readMemory(next.index);
        if (!next.same(check) || check.generation == original.generation) {
          throw const LinkError(
            'La lectura de comprobación no coincide. Vuelve a leer el canal',
          );
        }
        return check;
      }
      throw const LinkError('Sin confirmación. Vuelve a leer la memoria');
    } finally {
      if (!confirmed && seq != null && active) {
        try {
          await _request(Op.discard, [...le16(next.index), seq!], attempts: 1);
        } catch (_) {}
      }
      _editing = false;
    }
  }

  Future<Snapshot> internet(
    bool value, {
    int destination = 0,
    bool private = false,
  }) async {
    if (!active ||
        _uploading ||
        (value && (destination <= 0 || destination >= 0xffffff))) {
      throw LinkError.code(4);
    }
    final result = await _request(Op.internet, [
      value ? 1 : 0,
      ...le32(destination),
      private ? 1 : 0,
    ]);
    _linked = value;
    return _status(result);
  }

  Future<void> listenAudio(int op, int seq, Uint8List data) async {
    if (!active ||
        !_linked ||
        !((op == Op.incoming && data.length == 4) ||
            (op == Op.play && data.length == 27) ||
            (op == Op.finish && data.isEmpty))) {
      throw const LinkError('El audio de internet está apagado');
    }
    await pipe.write(Packet(op, seq, nonce, data).encode());
  }

  Future<void> upload(
    int mode,
    Uint8List image,
    void Function(double) progress,
  ) async {
    if (!active || _uploading || _linked) throw LinkError.code(4);
    if ((mode != 0 && mode != 1) ||
        image.length < PictureMode.values[mode].minLength ||
        image.length > maxPictureBytes) {
      throw LinkError.code(3);
    }
    _uploading = true;
    _cancel = false;
    try {
      final sum = crc16(image);
      await _request(Op.image, [mode, ...le16(image.length), ...le16(sum)]);
      int n = 0;
      while (n < image.length) {
        if (_cancel) throw const LinkError('Transferencia cancelada');
        final end = min(n + 128, image.length);
        final raw = await _request(Op.pixels, [
          ...le16(n),
          ...image.sublist(n, end),
        ], attempts: 5);
        if (raw.length != 2 || u16(raw, 0) != end) throw LinkError.code(7);
        n = end;
        progress(n / image.length);
      }
      if (_cancel) throw const LinkError('Transferencia cancelada');
      final result = _status(await _request(Op.prepare, le16(sum)));
      if (!result.staged) throw LinkError.code(7);
    } catch (_) {
      if (active) {
        try {
          _status(await _request(Op.cancel, [], attempts: 1));
        } catch (_) {}
      }
      rethrow;
    } finally {
      _uploading = false;
    }
  }

  Future<void> cancelImage() async {
    if (_uploading) {
      _cancel = true;
      return;
    }
    _status(await _request(Op.cancel, []));
  }

  Future<void> close({bool notify = true}) async {
    if (_closed) return;
    _closed = true;
    _ping?.cancel();
    _cancel = true;
    final paired = _paired;
    _paired = false;
    _linked = false;
    if (_reply != null && !_reply!.isCompleted) {
      _reply!.complete(Packet(_wantedOp, _wantedSeq, nonce, [2]));
    }
    if (notify && paired) {
      try {
        await pipe
            .write(Packet(Op.goodbye, (_next + 1) & 255, nonce).encode())
            .timeout(const Duration(milliseconds: 300));
      } catch (_) {}
    }
    await _rx.cancel();
    await _lost.cancel();
    await _events.close();
    await pipe.close();
  }
}
