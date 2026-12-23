// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import '../radio/protocol.dart';
import 'bursts.dart';
import 'network.dart';

enum TalkState { idle, sending, receiving }

typedef ToDevice = Future<void> Function(int op, int seq, Uint8List bytes);
typedef ToMaster =
    bool Function(int seq, int stream, int flags, Uint8List bytes);

/// No button or network event starts outgoing speech. Only a press event
/// from the approved radio can initiate an uplink. All timing is monotonic.
class VoiceBridge {
  VoiceBridge(
    this.account, {
    required this.toRadio,
    required this.toNetwork,
    required this.changed,
    required this.failure,
    bool timed = true,
  }) : codec = DmrBursts(
         source: account.id,
         target: account.destination,
         private: account.private,
         color: account.color,
       ) {
    if (timed) {
      _time.start();
      _timer = Timer.periodic(
        const Duration(milliseconds: 8),
        (_) => tick(_time.elapsedMilliseconds),
      );
    }
  }
  final RadioAccount account;
  final ToDevice toRadio;
  final ToMaster toNetwork;
  final DmrBursts codec;
  final void Function() changed;
  final void Function(String error) failure;
  final _time = Stopwatch();
  Timer? _timer;
  int _now = 0,
      _due = 0,
      _last = 0,
      _start = 0,
      _next = 0,
      _stream = 0,
      _call = -1,
      _sent = 0;
  int _rxSource = 0, _lastStream = 0, _lastStop = -2000;
  int get rxSource => _rxSource;
  bool _closing = false, _off = false;
  int? _stopAfter;
  int _writing = 0;
  int losses = 0, delivered = 0;
  TalkState state = TalkState.idle;
  final _queue = <int, Uint8List>{};
  final _random = Random.secure();

  void _readClock() {
    if (_time.isRunning) _now = _time.elapsedMilliseconds;
  }

  void _begin(int stream, int next, TalkState mode) {
    _stream = stream;
    _start = _last = _now;
    _due = _start + (mode == TalkState.sending ? 130 : 100);
    _closing = false;
    _sent = 0;
    _stopAfter = null;
    _next = next;
    _queue.clear();
    state = mode;
    changed();
  }

  void _accept(int seq, Uint8List audio) {
    if (_closing || audio.length != 27) return;
    final offset = (seq - _next) & 255;
    if (offset > 127 || _queue.containsKey(seq)) return;
    if (offset >= 8) {
      // Avoid ever replaying speech seconds late after a stalled link.
      losses += offset;
      _queue.clear();
      _next = seq;
      _due = _now;
    }
    _queue[seq] = audio;
    _last = _now;
  }

  void fromDevice(Packet p) {
    if (_off) return;
    _readClock();
    if (p.op == Op.pressed && p.data.length == 1 && state == TalkState.idle) {
      if (p.data[0] == _call && _now - _lastStop < 1000) return;
      _call = p.data[0];
      _begin(1 + _random.nextInt(0xfffffffe), 0, TalkState.sending);
      _emit(
        0,
        0x21,
        account.isTerminal ? codec.linkControl() : codec.control(),
      );
    } else if (state == TalkState.sending) {
      if (p.op == Op.mic && p.data.length == 28 && p.data.first == _call) {
        _accept(p.seq, p.data.sublist(1));
      } else if (p.op == Op.released &&
          p.data.length == 1 &&
          p.data.first == _call) {
        _closing = true;
        _stopAfter = p.seq;
        if (_queue.isEmpty) _end();
      }
    }
  }

  void fromMaster(DmrFrame f) {
    if (_off || state == TalkState.sending || !account.accepts(f)) return;
    _readClock();
    if (state == TalkState.idle) {
      if (f.end || f.stream == _lastStream && _now - _lastStop < 1000) return;
      _rxSource = f.source;
      _begin(
        f.stream,
        f.header ? (f.seq + 1) & 255 : f.seq,
        TalkState.receiving,
      );
      _play(Op.incoming, 0, le32(f.source));
    }
    if (f.stream != _stream || f.source != _rxSource) return;
    if (f.header && _queue.isEmpty && _sent == 0) {
      if (((f.seq + 1 - _next) & 255) < 8) _next = (f.seq + 1) & 255;
      return;
    }
    if (f.end) {
      if (((f.seq - _next) & 255) > 32) return;
      _stopAfter = f.seq;
      _closing = true;
      if (_queue.isEmpty) _end();
    } else if (f.voice) {
      _accept(f.seq, f.audio);
    }
  }

  void _play(int op, int seq, Uint8List audio) {
    if (_writing > 3) {
      failure('Bluetooth no da abasto. Se cerró el audio.');
      return;
    }
    _writing++;
    unawaited(
      toRadio(op, seq & 255, audio)
          .catchError((Object error) {
            if (!_off) failure('Se interrumpió el audio Bluetooth');
          })
          .whenComplete(() {
            _writing--;
          }),
    );
  }

  void _emit(int seq, int flags, Uint8List data) {
    if (!toNetwork(seq & 255, _stream, flags, data) && !_off) {
      failure('La red dejó de aceptar voz');
    }
  }

  void tick(int now) {
    if (_off) return;
    _now = now;
    if (state == TalkState.idle) return;
    if (_now - _start > 180000 || _now - _last > 600) {
      _end();
      return;
    }
    if (_now < _due) return;
    if (_stopAfter == _next && _closing || _queue.isEmpty && _closing) {
      _end();
      return;
    }
    if (_queue.isEmpty) return;
    final block = _queue.remove(_next);
    if (block == null) losses++;
    final voice = block ?? DmrBursts.silentVoice();
    if (state == TalkState.sending) {
      final idx = _sent % 6;
      _emit(
        _sent + 1,
        idx == 0 ? 0x10 : idx,
        account.isTerminal ? voice : codec.voice(idx, voice),
      );
    } else {
      _play(Op.play, _sent, voice);
    }
    _sent++;
    delivered++;
    _next = (_next + 1) & 255;
    _due = max(_now + 40, _due + 60);
    if (_sent % 8 == 0) changed();
  }

  void _end() {
    final previous = state;
    if (previous == TalkState.idle) return;
    state = TalkState.idle;
    _queue.clear();
    _lastStop = _now;
    _lastStream = _stream;
    if (previous == TalkState.sending) {
      _emit(
        _sent + 1,
        0x22,
        account.isTerminal ? Uint8List(0) : codec.control(end: true),
      );
    } else {
      _play(Op.finish, _sent, Uint8List(0));
    }
    changed();
  }

  void dispose() {
    if (_off) return;
    _off = true;
    _timer?.cancel();
    _time.stop();
    _end();
  }
}
