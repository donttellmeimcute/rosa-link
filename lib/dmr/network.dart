// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'bursts.dart';

enum Provider {
  bm('BrandMeister', '3102.master.brandmeister.network'),
  tgif('TGIF', 'tgif.network');

  const Provider(this.title, this.server);
  final String title, server;
}

class RadioAccount {
  const RadioAccount({
    required this.provider,
    required this.server,
    required this.port,
    required this.callsign,
    required this.id,
    required this.essid,
    required this.destination,
    required this.private,
    this.slot = 2,
    this.color = 1,
  });
  final Provider provider;
  final String server, callsign;
  final int port, id, essid, destination, slot, color;
  final bool private;
  int get terminal => id * 100 + essid;
  String get secretKey =>
      'rosa_link.${provider.name}.${server.toLowerCase()}.$port.$terminal';
  void validate() {
    if (!RegExp(r'^[A-Z0-9]{3,8}$').hasMatch(callsign) ||
        !RegExp('[0-9]').hasMatch(callsign) ||
        !RegExp('[A-Z]').hasMatch(callsign)) {
      throw const FormatException('Comprueba el indicativo de la Radtel');
    }
    if (id < 100000 || id > 9999999 || essid < 0 || essid > 99) {
      throw const FormatException('Revisa el ID DMR y el sufijo de dos cifras');
    }
    if (destination <= 0 ||
        destination >= 0xffffff ||
        slot < 1 ||
        slot > 2 ||
        color < 0 ||
        color > 15) {
      throw const FormatException('Revisa el destino, el color y la ranura');
    }
    if (port < 1 ||
        port > 65535 ||
        server.length > 253 ||
        server.isEmpty ||
        (InternetAddress.tryParse(server) == null &&
            !server
                .split('.')
                .every(
                  (x) => RegExp(
                    r'^[a-zA-Z0-9](?:[-a-zA-Z0-9]{0,61}[a-zA-Z0-9])?$',
                  ).hasMatch(x),
                ))) {
      throw const FormatException(
        'Introduce el servidor sin https y su puerto UDP',
      );
    }
  }

  Uint8List _head(String command) =>
      Uint8List.fromList([...ascii.encode(command), ...idBytes(terminal)]);

  // Homebrew's fixed 294-byte configuration payload describes a terminal,
  // not the channel selected on the handheld. Use the same nominal simplex
  // reference as software DMO clients. Never pass it to the VFO or the PA.
  static const _referenceHz = '438800000';
  Uint8List config() {
    String pad(String value, int length) =>
        value.padRight(length).substring(0, length);
    final values = [
      pad(callsign, 8),
      _referenceHz, // 16..24 RX
      _referenceHz, // 25..33 TX
      '01', // Nominal protocol field only. No RF is generated.
      color.toString().padLeft(2, '0'),
      '0.000000',
      '0.0000000',
      '000',
      pad('Internet', 20),
      pad('BLE terminal, no RF', 19),
      '4', // Offset 97 is simplex/DMO. TS1/TS2 goes in DMRD byte 15 only.
      pad('https://github.com/donttellmeimcute/rosa-link', 124),
      pad('RosaLink-0.1.0', 40),
      pad('MMDVM_RosaLink_RT950Pro_BLE', 40),
    ];
    final raw = Uint8List.fromList([
      ..._head('RPTC'),
      ...ascii.encode(values.join()),
    ]);
    if (raw.length != 302) throw StateError('Longitud RPTC incorrecta');
    return raw;
  }

  Uint8List frame(int seq, int stream, int frameBits, Uint8List payload) {
    if (payload.length != 33 || stream <= 0 || stream > 0xffffffff) {
      throw const FormatException('Trama o flujo DMR no válido');
    }
    final data = Uint8List(55)..setAll(0, _head('DMRD').sublist(0, 4));
    data[4] = seq;
    put24(data, 5, id);
    put24(data, 8, destination);
    data.setAll(11, idBytes(terminal));
    data[15] = (slot == 2 ? 0x80 : 0) | (private ? 0x40 : 0) | frameBits;
    data.setAll(16, idBytes(stream));
    data.setAll(20, payload);
    return data;
  }

  bool accepts(DmrFrame f) =>
      slot == f.slot &&
      private == f.private &&
      (private
          ? f.destination == id && f.source == destination
          : f.destination == destination && f.source != id);
}

Uint8List idBytes(int id) =>
    (ByteData(4)..setUint32(0, id)).buffer.asUint8List();

bool _has(Uint8List raw, String cmd) {
  if (raw.length < cmd.length) return false;
  for (int i = 0; i < cmd.length; i++) {
    if (raw[i] != cmd.codeUnitAt(i)) return false;
  }
  return true;
}

class DmrFrame {
  DmrFrame._(this._raw);
  final Uint8List _raw;
  int get seq => _raw[4];
  int get source => read24(_raw, 5);
  int get destination => read24(_raw, 8);
  int get terminal => ByteData.sublistView(_raw).getUint32(11);
  int get slot => _raw[15] & 128 == 0 ? 1 : 2;
  bool get private => _raw[15] & 64 != 0;
  int get flags => _raw[15] & 63;
  int get stream => ByteData.sublistView(_raw).getUint32(16);
  bool get header => flags == 0x21;
  bool get end => flags == 0x22;
  bool get voice => flags == 0x10 || (flags >= 1 && flags <= 5);
  int get ber => _raw.length > 53 ? _raw[53] : 0;
  Uint8List get audio {
    if (!voice) throw StateError('Se esperaba voz');
    return DmrBursts.extractVoice(_raw.sublist(20, 53));
  }

  static DmrFrame? parse(Uint8List data) {
    if ((data.length != 55 && data.length != 53) || !_has(data, 'DMRD')) {
      return null;
    }
    final f = DmrFrame._(data);
    if (f.source == 0 ||
        f.destination == 0 ||
        f.stream == 0 ||
        (!f.header && !f.end && !f.voice)) {
      return null;
    }
    return f;
  }
}

enum NetPhase {
  offline,
  resolving,
  login,
  authenticating,
  configuring,
  online,
  failed,
}

class Homebrew {
  Homebrew(
    this.account, {
    required this.onState,
    required this.onFrame,
    this.retry = const Duration(seconds: 3),
    this.heartbeat = const Duration(seconds: 5),
  });
  final RadioAccount account;
  final void Function(NetPhase phase, String? reason) onState;
  final void Function(DmrFrame frame) onFrame;
  final Duration retry, heartbeat;
  NetPhase _phase = NetPhase.offline;
  NetPhase get phase => _phase;
  bool get connected => phase == NetPhase.online;
  RawDatagramSocket? _socket;
  InternetAddress? _peer;
  StreamSubscription<RawSocketEvent>? _sub;
  Timer? _timer;
  Uint8List? _pending;
  final _out = <Uint8List>[];
  Uint8List? _secret;
  int _tries = 0, _unanswered = 0, _epoch = 0;
  void _transition(NetPhase next, [String? reason]) {
    _phase = next;
    onState(next, reason);
  }

  void _clearSecret() {
    _secret?.fillRange(0, _secret!.length, 0);
    _secret = null;
  }

  Future<void> connect(String password) async {
    account.validate();
    if (password.isEmpty ||
        password.length > 256 ||
        password.codeUnits.any((x) => x < 32 || x > 126)) {
      throw const FormatException('Revisa la clave de hotspot de esta red');
    }
    if (_phase != NetPhase.failed && _phase != NetPhase.offline) {
      throw StateError('Ya hay una sesión activa');
    }
    final number = ++_epoch;
    _transition(NetPhase.resolving);
    try {
      final list = await InternetAddress.lookup(
        account.server,
      ).timeout(const Duration(seconds: 7));
      if (number != _epoch) return;
      _peer = list.firstWhere(
        (addr) => addr.type == InternetAddressType.IPv4,
        orElse: () => list.first,
      );
      final sock = await RawDatagramSocket.bind(
        _peer!.type == InternetAddressType.IPv4
            ? InternetAddress.anyIPv4
            : InternetAddress.anyIPv6,
        0,
      );
      if (number != _epoch) {
        sock.close();
        return;
      }
      _socket = sock;
      _secret = Uint8List.fromList(ascii.encode(password));
      sock.writeEventsEnabled = false;
      _sub = sock.listen(
        (event) {
          if (number != _epoch) return;
          if (event == RawSocketEvent.write && !_flush()) {
            _fail('Se interrumpió la salida de datos');
            return;
          }
          if (event != RawSocketEvent.read) return;
          Datagram? packet;
          while (number == _epoch && (packet = sock.receive()) != null) {
            if (packet!.port == account.port && packet.address == _peer) {
              _receive(packet.data);
            }
          }
        },
        onError: (Object err) {
          if (number == _epoch) _fail('No se pudo recibir del servidor');
        },
        onDone: () {
          if (number == _epoch) _fail('Se cerró el enlace de datos');
        },
      );
      _command(NetPhase.login, account._head('RPTL'));
    } catch (_) {
      if (number == _epoch) {
        _fail('Comprueba el servidor y tu conexión a internet');
      }
    }
  }

  bool _send(Uint8List data) {
    if (_socket == null || _peer == null || _out.length >= 3) return false;
    _out.add(data);
    return _flush();
  }

  bool _flush() {
    try {
      while (_out.isNotEmpty) {
        final n = _socket!.send(_out.first, _peer!, account.port);
        if (n == 0) {
          _socket!.writeEventsEnabled = true;
          break;
        }
        if (n != _out.first.length) return false;
        _out.removeAt(0);
      }
      return true;
    } on SocketException {
      return false;
    }
  }

  void _command(NetPhase next, Uint8List data) {
    _timer?.cancel();
    _pending = data;
    _tries = 1;
    _transition(next);
    if (!_send(data)) {
      _fail('No se pudo enviar el saludo');
      return;
    }
    _timer = Timer.periodic(retry, (_) {
      if (_tries++ >= 3 || _pending == null || !_send(_pending!)) {
        _fail('El servidor no respondió. Revisa el puerto UDP y el ID.');
      }
    });
  }

  void _receive(Uint8List raw) {
    final closed = _has(raw, 'MSTCL');
    if (_has(raw, 'MSTNAK') || closed) {
      final answer = closed ? 'MSTCL' : 'MSTNAK';
      final network = account.provider.title;
      final hint =
          'Comprueba que el sufijo no esté en uso y que el servidor admita terminales DMO.';
      _fail(switch (_phase) {
        NetPhase.configuring =>
          closed
              ? '$network cerró la conexión durante el registro ($answer tras RPTC). $hint'
              : '$network rechazó el registro del terminal ($answer tras RPTC). $hint',
        NetPhase.authenticating when !closed =>
          'La red rechazó la clave de hotspot ($answer tras RPTK).',
        NetPhase.login when !closed =>
          'La red rechazó el ID o el acceso ($answer tras RPTL).',
        _ => 'El servidor cerró la sesión ($answer).',
      });
      return;
    }
    if (connected) {
      if (_has(raw, 'MSTPONG') &&
          raw.length == 11 &&
          ByteData.sublistView(raw).getUint32(7) == account.terminal) {
        _unanswered = 0;
        return;
      }
      final f = DmrFrame.parse(raw);
      if (f != null && account.accepts(f)) onFrame(f);
      return;
    }
    if (!_has(raw, 'RPTACK') || raw.length != 10) return;
    if (_phase == NetPhase.login) {
      final input = Uint8List.fromList([...raw.sublist(6), ..._secret!]);
      final hash = sha256.convert(input).bytes;
      input.fillRange(0, input.length, 0);
      _clearSecret();
      _command(
        NetPhase.authenticating,
        Uint8List.fromList([...account._head('RPTK'), ...hash]),
      );
    } else if (ByteData.sublistView(raw).getUint32(6) == account.terminal) {
      if (_phase == NetPhase.authenticating) {
        _command(NetPhase.configuring, account.config());
      } else if (_phase == NetPhase.configuring) {
        _pending = null;
        _timer?.cancel();
        _unanswered = 0;
        _timer = Timer.periodic(heartbeat, (_) {
          if (++_unanswered > 3 || !_send(account._head('RPTPING'))) {
            _fail('Se perdió la conexión con el servidor');
          }
        });
        _transition(NetPhase.online);
      }
    }
  }

  bool send(int seq, int stream, int flags, Uint8List burst) {
    if (!connected) return false;
    final ok = _send(account.frame(seq, stream, flags, burst));
    if (!ok) _fail('Se interrumpió la salida de voz');
    return ok;
  }

  void _fail(String message) => close(reason: message);
  void close({String? reason}) {
    ++_epoch;
    if (connected) _send(account._head('RPTCL'));
    _timer?.cancel();
    _timer = null;
    _sub?.cancel();
    _sub = null;
    _socket?.close();
    _socket = null;
    _out.clear();
    _pending = null;
    _peer = null;
    _clearSecret();
    _transition(reason == null ? NetPhase.offline : NetPhase.failed, reason);
  }
}
