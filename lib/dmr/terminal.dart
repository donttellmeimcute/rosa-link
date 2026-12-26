// SPDX-License-Identifier: GPL-3.0-or-later
part of 'network.dart';

// BrandMeister REWIND / Open DMR Terminal. Field definitions:
// https://github.com/BrandMeister/DigestPlay/blob/master/Rewind.h
// Only the REWIND envelope and terminal fields are little endian. Full
// link control inside the voice header is a standard network-order DMR LC.
const _keep = 0x0000,
    _close = 0x0001,
    _challenge = 0x0002,
    _auth = 0x0003,
    _redirect = 0x0008,
    _subscribe = 0x0901,
    _cancel = 0x0902,
    _voiceHeader = 0x0911,
    _terminator = 0x0912,
    _audio = 0x0920,
    _embedded = 0x0927,
    _superHeader = 0x0928,
    _failure = 0x0929;
const _privateVoice = 5, _groupVoice = 7;

Uint8List _words(int value, [int? second]) {
  final data = ByteData(second == null ? 4 : 8)
    ..setUint32(0, value, Endian.little);
  if (second != null) data.setUint32(4, second, Endian.little);
  return data.buffer.asUint8List();
}

class _Rewind {
  const _Rewind(this.type, this.seq, this.payload);
  final int type, seq;
  final Uint8List payload;

  static const signature = 'REWIND01';
  static Uint8List encode(
    int type,
    int seq,
    List<int> payload, {
    bool realtime = false,
  }) {
    final bytes = Uint8List(18 + payload.length)
      ..setAll(0, signature.codeUnits);
    ByteData.sublistView(bytes)
      ..setUint16(8, type, Endian.little)
      ..setUint16(10, realtime ? 1 : 0, Endian.little)
      ..setUint32(12, seq, Endian.little)
      ..setUint16(16, payload.length, Endian.little);
    return bytes..setAll(18, payload);
  }

  static _Rewind? parse(Uint8List raw) {
    if (raw.length < 18 || !_has(raw, signature)) return null;
    final fields = ByteData.sublistView(raw);
    if (fields.getUint16(16, Endian.little) != raw.length - 18) return null;
    return _Rewind(
      fields.getUint16(8, Endian.little),
      fields.getUint32(12, Endian.little),
      Uint8List.sublistView(raw, 18),
    );
  }
}

class OpenTerminal extends DmrNetwork {
  OpenTerminal(
    super.account, {
    required super.onState,
    required super.onFrame,
    super.retry,
    super.heartbeat,
  });

  @override
  DmrProtocol get protocol => DmrProtocol.odtp;

  final _clock = Stopwatch();
  int _controlSeq = 0, _voiceSeq = 0, _stream = 0, _uplink = 0;
  bool _authenticated = false;
  _Call? _incoming;
  int? _endWire;
  int _endDeadline = 0;
  Timer? _tailTimer;
  int get _kind => account.private ? _privateVoice : _groupVoice;
  // A private echo is a call *to us*, from the selected parrot service.
  int get _target => account.private ? account.id : account.destination;

  bool _control(int type, [List<int> data = const []]) =>
      _send(_Rewind.encode(type, _controlSeq++, data));

  @override
  bool _ping() => _control(_keep, [
    ..._words(account.id),
    0x21,
    ...'RosaLink 0.1.0'.codeUnits,
  ]);

  @override
  void _start() {
    _controlSeq = _voiceSeq = _stream = _uplink = 0;
    _authenticated = false;
    _incoming = null;
    _clock
      ..reset()
      ..start();
    _step(NetPhase.login, _ping);
  }

  // A repeated hello or subscription gets a fresh routine sequence. Only
  // answer one challenge per attempt. Never redirect a credential or
  // silently retry it against Homebrew.
  void _step(NetPhase next, bool Function() write) {
    _timer?.cancel();
    _transition(next);
    if (!write()) {
      _fail('No se pudo enviar la solicitud ODTP');
      return;
    }
    int attempts = 1;
    _timer = Timer.periodic(retry, (_) {
      if (attempts++ >= 3) {
        _fail(switch (next) {
          NetPhase.login =>
            'El servidor no respondió a ODTP en UDP ${account.port}. Comprueba el servidor y la conexión.',
          NetPhase.authenticating =>
            'El servidor no confirmó la autenticación ODTP. Revisa la clave de hotspot.',
          _ => 'El servidor no confirmó la suscripción ODTP al destino.',
        });
      } else if (next != NetPhase.authenticating && !write()) {
        _fail('No se pudo enviar la solicitud ODTP');
      }
    });
  }

  // Service 0x21 subscribes directly. It does not require the separate
  // Simple Application service's configuration or repeater registration.
  bool _subscribeVoice() => _control(_subscribe, _words(_kind, _target));

  bool _confirmed(Uint8List data) {
    if (data.isEmpty) return true;
    if (data.length != 8) return false;
    final b = ByteData.sublistView(data);
    return b.getUint32(0, Endian.little) == _kind &&
        b.getUint32(4, Endian.little) == _target;
  }

  @override
  void _receive(Uint8List raw) {
    final p = _Rewind.parse(raw);
    if (p == null) return;
    switch (p.type) {
      case _redirect:
        _fail(
          'El servidor solicita cambiar de dirección. Selecciona el servidor de BrandMeister manualmente.',
        );
        return;
      case _close:
      case _failure:
        // Never render an arbitrary UDP payload as an instruction.
        final stage = switch (phase) {
          NetPhase.login => 'el registro del ID',
          NetPhase.authenticating =>
            'la autenticación. Revisa la clave de hotspot',
          NetPhase.configuring => 'la suscripción de voz',
          _ => 'la llamada',
        };
        _authenticated = false;
        _fail('BrandMeister cerró la sesión ODTP durante $stage.');
        return;
      case _challenge:
        if (phase != NetPhase.login) {
          // A duplicate challenge may race the response. The auth timer
          // bounds this wait without sending the password digest again.
          if (phase != NetPhase.authenticating) {
            _fail(
              'BrandMeister pide renovar el acceso ODTP. Vuelve a conectar.',
            );
          }
          return;
        }
        if (p.payload.length != 4) return;
        final response = _response(p.payload);
        _clearSecret();
        _step(NetPhase.authenticating, () => _control(_auth, response));
        return;
      case _keep:
        if (phase == NetPhase.authenticating) {
          _authenticated = true;
          _step(NetPhase.configuring, _subscribeVoice);
        } else if (connected) {
          _unanswered = 0;
        }
        return;
      case _subscribe:
        if (phase == NetPhase.configuring && _confirmed(p.payload)) {
          _online();
        }
        return;
    }
    if (connected && _uplink == 0) _receiveVoice(p);
  }

  void _receiveVoice(_Rewind p) {
    final data = p.payload;
    final now = _clock.elapsedMilliseconds;
    if (_endWire != null && now >= _endDeadline) _finishIncoming();
    if (_incoming != null && now - _incoming!.last > 600) _incoming = null;
    switch (p.type) {
      case _superHeader:
        if (data.length != 32) return;
        final meta = ByteData.sublistView(data);
        _route(
          meta.getUint32(0, Endian.little),
          meta.getUint32(4, Endian.little),
          meta.getUint32(8, Endian.little),
          p.seq,
          now,
        );
      case _voiceHeader:
      case _embedded:
        if (p.type == _voiceHeader ? data.length != 12 : data.length != 9) {
          return;
        }
        final opcode = data[0] & 0x3f;
        if (opcode != 3 && opcode != 0) return;
        _route(
          opcode == 3 ? _privateVoice : _groupVoice,
          read24(data, 6),
          read24(data, 3),
          p.seq,
          now,
        );
      case >= _audio && < _embedded:
        final call = _incoming;
        if (call == null || data.length != 27) return;
        final end = _endWire;
        if (end != null && !call.inTail(p.seq, end)) return;
        final seq = call.audioSequence(p.seq, now);
        if (seq != null) _deliver(call, seq, data);
        if (end != null && !call.missingBefore(end)) _finishIncoming();
      case _terminator:
        final call = _incoming;
        if (call == null || (data.isNotEmpty && data.length != 12)) return;
        if (data.isNotEmpty &&
            (read24(data, 6) != call.source || read24(data, 3) != _target)) {
          return;
        }
        if (_endWire != null || !call.newer(p.seq)) return;
        // The terminator can overtake a small number of datagrams. Keep
        // only this call's missing positions open for one voice period.
        if (call.playing && call.missingBefore(p.seq)) {
          _endWire = p.seq;
          _endDeadline = now + 60;
          _tailTimer = Timer(const Duration(milliseconds: 60), _finishIncoming);
        } else {
          _finishIncoming();
        }
    }
  }

  void _finishIncoming({bool notify = true}) {
    final call = _incoming;
    _tailTimer?.cancel();
    _tailTimer = null;
    _endWire = null;
    _incoming = null;
    if (notify && call != null && call.playing) _deliver(call, call.next, null);
  }

  void _route(int kind, int source, int destination, int wire, int now) {
    final end = _endWire;
    if (end != null) {
      // Repeated headers cannot reopen the tail or move its deadline.
      final delta = (wire - end) & 0xffffffff;
      if (delta == 0 || delta >= 0x80000000) return;
      _finishIncoming();
    }
    if (kind != _kind ||
        destination != _target ||
        source <= 0 ||
        source >= 0xffffff ||
        (account.private
            ? source != account.destination
            : source == account.id)) {
      _incoming = null;
      return;
    }
    final previous = _incoming;
    if (previous != null && previous.source == source) {
      previous.metadata(wire);
      return;
    }
    _incoming = _Call(source, ++_stream, wire, now);
  }

  void _deliver(_Call call, int seq, Uint8List? voice) {
    onFrame(
      DmrFrame._(
        seq: seq & 255,
        source: call.source,
        destination: _target,
        terminal: account.id,
        private: account.private,
        stream: call.stream,
        flags: voice == null ? 0x22 : 0x10,
        audio: voice,
      ),
    );
  }

  // Voice headers and terminators are repeated with identical transport
  // sequence numbers. The next audio frame advances only once.
  bool _realtime(int type, Uint8List data, int copies) {
    final bytes = _Rewind.encode(type, _voiceSeq++, data, realtime: true);
    for (int i = 0; i < copies; ++i) {
      if (!_send(bytes)) return false;
    }
    return true;
  }

  @override
  bool send(int seq, int stream, int flags, Uint8List payload) {
    if (!connected || stream <= 0) return false;
    final bool ok;
    if (flags == 0x21 && payload.length == 12 && _uplink == 0) {
      _finishIncoming(notify: false);
      _uplink = stream;
      ok = _realtime(_voiceHeader, payload, 3);
    } else if (_uplink != stream) {
      return false;
    } else if (flags == 0x22 && payload.isEmpty) {
      _uplink = 0;
      ok = _realtime(_terminator, payload, 2);
    } else if ((flags == 0x10 || (flags >= 1 && flags <= 5)) &&
        payload.length == 27) {
      ok = _realtime(_audio, payload, 1);
    } else {
      return false;
    }
    if (!ok) _fail('Se interrumpió el envío de voz ODTP');
    return ok;
  }

  @override
  void _disconnect() {
    if (_authenticated) {
      if (_uplink != 0) _realtime(_terminator, Uint8List(0), 2);
      _control(_cancel);
      _control(_close);
    }
    _clock.stop();
    _authenticated = false;
    _uplink = 0;
    _finishIncoming(notify: _endWire != null);
  }
}

// Control packets and real-time packets have independent 32-bit counters.
// Count just 60 ms voice frames for the handheld's 8-bit jitter buffer.
class _Call {
  _Call(this.source, this.stream, this._wire, this.last);
  final int source, stream;
  int _wire, last;
  int next = 0;
  final _holes = <int, int>{};
  final _meta = <int>{};
  bool get playing => next != 0;

  bool newer(int wire) {
    final delta = (wire - _wire) & 0xffffffff;
    return delta > 0 && delta < 0x80000000;
  }

  void metadata(int wire) {
    // A super-header or a repeated LC may share a sequence with audio.
    if (playing && newer(wire) && ((wire - _wire) & 0xffffffff) < 8) {
      _meta.add(wire);
    }
  }

  bool missingBefore(int end) {
    if (_holes.isNotEmpty) return true;
    final distance = (end - _wire) & 0xffffffff;
    if (distance >= 8) return false;
    for (int i = 1; i < distance; i++) {
      if (!_meta.contains((_wire + i) & 0xffffffff)) return true;
    }
    return false;
  }

  bool inTail(int wire, int end) {
    if (_holes.containsKey(wire)) return true;
    final distance = (end - _wire) & 0xffffffff;
    return distance < 8 &&
        newer(wire) &&
        ((wire - _wire) & 0xffffffff) < distance;
  }

  int? audioSequence(int wire, int now) {
    final delta = (wire - _wire) & 0xffffffff;
    if (playing) {
      if (delta == 0) return null;
      if (delta >= 0x80000000) return _holes.remove(wire);
      // Preserve space in the playout buffer for a late datagram. A
      // bigger jump starts a new window without replaying stale audio.
      if (delta < 8) {
        for (int i = 1; i < delta; i++) {
          final missing = (_wire + i) & 0xffffffff;
          if (!_meta.contains(missing)) _holes[missing] = next++;
        }
      }
      _holes.removeWhere((_, n) => next - n >= 8);
      _meta.removeWhere((n) => ((wire - n) & 0xffffffff) < 0x80000000);
    }
    last = now;
    _wire = wire;
    return next++;
  }
}
