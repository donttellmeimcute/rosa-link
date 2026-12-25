// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:typed_data';

abstract final class Op {
  static const hello = 0x01,
      status = 0x02,
      memory = 0x03,
      vfo = 0x04,
      channel = 0x05;
  static const internet = 0x06, goodbye = 0x07;
  static const readRecord = 8, propose = 9, result = 10, discard = 11;
  static const waterfall = 0x24;
  static const incoming = 0x12, play = 0x13, finish = 0x14;
  static const image = 0x20, pixels = 0x21, prepare = 0x22, cancel = 0x23;
  static const pressed = 0x92, mic = 0x93, released = 0x94, ended = 0x97;
}

int crc16(Iterable<int> bytes, [int seed = 0]) {
  int crc = seed;
  for (final b in bytes) {
    crc ^= b << 8;
    for (int k = 0; k < 8; k++) {
      crc = ((crc << 1) ^ ((crc & 0x8000) != 0 ? 0x1021 : 0)) & 0xffff;
    }
  }
  return crc;
}

Uint8List le32(int v) =>
    (ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List();
Uint8List le16(int v) =>
    (ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List();
int u16(Uint8List v, int n) =>
    ByteData.sublistView(v).getUint16(n, Endian.little);
int u32(Uint8List v, int n) =>
    ByteData.sublistView(v).getUint32(n, Endian.little);
String fixedText(Uint8List raw, int at, int n) => latin1
    .decode(
      raw
          .sublist(at, at + n)
          .takeWhile((v) => v != 0 && v != 255)
          .map((v) => v >= 32 && v <= 126 ? v : 32)
          .toList(),
    )
    .trim();

class Packet {
  Packet(this.op, this.seq, this.nonce, [List<int> bytes = const []])
    : data = Uint8List.fromList(bytes) {
    if (data.length > maxData ||
        nonce <= 0 ||
        nonce > 0xffffffff ||
        seq < 0 ||
        seq > 255 ||
        op < 1 ||
        op > 255) {
      throw const FormatException('Paquete fuera de rango');
    }
  }
  static const maxData = 130;
  final int op, seq, nonce;
  final Uint8List data;
  Uint8List encode() {
    final raw = Uint8List.fromList([
      0x52,
      0x4c,
      op,
      seq,
      data.length + 4,
      ...le32(nonce),
      ...data,
      0,
      0,
    ]);
    raw.setAll(raw.length - 2, le16(crc16(raw.take(raw.length - 2))));
    return raw;
  }
}

class Framer {
  final _buffer = <int>[];
  int damaged = 0;
  void reset() {
    _buffer.clear();
    damaged = 0;
  }

  Iterable<Packet> feed(List<int> bytes) sync* {
    for (final b in bytes) {
      _buffer.add(b);
      while (_buffer.isNotEmpty) {
        if (_buffer.first != 0x52 ||
            (_buffer.length > 1 && _buffer[1] != 0x4c)) {
          _buffer.removeAt(0);
          continue;
        }
        if (_buffer.length < 5) break;
        final n = _buffer[4];
        if (n < 4 || n > Packet.maxData + 4 || _buffer[2] == 0) {
          damaged++;
          _buffer.removeAt(0);
          continue;
        }
        if (_buffer.length < n + 7) break;
        final frame = Uint8List.fromList(_buffer.sublist(0, n + 7));
        if (crc16(frame.take(n + 5)) != u16(frame, n + 5) ||
            u32(frame, 5) == 0) {
          damaged++;
          _buffer.removeAt(0);
          continue;
        }
        _buffer.removeRange(0, n + 7);
        yield Packet(
          frame[2],
          frame[3],
          u32(frame, 5),
          frame.sublist(9, n + 5),
        );
      }
    }
  }
}

class Channel {
  Channel({
    required this.index,
    required this.rx,
    required this.tx,
    required this.mode,
    required this.power,
    required this.name,
  });
  final int index, rx, tx, mode, power;
  final String name;
  factory Channel.parse(Uint8List a) {
    if (a.length != 28) {
      throw const FormatException('Longitud de canal incorrecta');
    }
    return Channel(
      index: u16(a, 0),
      rx: u32(a, 2),
      tx: u32(a, 6),
      mode: a[10],
      power: a[11],
      name: fixedText(a, 12, 16),
    );
  }
}

class Sweep {
  const Sweep(this.sequence, this.dbm);
  final int sequence;
  final List<int> dbm;
  static const count = 35;
  static const spacing = [0, 12500, 25000];
  static Sweep? decode(Uint8List data, int step) {
    if (data.isEmpty) return null; // First row is still being collected.
    if (data.length != count + 3 || data[0] != step) {
      throw const FormatException('Barrido incompleto o paso incorrecto');
    }
    return Sweep(
      u16(data, 1),
      List.unmodifiable(data.skip(3).map((v) => v - 160)),
    );
  }

  int get peak {
    var best = 0;
    for (int i = 1; i < dbm.length; i++) {
      if (dbm[i] > dbm[best]) best = i;
    }
    return best;
  }
}

class Snapshot {
  Snapshot({
    required this.mode,
    required this.vfo,
    required this.memory,
    required this.rx,
    required this.tx,
    required this.id,
    required this.callsign,
    required this.battery,
    required this.power,
    required this.flags,
    required this.maxChannel,
    required this.imageProgress,
    required this.version,
  });
  final int mode,
      vfo,
      memory,
      rx,
      tx,
      id,
      battery,
      power,
      flags,
      maxChannel,
      imageProgress;
  final String callsign, version;
  bool get linked => flags & 1 != 0;
  bool get speaking => flags & 2 != 0;
  bool get listening => flags & 4 != 0;
  bool get loading => flags & 8 != 0;
  bool get staged => flags & 16 != 0;
  bool get sending => flags & 32 != 0;
  bool get vfoC => flags & 64 != 0;
  bool get aborted => flags & 128 != 0;
  bool get isVfo => memory == 0;
  factory Snapshot.parse(Uint8List a) {
    if (a.length != 38 ||
        a[0] != 1 ||
        a[1] > 2 ||
        (a[17] > 100 && a[17] != 255) ||
        u16(a, 2) > u16(a, 19)) {
      throw const FormatException('Estado o versión de Rosa incompatible');
    }
    return Snapshot(
      vfo: a[1],
      memory: u16(a, 2),
      rx: u32(a, 4),
      tx: u32(a, 8),
      id: u32(a, 12),
      mode: a[16],
      battery: a[17],
      power: a[18],
      maxChannel: u16(a, 19),
      flags: a[21],
      imageProgress: a[22],
      callsign: fixedText(a, 23, 8),
      version: fixedText(a, 31, 7),
    );
  }
}

String formatMHz(int hz) {
  final raw = (hz % 1000000).toString().padLeft(6, '0');
  final length = (hz % 1000 == 0)
      ? 3
      : (hz % 100 == 0 ? 4 : (hz % 10 == 0 ? 5 : 6));
  return '${hz ~/ 1000000}.${raw.substring(0, length)}';
}

int parseMHz(String value) {
  final parts = value.trim().replaceAll(',', '.').split('.');
  if (parts.length > 2 ||
      !RegExp(r'^[0-9]{1,4}$').hasMatch(parts[0]) ||
      (parts.length == 2 && !RegExp(r'^[0-9]{1,6}$').hasMatch(parts[1]))) {
    throw const FormatException('Escribe la frecuencia en MHz');
  }
  final hz =
      int.parse(parts[0]) * 1000000 +
      (parts.length == 2 ? int.parse(parts[1].padRight(6, '0')) : 0);
  if (hz < 100000 || hz > 1300000000) {
    throw const FormatException('Frecuencia fuera de rango');
  }
  return hz;
}
