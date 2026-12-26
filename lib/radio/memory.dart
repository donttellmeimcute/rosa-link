// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:typed_data';
import 'protocol.dart';

const modeNames = [
  'FM',
  'AM',
  'USB',
  'LSB',
  'M17',
  'DMR',
  'DMR inv.',
  'P25',
  'YSF DN',
  'D-STAR',
  'YSF VW',
  'NXDN48',
  'NXDN96',
  'P25 troncal',
  'DMR Tier III',
];
const powerNames = ['Baja', 'Media', 'Alta'];
// TETRA is a VFO receiver, not a writable voice channel type.
const vfoModes = [...modeNames, 'TETRA TMO', 'TETRA DMO'];
bool isTetra(int mode) => mode == 15 || mode == 16;
String modeName(int n) =>
    n >= 0 && n < vfoModes.length ? vfoModes[n] : 'Modo $n';
String memoryNo(int n) => n.toString().padLeft(2, '0');
const ctcss = [
  670,
  693,
  719,
  744,
  770,
  797,
  825,
  854,
  885,
  915,
  948,
  974,
  1000,
  1035,
  1072,
  1109,
  1148,
  1188,
  1230,
  1273,
  1318,
  1365,
  1413,
  1462,
  1514,
  1567,
  1598,
  1622,
  1655,
  1679,
  1713,
  1738,
  1773,
  1799,
  1835,
  1862,
  1899,
  1928,
  1966,
  1995,
  2035,
  2065,
  2107,
  2181,
  2257,
  2291,
  2336,
  2418,
  2503,
  2541,
];
const dcs = [
  '023',
  '025',
  '026',
  '031',
  '032',
  '036',
  '043',
  '047',
  '051',
  '053',
  '054',
  '065',
  '071',
  '072',
  '073',
  '074',
  '114',
  '115',
  '116',
  '122',
  '125',
  '131',
  '132',
  '134',
  '143',
  '145',
  '152',
  '155',
  '156',
  '162',
  '165',
  '172',
  '174',
  '205',
  '212',
  '223',
  '225',
  '226',
  '243',
  '244',
  '245',
  '246',
  '251',
  '252',
  '255',
  '261',
  '263',
  '265',
  '266',
  '271',
  '274',
  '306',
  '311',
  '315',
  '325',
  '331',
  '332',
  '343',
  '346',
  '351',
  '356',
  '364',
  '365',
  '371',
  '411',
  '412',
  '413',
  '423',
  '431',
  '432',
  '445',
  '446',
  '452',
  '454',
  '455',
  '462',
  '464',
  '465',
  '466',
  '503',
  '506',
  '516',
  '523',
  '526',
  '532',
  '546',
  '565',
  '606',
  '612',
  '624',
  '627',
  '631',
  '632',
  '654',
  '662',
  '664',
  '703',
  '712',
  '723',
  '731',
  '732',
  '734',
  '743',
  '754',
];
bool portableBand(int hz) =>
    (hz >= 136000000 && hz <= 174000000) ||
    (hz >= 400000000 && hz <= 480000000);

// The firmware version comes from the confirmed BLE session, never from
// the app version. An unrecognised build keeps the original channel rules.
bool hasExtendedSplits(String? firmware) => _atLeast(firmware, 47, 't');
bool hasSpectrum(String? firmware) => _atLeast(firmware, 50, 'd');
bool hasDmrRecovery(String? firmware) => _atLeast(firmware, 50, 'e');
bool _atLeast(String? firmware, int revision, String suffix) {
  final match = RegExp(
    r'^(\d+)\.(\d+)(?:([a-z])\d*)?$',
  ).firstMatch(firmware?.trim().toLowerCase() ?? '');
  if (match == null) return false;
  final major = int.tryParse(match[1]!), minor = int.tryParse(match[2]!);
  if (major == null || minor == null) return false;
  if (major != 1) return major > 1;
  if (minor != revision) return minor > revision;
  return (match[3] ?? '').compareTo(suffix) >= 0;
}

bool supportsSplit(int mode, String? firmware) => switch (mode) {
  0 || 5 || 6 || 11 || 12 || 13 || 14 => true,
  4 || 7 || 8 || 9 || 10 => hasExtendedSplits(firmware),
  _ => false,
};

bool memoryBand(int hz) =>
    portableBand(hz) ||
    (hz >= 220000000 && hz <= 260000000) ||
    (hz >= 300000000 && hz <= 390000000) ||
    (hz >= 480000000 && hz <= 520000000);
int decimal(String s, int lo, int hi, String field, {int radix = 10}) {
  final n = int.tryParse(s.trim(), radix: radix);
  if (n == null || n < lo || n > hi) {
    throw FormatException(
      '$field admite de ${lo.toRadixString(radix).toUpperCase()} a ${hi.toRadixString(radix).toUpperCase()}',
    );
  }
  return n;
}

String repeater(String value) {
  final s = value.trim().toUpperCase();
  if (s == 'DIRECT' || s.isEmpty) return 'DIRECT  ';
  final m = RegExp(r'^([A-Z0-9]{1,7})\s*([A-Z])$').firstMatch(s);
  if (m == null) {
    throw const FormatException(
      'RPT requiere indicativo y módulo, por ejemplo N0CALL B',
    );
  }
  return m[1]!.padRight(7) + m[2]!;
}

String yourCall(String value) {
  final s = value.toUpperCase().replaceAll('_', ' ');
  if (s.trim().isEmpty) return 'CQCQCQ  ';
  if (s.length > 8 || !RegExp(r'^[A-Z0-9/ ]+$').hasMatch(s)) {
    throw const FormatException(
      'YOURCALL admite ocho posiciones, letras, números, espacio y /',
    );
  }
  if (['E', 'I', 'U'].contains(s.trim())) return s.trim().padLeft(8);
  return s.padRight(8);
}

/// Byte-preserving editor for the native 128-byte RT-950 channel ABI. An
/// unmodified record stays identical, including contacts and reserved bytes.
class Memory {
  Memory(this.index, this.generation, List<int> source)
    : bytes = Uint8List.fromList(source) {
    if (index < 1 || index > 990 || bytes.length != 128) {
      throw const FormatException('Registro inválido');
    }
  }
  final int index, generation;
  final Uint8List bytes;
  Memory copy() => Memory(index, generation, bytes);
  bool same(Memory b) {
    if (index != b.index) return false;
    for (int i = 0; i < 128; i++) {
      if (bytes[i] != b.bytes[i]) return false;
    }
    return true;
  }

  Memory initialize(int hz) {
    if (valid) return copy();
    final b = Memory(index, generation, Uint8List(128));
    // Contacts share the record even when the channel slot is unused.
    b.bytes.setRange(96, 120, bytes, 96);
    b.bytes[0] = 3;
    b.set32(4, memoryBand(hz) ? hz : 146520000);
    b.set32(8, b.rx);
    b.set16(20, 0x293);
    b.set16(22, 0xffff);
    b.bytes[24] = 1;
    b.bytes[25] = 1;
    b.bytes[28] = 3;
    b.bytes.fillRange(29, 33, 255);
    return b;
  }

  bool get valid => bytes[0] & 1 != 0;
  bool get rxOnly => bytes[0] & 2 != 0;
  bool get private => bytes[0] & 4 != 0;
  bool get scan => bytes[0] & 8 != 0;
  bool get lockout => bytes[0] & 16 != 0;
  int get mode => bytes[1];
  int get power => bytes[2];
  int get rx => u32(bytes, 4);
  int get tx => u32(bytes, 8);
  int get source => u32(bytes, 12);
  int get dest => u32(bytes, 16);
  int get txNac => u16(bytes, 20);
  int get rxNac => u16(bytes, 22);
  int get gain => ByteData.sublistView(bytes).getInt16(34, Endian.little);
  String get name => fixedText(bytes, 56, 16);
  String get call => fixedText(bytes, 36, 10);
  String get target => fixedText(bytes, 46, 10);
  String get ur => yourCall(
    String.fromCharCodes(bytes.sublist(46, 54).takeWhile((x) => x != 0)),
  );
  bool get routed => mode == 9 && bytes[126] == 68 && bytes[127] == 83;
  String get rpt1 => routed ? fixedText(bytes, 72, 8) : 'DIRECT';
  String get rpt2 => routed ? fixedText(bytes, 80, 8) : 'DIRECT';
  String get suffix => routed ? fixedText(bytes, 92, 4) : '';
  void flag(int bit, bool on) {
    bytes[0] = on ? (bytes[0] | bit) : (bytes[0] & ~bit);
  }

  void set16(int offset, int value) => bytes.setAll(offset, le16(value));
  void set32(int offset, int value) => bytes.setAll(offset, le32(value));
  void text(int offset, int size, String value, {bool pad = false}) {
    if (value.length > size || value.codeUnits.any((c) => c < 32 || c > 126)) {
      throw FormatException(
        'La radio admite hasta $size caracteres sin acentos',
      );
    }
    if (!pad &&
        fixedText(bytes, offset, size) == value &&
        value == value.trim()) {
      return;
    }
    bytes.fillRange(offset, offset + size, pad ? 32 : 0);
    bytes.setAll(offset, value.codeUnits);
  }

  void route(String destination, String first, String second, String tag) {
    final a = repeater(first),
        b = repeater(second),
        post = tag.trim().toUpperCase();
    if ((a == 'DIRECT  ') != (b == 'DIRECT  ')) {
      throw const FormatException(
        'Completa RPT1 y RPT2, o deja ambos en DIRECT',
      );
    }
    if (!RegExp(r'^[A-Z0-9/ ]{0,4}$').hasMatch(post)) {
      throw const FormatException('El sufijo admite hasta cuatro caracteres');
    }
    final d = yourCall(destination);
    if (d != ur) text(46, 10, d);
    // Keep compatible legacy spelling and padding on unrelated edits.
    if (first == rpt1 && second == rpt2 && tag == suffix) return;
    if (a.trim() == rpt1 && b.trim() == rpt2 && post == suffix) return;
    text(72, 16, a + b, pad: true);
    text(92, 4, post, pad: true);
    bytes[126] = 68;
    bytes[127] = 83;
  }

  bool sharesSettingsWith(int next) =>
      (mode == 5 || mode == 6) && (next == 5 || next == 6) ||
      (mode == 8 || mode == 10) && (next == 8 || next == 10) ||
      (mode == 11 || mode == 12) && (next == 11 || next == 12);

  void setMode(int next) {
    if (next == mode) return;
    if (next < 0 || next >= modeNames.length) {
      throw const FormatException('Modo no disponible');
    }
    final related = sharesSettingsWith(next);
    bytes[1] = next;
    if (related) return;
    flag(2, true);
    flag(4, false);
    bytes.fillRange(12, 28, 0);
    set16(20, 0x293);
    set16(22, 0xffff);
    bytes[24] = 1;
    bytes[25] = 1;
    bytes.fillRange(29, 33, 255);
    bytes.fillRange(33, 56, 0);
    bytes.fillRange(72, 96, 0);
    bytes.fillRange(120, 128, 0);
    set32(8, rx);
    if (next == 9) text(46, 10, 'CQCQCQ');
    if (next == 4) text(46, 10, '@ALL');
  }

  void validate({String? firmware}) {
    if (!valid ||
        mode >= modeNames.length ||
        power > 2 ||
        bytes[3] > 1 ||
        bytes[28] > 9 ||
        bytes[24] > 15 ||
        bytes[25] < 1 ||
        bytes[25] > 2 ||
        bytes[26] > 99 ||
        bytes[90] > 99 ||
        bytes[27] > 15 ||
        gain < -128 ||
        gain > 128 ||
        source > 0xffffff ||
        dest > 0xffffff ||
        txNac > 4095 ||
        (rxNac != 65535 && rxNac > 4095)) {
      throw const FormatException('Revisa los parámetros del canal');
    }
    if (!memoryBand(rx) || mode >= 4 && !portableBand(rx)) {
      throw FormatException(
        mode >= 4
            ? 'La memoria digital admite 136–174 o 400–480 MHz'
            : 'RX fuera de las bandas de memoria',
      );
    }
    if (!rxOnly) {
      if (mode >= 1 && mode <= 3 || !portableBand(tx)) {
        throw const FormatException(
          'Selecciona Solo RX o una frecuencia TX admitida',
        );
      }
      if (tx != rx) {
        if (!supportsSplit(mode, firmware)) {
          throw FormatException(
            'Para separar RX y TX en ${modeName(mode)} necesitas Rosa 1.47t o posterior',
          );
        }
        if (!portableBand(rx) || (tx < 400000000) != (rx < 400000000)) {
          throw const FormatException(
            'Usa RX y TX en la misma banda, 136–174 o 400–480 MHz',
          );
        }
        if (rx % 10 != 0 || tx % 10 != 0) {
          throw const FormatException(
            'RX y TX deben ser múltiplos de 10 Hz. Usa hasta cinco decimales en MHz',
          );
        }
      }
      if (mode >= 11 &&
          (source == 0 || source == 0xffffff || dest == 0 || tx % 10 != 0)) {
        throw const FormatException(
          'Completa los ID y revisa la frecuencia TX',
        );
      }
      if (mode == 7 &&
          (txNac == 0xf7e ||
              txNac == 0xf7f ||
              source == 0xffffff ||
              private && dest == 0xffffff)) {
        throw const FormatException('ID o NAC reservado para P25');
      }
      if (mode >= 13 && (tx == rx || u32(bytes, 92) == 0)) {
        throw const FormatException(
          'La red troncal requiere sistema y frecuencias distintas',
        );
      }
    }
    if (mode >= 11 && (private || rx % 10 != 0 || u16(bytes, 88) != 0)) {
      throw const FormatException('Revisa tipo de llamada y pasos de 10 Hz');
    }
    if (mode >= 11 &&
        mode <= 12 &&
        (bytes[91] > 63 || (!rxOnly && source > 0xffef))) {
      throw const FormatException(
        'El RAN admite 0–63 y el ID NXDN hasta 65519',
      );
    }
    if ((mode == 7 && !private || mode >= 11 && mode <= 13) && dest > 65535) {
      throw const FormatException('Grupo máximo 65535');
    }
    if (mode == 9) {
      yourCall(ur);
      repeater(rpt1);
      repeater(rpt2);
    }
    if (mode == 0 &&
        (bytes[31] != bytes[32] ||
            bytes[31] != 255 && ![0, 3].contains(bytes[33]))) {
      throw const FormatException('Usa el mismo DCS en RX y TX');
    }
  }
}
