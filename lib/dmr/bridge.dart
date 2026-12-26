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
    this.radioRecoversLoss = false,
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
  final bool radioRecoversLoss;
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
  bool _closing = false, _off = false, _started = false;
  // BLE notifications from the UART can contain several 60 ms blocks
  // together. Use a short, bounded reserve before releasing the first
  // frame. The radio has only 80 ms of initial DAC audio on this path.
  static const _period = 60, _returnReserve = 300, _micReserve = 190;
  static const _window = 12;
  int? _stopAfter;
  int _closeUntil = 0;
  bool _speechBefore = false;
  int _writing = 0;
  int losses = 0, sent = 0, received = 0;
  int get delivered => sent + received;
  TalkState state = TalkState.idle;
  final _queue = <int, Uint8List>{};
  final _random = Random.secure();

  void _readClock() {
    if (_time.isRunning) _now = _time.elapsedMilliseconds;
  }

  void _begin(int stream, int next, TalkState mode) {
    _stream = stream;
    _start = _last = _now;
    _due = _start;
    _started = false;
    _closing = false;
    _sent = 0;
    _stopAfter = null;
    _closeUntil = 0;
    _speechBefore = false;
    _next = next;
    _queue.clear();
    state = mode;
    changed();
  }

  void _accept(int seq, Uint8List audio) {
    if (audio.length != 27) return;
    final offset = (seq - _next) & 255;
    if (offset > 127 || _queue.containsKey(seq)) return;
    // A UDP terminator can overtake voice that's still inside our window.
    // Only accept holes in this call, strictly before its original end.
    if (_closing) {
      if (state != TalkState.receiving ||
          (_queue.isEmpty && _now >= _closeUntil) ||
          offset >= _window ||
          offset >= ((_stopAfter! - _next) & 255)) {
        return;
      }
      if (!_started && _queue.isEmpty) _due = _now + _period;
      _queue[seq] = audio;
      _last = _now;
      return;
    }
    if (!_started && _queue.isEmpty) {
      _due = state == TalkState.sending
          ? max(_start + 320, _now + _micReserve)
          : _now + _returnReserve;
    }
    if (offset >= _window) {
      // Avoid ever replaying speech seconds late after a stalled link.
      losses += offset;
      _speechBefore = false;
      _queue.clear();
      _next = seq;
      _due = _now + (_started ? 0 : _period);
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
    } else if (state == TalkState.sending) {
      if (p.op == Op.mic && p.data.length == 28 && p.data.first == _call) {
        _accept(p.seq, p.data.sublist(1));
      } else if (p.op == Op.released &&
          p.data.length == 1 &&
          p.data.first == _call) {
        _finish(p.seq);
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
    }
    if (f.stream != _stream || f.source != _rxSource) return;
    if (_closing && !f.voice) return;
    if (f.header && _queue.isEmpty && !_started) {
      if (((f.seq + 1 - _next) & 255) < 8) _next = (f.seq + 1) & 255;
      return;
    }
    if (f.end) {
      if (((f.seq - _next) & 255) > 32) return;
      _finish(f.seq);
    } else if (f.voice) {
      _accept(f.seq, f.audio);
    }
  }

  void _finish(int after) {
    _closing = true;
    _stopAfter = after;
    final left = (after - _next) & 255;
    if (state == TalkState.receiving && left > 0 && left <= _window) {
      _closeUntil = _now + _period;
    }
    if (_queue.isEmpty) {
      if (_closeUntil <= _now) _end();
    } else if (!_started) {
      // A complete short call already has all its audio available.
      _due = min(_due, _now + _period);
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
    if (!_started && _closing && _queue.isEmpty) {
      if (_next == _stopAfter || _now >= _closeUntil) _end();
      return;
    }
    if (!_started) {
      // Require both the physical PTT and a matching voice block. Put
      // the header just ahead of the first block, even on a slow link.
      if (_queue.isEmpty || _now < _due - _period) return;
      _started = true;
      _due = max(_due, _now + 52);
      if (state == TalkState.sending) {
        _emit(
          0,
          0x21,
          account.isTerminal ? codec.linkControl() : codec.control(),
        );
      } else {
        _play(Op.incoming, 0, le32(_rxSource));
      }
      return;
    }
    if (_now < _due) return;
    if (_closing &&
        (_stopAfter == _next || (_queue.isEmpty && _now >= _closeUntil))) {
      _end();
      return;
    }
    if (_queue.isEmpty) return;
    var block = _queue.remove(_next);
    var step = 1;
    if (block == null) {
      losses++;
      final after = (_next + 1) & 255;
      // Firmware 1.50e fills one missing 60 ms packet. Present the next
      // packet in this slot, with its true sequence, to give the decoder
      // time for its repair window. Never alter the microphone uplink.
      if (state == TalkState.receiving &&
          radioRecoversLoss &&
          _speechBefore &&
          _stopAfter != after &&
          _queue.containsKey(after)) {
        step = 2;
        block = _queue.remove(after);
      }
    }
    final voice = block ?? DmrBursts.silentVoice();
    if (state == TalkState.sending) {
      sent++;
      final idx = _sent % 6;
      _emit(
        _sent + 1,
        idx == 0 ? 0x10 : idx,
        account.isTerminal ? voice : codec.voice(idx, voice),
      );
    } else {
      received++;
      _play(Op.play, _sent + step - 1, voice);
      _speechBefore = block != null && _endsInSpeech(voice);
    }
    _sent += step;
    _next = (_next + step) & 255;
    // Allow one coarse 16 ms scheduler tick of catch-up. Clamping this
    // to 52 ms continuously falls behind on a 15.625 ms platform clock.
    _due = max(_now + 43, _due + _period) + (step - 1) * _period;
    if (_sent == 1 || _sent % 8 == 0) changed();
  }

  static bool _endsInSpeech(Uint8List audio) {
    for (int i = 0; i < DmrBursts.silence.length; i++) {
      if (audio[18 + i] != DmrBursts.silence[i]) return true;
    }
    return false;
  }

  void _end() {
    final previous = state;
    if (previous == TalkState.idle) return;
    state = TalkState.idle;
    _queue.clear();
    _lastStop = _now;
    _lastStream = _stream;
    if (!_started) {
      changed();
      return;
    }
    _started = false;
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
