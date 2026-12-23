// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;

enum PictureMode {
  robot('Robot 36', 320, 240, 36),
  pd('PD120', 640, 496, 126);

  const PictureMode(this.title, this.width, this.height, this.seconds);
  final String title;
  final int width, height, seconds;
  int get minLength => width * height ~/ 32;
}

class PhotoInput {
  const PhotoInput(
    this.rgba,
    this.width,
    this.height,
    this.mode, {
    this.cover = false,
    this.label = '',
    this.x = .5,
    this.y = .5,
  });
  final Uint8List rgba;
  final int width, height;
  final PictureMode mode;
  final bool cover;
  final String label;
  final double x, y;
}

class AirPicture {
  const AirPicture(this.mode, this.payload, this.preview);
  final PictureMode mode;
  final Uint8List payload, preview;
}

const maxPictureBytes = 24000;
final _basis = Int32List.fromList(
  List.generate(64, (i) {
    final u = i ~/ 8, x = i % 8;
    return u == 0
        ? 64
        : (math.sqrt2 * 64 * math.cos(math.pi * u * (x + .5) / 8)).round();
  }),
);
const _common = [1, 8, 9, 2];

/// Resize only on the phone. The radio keeps a bounded stream of 8x8 tiles
/// instead of either a full framebuffer or a private photo in flash memory.
AirPicture preparePicture(PhotoInput input) {
  final w = input.mode.width, h = input.mode.height;
  if (input.width <= 0 ||
      input.height <= 0 ||
      input.rgba.length != input.width * input.height * 4) {
    throw const FormatException('No se pudo leer la foto');
  }
  final src = img.Image.fromBytes(
    width: input.width,
    height: input.height,
    bytes: input.rgba.buffer,
    bytesOffset: input.rgba.offsetInBytes,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  final canvas = img.Image(width: w, height: h);
  img.fill(canvas, color: img.ColorRgb8(35, 25, 39));
  final aspect = w / h;
  int l = 0, t = 0, cw = src.width, ch = src.height;
  if (input.cover) {
    if (cw / ch > aspect) {
      cw = math.max(1, (ch * aspect).round());
      l = ((src.width - cw) * input.x.clamp(0, 1)).round();
    } else {
      ch = math.max(1, (cw / aspect).round());
      t = ((src.height - ch) * input.y.clamp(0, 1)).round();
    }
  }
  final scale = math.min(w / cw, h / ch);
  final tw = math.max(1, (cw * scale).round()),
      th = math.max(1, (ch * scale).round());
  final crop = (cw != src.width || ch != src.height)
      ? img.copyCrop(src, x: l, y: t, width: cw, height: ch)
      : src;
  final scaled = img.copyResize(
    crop,
    width: tw,
    height: th,
    interpolation: scale < 1
        ? img.Interpolation.average
        : img.Interpolation.linear,
  );
  img.compositeImage(canvas, scaled, dstX: (w - tw) ~/ 2, dstY: (h - th) ~/ 2);
  if (input.label.isNotEmpty) {
    final label = input.label.toUpperCase().replaceAll(
      RegExp(r'[^0-9A-Z /-]'),
      '',
    );
    if (label.isEmpty || label.length > 10) {
      throw const FormatException('Usa hasta 10 caracteres para el indicativo');
    }
    final pd = input.mode == PictureMode.pd;
    final font = pd ? img.arial48 : img.arial24;
    final margin = pd ? 16 : 8, tall = pd ? 64 : 32;
    final size = label.codeUnits.fold<int>(
      0,
      (n, c) => n + (font.characters[c]?.xAdvance ?? 0),
    );
    img.fillRect(
      canvas,
      x1: margin,
      y1: h - margin - tall,
      x2: margin * 3 + size,
      y2: h - margin,
      color: img.ColorRgb8(19, 15, 23),
    );
    img.drawString(
      canvas,
      label,
      font: font,
      x: margin * 2,
      y: h - margin - tall + margin ~/ 3,
      color: img.ColorRgb8(255, 255, 255),
    );
  }
  final payload = encodeRaster(input.mode, canvas);
  final preview = img.encodePng(decodeRaster(input.mode, payload), level: 2);
  return AirPicture(input.mode, payload, preview);
}

class _Term {
  const _Term(this.block, this.position, this.value, this.weight, this.small);
  final int block, position, value, weight, small;
}

/// Four planes per 16 scan lines: Y0, Y1, Cr, Cb. Colour is vertically
/// averaged once to match the pair of lines shared by each SSTV scan.
Uint8List encodeRaster(PictureMode mode, img.Image canvas) {
  final w = mode.width, h = mode.height;
  if (canvas.width != w || canvas.height != h) {
    throw const FormatException('Resolución SSTV incorrecta');
  }
  final planes = Uint8List(2 * w * h);
  for (int y = 0; y < h; y += 2) {
    final base = (y ~/ 16) * w * 32;
    for (int x = 0; x < w; x++) {
      final a = canvas.getPixel(x, y), b = canvas.getPixel(x, y + 1);
      final r = a.r.toInt(), g = a.g.toInt(), bl = a.b.toInt();
      final r1 = b.r.toInt(), g1 = b.g.toInt(), b1 = b.b.toInt();
      planes[base + (y % 16) * w + x] = (77 * r + 150 * g + 29 * bl + 128) >> 8;
      planes[base + (y % 16 + 1) * w + x] =
          (77 * r1 + 150 * g1 + 29 * b1 + 128) >> 8;
      final chroma = base + (16 + (y % 16) ~/ 2) * w + x;
      planes[chroma] =
          (128 +
                  ((128 * (r + r1) - 107 * (g + g1) - 21 * (bl + b1) + 256) >>
                      9))
              .clamp(0, 255);
      planes[chroma + 8 * w] =
          (128 +
                  ((-43 * (r + r1) - 85 * (g + g1) + 128 * (bl + b1) + 256) >>
                      9))
              .clamp(0, 255);
    }
  }
  final count = planes.length ~/ 64, cols = w ~/ 8;
  final tiles = List.generate(count, (_) => <int>[]);
  final tmp = Int32List(64);
  final terms = <_Term>[];
  for (int block = 0; block < count; block++) {
    final offset = (block ~/ cols) * 8 * w + (block % cols) * 8;
    final luma = (block ~/ cols) % 4 < 2;
    for (int row = 0; row < 8; row++) {
      final at = offset + row * w;
      for (int u = 0; u < 8; u++) {
        int n = 0;
        for (int x = 0; x < 8; x++) {
          n += planes[at + x] * _basis[8 * u + x];
        }
        tmp[8 * row + u] = n;
      }
    }
    for (int i = 0; i < 64; i++) {
      int sum = 0;
      final u = i % 8, v = i ~/ 8;
      for (int y = 0; y < 8; y++) {
        sum += tmp[y * 8 + u] * _basis[v * 8 + y];
      }
      if (i == 0) {
        tiles[block].add((sum * 127 / (262144 * 255)).round());
        continue;
      }
      final k = (sum / 262144).round().clamp(-127, 127);
      if (k.abs() < 2) continue;
      final small = k.abs() <= 16 ? _common.indexOf(i) : -1;
      // Prioritise contrast, low frequencies and luminance per encoded byte.
      final weight =
          k *
          k *
          (luma ? 1800 : 950) *
          (small < 0 ? 1 : 2) ~/
          (12 + u * u + v * v);
      terms.add(_Term(block, i, k, weight, small));
    }
  }
  terms.sort((a, b) => b.weight.compareTo(a.weight));
  int remaining = maxPictureBytes - count;
  for (final term in terms) {
    final cost = term.small < 0 ? 2 : 1;
    if (remaining < cost) continue;
    final tile = tiles[term.block];
    if (tile.length + cost > 31) continue;
    if (term.small < 0) {
      tile.add(term.position);
      tile.add(term.value & 255);
    } else {
      tile.add(
        0x40 |
            (term.small << 4) |
            (term.value < 0 ? 8 : 0) |
            ((term.value.abs() - 1) ~/ 2),
      );
    }
    remaining -= cost;
    if (remaining == 0) break;
  }
  final raw = Uint8List(maxPictureBytes - remaining);
  int pos = 0;
  for (final tile in tiles) {
    for (int i = 0; i < tile.length;) {
      final n = tile[i++];
      final long = i != 1 && n & 64 == 0;
      raw[pos++] = n | ((i + (long ? 1 : 0) < tile.length) ? 128 : 0);
      if (long) raw[pos++] = tile[i++];
    }
  }
  return raw;
}

img.Image decodeRaster(PictureMode mode, Uint8List raw) {
  final w = mode.width, h = mode.height;
  if (raw.length < mode.minLength || raw.length > maxPictureBytes) {
    throw const FormatException('Tamaño de imagen no válido');
  }
  final planes = Uint8List(2 * w * h);
  int pos = 0;
  final tile = Int32List(64);
  int next() {
    if (pos >= raw.length) throw const FormatException('Bloque incompleto');
    return raw[pos++];
  }

  for (int row = 0; row < 4 * (h ~/ 16); row++) {
    for (int col = 0; col < w; col += 8) {
      final start = pos;
      int last = next();
      final avg = ((last & 127) * 255 + 63) ~/ 127;
      tile.fillRange(0, 64, (avg << 12) + 2048);
      while (last & 128 != 0) {
        last = next();
        final small = last & 64 != 0;
        final i = small ? _common[(last >> 4) & 3] : last & 63;
        final k = small
            ? ((last & 7) + 1) * (last & 8 == 0 ? 2 : -2)
            : next().toSigned(8);
        if (i == 0 || k == 0 || k == -128 || pos - start > 31) {
          throw const FormatException('Bloque no válido');
        }
        for (int y = 0; y < 8; y++) {
          final c = k * _basis[(i & 56) + y];
          for (int x = 0; x < 8; x++) {
            tile[y * 8 + x] += c * _basis[(i & 7) * 8 + x];
          }
        }
      }
      for (int y = 0; y < 8; y++) {
        for (int x = 0; x < 8; x++) {
          planes[(row * 8 + y) * w + col + x] = (tile[y * 8 + x] >> 12).clamp(
            0,
            255,
          );
        }
      }
    }
  }
  if (pos != raw.length) throw const FormatException('Sobran datos al final');
  final canvas = img.Image(width: w, height: h);
  for (int y = 0; y < h; y++) {
    final off = (y ~/ 16) * w * 32;
    for (int x = 0; x < w; x++) {
      final l = planes[off + (y % 16) * w + x];
      final j = off + (16 + (y % 16) ~/ 2) * w + x;
      final cr = planes[j] - 128, cb = planes[j + 8 * w] - 128;
      canvas.setPixelRgb(
        x,
        y,
        (l + ((359 * cr + 128) >> 8)).clamp(0, 255),
        (l - ((183 * cr + 88 * cb + 128) >> 8)).clamp(0, 255),
        (l + ((454 * cb + 128) >> 8)).clamp(0, 255),
      );
    }
  }
  return canvas;
}
