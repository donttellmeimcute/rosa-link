// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'design.dart';

class RoseMark extends StatelessWidget {
  const RoseMark({super.key, this.size = 34});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: SignalMark(context.colors.brand, context.colors.paper),
    ),
  );
}

class SignalMark extends CustomPainter {
  const SignalMark(this.fill, this.detail, {this.icon = false});
  final Color fill, detail;
  final bool icon;
  @override
  void paint(Canvas canvas, Size size) {
    final w = math.min(size.width, size.height);
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(w / 100);
    if (icon) {
      canvas.drawPaint(
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(-30, -50),
            const Offset(30, 50),
            [const Color(0xffffcfe0), const Color(0xffffa8ca)],
          ),
      );
      canvas.scale(.79);
    }
    final petal = Path()
      ..moveTo(-16, -19)
      ..cubicTo(-25, -36, -13, -49, 0, -49)
      ..cubicTo(13, -49, 25, -36, 16, -19)
      ..lineTo(0, 0)
      ..close();
    final ink = Paint()..color = fill;
    for (int i = 0; i < 6; i++) {
      canvas.drawPath(petal, ink);
      canvas.rotate(math.pi / 3);
    }
    canvas.drawCircle(Offset.zero, 32, ink);
    final pen = Paint()
      ..color = detail
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    const heights = [3.0, 10.0, 19.0, 10.0, 3.0];
    for (int i = 0; i < 5; i++) {
      final x = (i - 2) * 11.0;
      canvas.drawLine(Offset(x, -heights[i]), Offset(x, heights[i]), pen);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SignalMark old) =>
      old.fill != fill || old.detail != detail || old.icon != icon;
}

class Handheld extends CustomPainter {
  const Handheld(this.dark, {this.pulse = 1});
  final bool dark;
  final double pulse;
  @override
  void paint(Canvas c, Size size) {
    c.save();
    final s = math.min(size.width / 340, size.height / 245);
    c.translate(size.width / 2, size.height / 2);
    c.scale(s);
    c.translate(-170, -122);
    final plum = dark ? const Color(0xffffacc8) : const Color(0xff9a2454);
    const edge = Color(0xff422336),
        rose = Color(0xffffa4c4),
        shell = Color(0xfff670a0);
    final blush = dark ? const Color(0xff452836) : const Color(0xffffe7f0);
    Paint ink(Color color) => Paint()..color = color;
    Paint pen(Color color, double w) => Paint()
      ..color = color
      ..strokeWidth = w
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void line(
      double x,
      double y,
      double x2,
      double y2,
      Color color,
      double w,
    ) => c.drawLine(Offset(x, y), Offset(x2, y2), pen(color, w));
    void box(
      double x,
      double y,
      double w,
      double h,
      double r,
      Color color, [
      double outline = 0,
    ]) {
      final b = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        Radius.circular(r),
      );
      c.drawRRect(b, ink(color));
      if (outline > 0) c.drawRRect(b, pen(edge, outline));
    }

    void plus(double x, double y, double r) {
      final p = Path()
        ..moveTo(x, y - r)
        ..quadraticBezierTo(x + 1, y - 1, x + r, y)
        ..quadraticBezierTo(x + 1, y + 1, x, y + r)
        ..quadraticBezierTo(x - 1, y + 1, x - r, y)
        ..quadraticBezierTo(x - 1, y - 1, x, y - r);
      c.drawPath(p, ink(plum));
    }

    c.drawCircle(const Offset(171, 129), 103, ink(blush));
    c.drawCircle(
      const Offset(171, 129),
      84,
      pen(plum.withValues(alpha: .15), 1),
    );
    c.drawOval(
      const Rect.fromLTWH(87, 220, 168, 11),
      ink(plum.withValues(alpha: .12)),
    );
    for (int j = 0; j < 3; j++) {
      final r = 26 + j * 13.0;
      final a = .3 + .7 * ((math.cos(6.283 * (pulse - j * .20)) + 1) / 2);
      c.drawArc(
        Rect.fromCircle(center: const Offset(107, 36), radius: r),
        -.6,
        1.12,
        false,
        pen(plum.withValues(alpha: pulse == 1 ? 1 : a), 4.4),
      );
    }
    plus(256, 60, 9);
    plus(268, 83, 3.5);
    plus(70, 150, 6);
    plus(87, 168, 3);
    c.drawCircle(const Offset(65, 99), 3.1, ink(plum.withValues(alpha: .48)));
    c.drawCircle(const Offset(271, 184), 3, ink(plum.withValues(alpha: .6)));
    c.translate(168, 151);
    c.rotate(-.19);
    box(-43, -126, 11, 68, 5, edge);
    line(-40, -121, -40, -77, const Color(0xff9b677c), 1.6);
    box(-47, -79, 19, 20, 4, const Color(0xff634457), 3);
    for (int i = 0; i < 4; i++) {
      line(-44, -75 + i * 3, -31, -75 + i * 3, edge, 1);
    }
    box(13, -79, 25, 21, 5, edge);
    for (int i = 0; i < 5; i++) {
      line(17 + 4.0 * i, -76, 17 + 4.0 * i, -69, const Color(0xff99627f), 1.4);
    }
    box(-55, -50, 13, 38, 5, shell, 3);
    box(-54, -7, 12, 12, 4, edge);
    box(-43, -63, 99, 140, 15, edge, 2);
    box(-49, -64, 98, 138, 14, shell, 3.5);
    box(-46, -62, 91, 131, 12, rose);
    line(-32, -60, 31, -60, const Color(0xffffe3ee), 2.1);
    box(-38, -51, 76, 49, 7, edge);
    box(-33, -46, 66, 38, 4, const Color(0xfffff1f6));
    for (int i = 0; i < 13; i++) {
      final x = i * 4.5 - 27;
      final h = [
        2.0,
        3.0,
        5.0,
        2.0,
        9.0,
        5.0,
        13.0,
        8.0,
        3.0,
        6.0,
        4.0,
        2.0,
        1.0,
      ][i];
      line(x, -27 - h, x, -27 + h, const Color(0xffae2259), 2.4);
    }
    box(-38, 6, 76, 12, 4, edge);
    line(-30, 12, -15, 12, const Color(0xffb1e8cf), 3);
    line(15, 12, 30, 12, rose, 3);
    for (int j = 0; j < 3; j++) {
      for (int i = 0; i < 4; i++) {
        box(-37 + 19.5 * i, 24 + 13.0 * j, 15.5, 9.7, 3.3, edge);
        line(
          -31 + 19.5 * i,
          28.4 + 13 * j,
          -28 + 19.5 * i,
          28.4 + 13 * j,
          const Color(0xffffcddd),
          1.5,
        );
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(Handheld old) => old.dark != dark || old.pulse != pulse;
}

class RadioArt extends StatefulWidget {
  const RadioArt({super.key, this.searching = false});
  final bool searching;
  @override
  State<RadioArt> createState() => _RadioArtState();
}

class _RadioArtState extends State<RadioArt>
    with SingleTickerProviderStateMixin {
  late final anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  void sync() {
    if (widget.searching && !MediaQuery.disableAnimationsOf(context)) {
      if (!anim.isAnimating) anim.repeat();
    } else {
      anim.stop();
      anim.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(RadioArt old) {
    super.didUpdateWidget(old);
    if (old.searching != widget.searching) sync();
  }

  @override
  void dispose() {
    anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: anim,
      builder: (context, _) => CustomPaint(
        painter: Handheld(context.colors.dark, pulse: anim.value),
        size: Size(
          double.infinity,
          widget.searching
              ? 146
              : MediaQuery.sizeOf(context).height < 700
              ? 167
              : 213,
        ),
      ),
    ),
  );
}
