// SPDX-License-Identifier: GPL-3.0-or-later
// Port of Rosa RT-950 Pro src/app/dmr_tx.c. ETSI TS 102 361-1 Annex B.
import 'dart:typed_data';

int read24(Uint8List data, int offset) =>
    (data[offset] << 16) | (data[offset + 1] << 8) | data[offset + 2];

void put24(Uint8List data, int offset, int value) {
  data[offset] = value >> 16;
  data[offset + 1] = value >> 8;
  data[offset + 2] = value;
}

int _bit(Uint8List bytes, int n) => (bytes[n ~/ 8] >> (7 - n % 8)) & 1;

void _put(Uint8List bytes, int at, int count, int value) {
  for (int i = 0; i < count; i++) {
    final pos = at + i;
    bytes[pos ~/ 8] |= ((value >> (count - i - 1)) & 1) << (7 - pos % 8);
  }
}

int _parity(int word) {
  var check = 0;
  while (word != 0) {
    check ^= word & 1;
    word >>= 1;
  }
  return check;
}

int _cyclic(int value, int degree, int poly, int high) {
  int rem = value << degree;
  for (int i = high; i >= degree; i--) {
    if (rem & (1 << i) != 0) rem ^= poly << (i - degree);
  }
  final word = (value << degree) | rem;
  return (word << 1) | _parity(word);
}

int _gfProduct(int a, int b) {
  var p = 0;
  for (; b > 0; b >>= 1) {
    if (b.isOdd) p ^= a;
    a = ((a << 1) ^ (a >= 128 ? 0x1d : 0)) & 0xff;
  }
  return p;
}

class DmrBursts {
  DmrBursts({
    required this.source,
    required this.target,
    required this.private,
    required this.color,
  }) {
    if (source <= 0 ||
        source >= 0xffffff ||
        target <= 0 ||
        target >= 0xffffff ||
        color < 0 ||
        color > 15) {
      throw ArgumentError('ID, destino o color fuera de rango');
    }
    _lc[0] = private ? 3 : 0;
    put24(_lc, 3, target);
    put24(_lc, 6, source);
    _encodeFragments();
  }

  final int source, target, color;
  final bool private;
  static const _ham = [9, 13, 15, 14, 7, 10, 5, 11, 12, 6, 3];
  final _lc = Uint8List(9);
  final _fragments = Uint8List(16);
  static const silence = [0xb9, 0xe8, 0x81, 0x52, 0x61, 0x73, 0, 0x2a, 0x6b];
  static Uint8List silentVoice() =>
      Uint8List.fromList([...silence, ...silence, ...silence]);

  /// Uncoded full LC plus masked Reed-Solomon parity, also used by ODTP.
  Uint8List linkControl({bool end = false}) {
    final data = Uint8List(12)..setAll(0, _lc);
    int r0 = 0, r1 = 0, r2 = 0;
    for (final value in _lc) {
      final feedback = value ^ r2;
      r2 = r1 ^ _gfProduct(feedback, 14);
      r1 = r0 ^ _gfProduct(feedback, 56);
      r0 = _gfProduct(feedback, 64);
    }
    final mask = end ? 0x99 : 0x96;
    data.setAll(9, [r2 ^ mask, r1 ^ mask, r0 ^ mask]);
    return data;
  }

  Uint8List control({bool end = false}) {
    final data = linkControl(end: end);
    final matrix = Uint8List(195);
    for (int r = 0; r < 9; r++) {
      int parity = 0;
      for (int c = 0; c < 11; c++) {
        final n = r * 11 + c;
        if (n >= 3 && _bit(data, n - 3) == 1) {
          matrix[15 * r + c] = 1;
          parity ^= _ham[c];
        }
      }
      for (int c = 0; c < 4; c++) {
        matrix[15 * r + 11 + c] = (parity >> (3 - c)) & 1;
      }
    }
    for (int c = 0; c < 15; c++) {
      int parity = 0;
      for (int r = 0; r < 9; r++) {
        if (matrix[15 * r + c] == 1) parity ^= _ham[r + 2];
      }
      for (int r = 0; r < 4; r++) {
        matrix[(9 + r) * 15 + c] = (parity >> (3 - r)) & 1;
      }
    }
    final out = Uint8List(33);
    for (int i = 0; i < 195; i++) {
      final air = (i + 1) * 181 % 196;
      _put(out, air < 98 ? air : air + 68, 1, matrix[i]);
    }
    final type = _cyclic((color << 4) | (end ? 2 : 1), 11, 0xc75, 18);
    _put(out, 98, 10, type >> 10);
    _put(out, 108, 48, 0xd5d7f77fd757);
    _put(out, 156, 10, type);
    return out;
  }

  void _encodeFragments() {
    final sum = _lc.reduce((a, b) => a + b) % 31;
    int n = 0;
    final rows = Uint16List(8);
    for (int r = 0; r < 7; r++) {
      int row = 0, parity = 0;
      for (int c = 0; c < 11; c++) {
        final bit = c == 10 && r >= 2 ? (sum >> (6 - r)) & 1 : _bit(_lc, n++);
        row = (row << 1) | bit;
        if (bit == 1) parity ^= _ham[c];
      }
      row = (row << 4) | parity;
      rows[r] = (row << 1) | _parity(row);
      rows[7] ^= rows[r];
    }
    for (int c = 0; c < 16; c++) {
      for (int r = 0; r < 8; r++) {
        _put(_fragments, 8 * c + r, 1, rows[r] >> (15 - c));
      }
    }
  }

  Uint8List voice(int index, Uint8List ambe) {
    if (index < 0 || index > 5 || ambe.length != 27) {
      throw ArgumentError('Trama de voz DMR no válida');
    }
    final out = Uint8List(33);
    for (int i = 0; i < 216; i++) {
      _put(out, i < 108 ? i : i + 48, 1, _bit(ambe, i));
    }
    if (index == 0) {
      _put(out, 108, 48, 0x7f7d5dd57dfd);
    } else {
      const lcss = [0, 1, 3, 3, 2, 0];
      final qr = _cyclic((color << 3) | lcss[index], 8, 0x139, 14);
      _put(out, 108, 8, qr >> 8);
      _put(out, 148, 8, qr);
      if (index < 5) {
        for (int i = 0; i < 32; i++) {
          _put(out, 116 + i, 1, _bit(_fragments, 32 * (index - 1) + i));
        }
      }
    }
    return out;
  }

  static Uint8List extractVoice(Uint8List out) {
    if (out.length != 33) throw const FormatException('Longitud DMR');
    final ambe = Uint8List(27);
    for (int i = 0; i < 216; i++) {
      _put(ambe, i, 1, _bit(out, i < 108 ? i : i + 48));
    }
    return ambe;
  }
}
