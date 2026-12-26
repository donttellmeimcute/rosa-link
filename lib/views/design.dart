// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../controller.dart';

const numbers = [FontFeature.tabularFigures()];
const radius = BorderRadius.all(Radius.circular(22));

class InkSet extends ThemeExtension<InkSet> {
  const InkSet(this.dark);
  bool get genderfluid => false;
  @override
  InkSet copyWith() => this;
  @override
  InkSet lerp(InkSet? other, double t) => t < .5 ? this : other ?? this;

  final bool dark;
  Color get paper => dark ? const Color(0xff251920) : const Color(0xfffff7fa);
  Color get surface => dark ? const Color(0xff32242f) : Colors.white;
  Color get ink => dark ? const Color(0xfffff4f8) : const Color(0xff2e1927);
  Color get soft => dark ? const Color(0xffdfc0cc) : const Color(0xff715568);
  Color get brand => dark ? const Color(0xffffaac9) : const Color(0xffa61952);
  Color get onBrand => dark ? const Color(0xff4c0b29) : Colors.white;
  Color get tint => dark ? const Color(0xff542839) : const Color(0xfffce3ec);
  Color get contour => dark ? const Color(0xff59404f) : const Color(0xffefdee6);
  Color get ok => dark ? const Color(0xff86e7c7) : const Color(0xff006752);
  Color get danger => dark ? const Color(0xffffbdaf) : const Color(0xffa12926);
}

class _GenderfluidInk extends InkSet {
  const _GenderfluidInk() : super(true);
  @override
  bool get genderfluid => true;
  @override
  Color get paper => Colors.black;
  @override
  Color get surface => const Color(0xff15152c);
  @override
  Color get ink => Colors.white;
  @override
  Color get soft => const Color(0xffcbc9ed);
  @override
  Color get brand => const Color(0xffff75a2);
  @override
  Color get onBrand => const Color(0xff210614);
  @override
  Color get tint => const Color(0xff301641);
  @override
  Color get contour => const Color(0xff665785);
  @override
  Color get ok => const Color(0xffa3b4ff);
}

extension Pigment on BuildContext {
  InkSet get colors {
    final theme = Theme.of(this);
    return theme.extension<InkSet>() ??
        InkSet(theme.brightness == Brightness.dark);
  }

  bool get big => MediaQuery.textScalerOf(this).scale(16) > 20;
  bool get narrow => MediaQuery.sizeOf(this).width < 360 || big;
}

ThemeData makeTheme(Brightness brightness, {bool genderfluid = false}) {
  final c = genderfluid && brightness == Brightness.dark
      ? const _GenderfluidInk()
      : InkSet(brightness == Brightness.dark);
  final scheme =
      ColorScheme.fromSeed(seedColor: c.brand, brightness: brightness).copyWith(
        primary: c.brand,
        onPrimary: c.onBrand,
        surface: c.surface,
        secondary: c.ok,
        onSurface: c.ink,
        onSurfaceVariant: c.soft,
        primaryContainer: c.tint,
        onPrimaryContainer: c.brand,
        error: c.danger,
      );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final text = base.textTheme.apply(bodyColor: c.ink, displayColor: c.ink);
  return base.copyWith(
    extensions: [c],
    scaffoldBackgroundColor: c.paper,
    dividerColor: c.contour,
    canvasColor: c.surface,
    textTheme: text.copyWith(
      bodyMedium: text.bodyMedium?.copyWith(fontSize: 16, height: 1.35),
      bodySmall: text.bodySmall?.copyWith(
        fontSize: 14,
        color: c.soft,
        height: 1.4,
      ),
      titleLarge: text.titleLarge?.copyWith(
        fontSize: 23,
        fontWeight: FontWeight.w700,
        letterSpacing: -.6,
      ),
      titleMedium: text.titleMedium?.copyWith(
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
      headlineLarge: text.headlineLarge?.copyWith(
        fontSize: 33,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.15,
      ),
    ),
    appBarTheme: AppBarTheme(
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      backgroundColor: c.paper,
      foregroundColor: c.ink,
      titleTextStyle: text.titleMedium!.copyWith(
        color: c.ink,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.paper,
      showDragHandle: true,
      dragHandleColor: c.contour,
      clipBehavior: Clip.antiAlias,
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: c.brand,
        minimumSize: const Size.square(48),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 54),
        padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 14),
        textStyle: text.labelLarge!.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: text.labelLarge!.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      labelStyle: TextStyle(color: c.soft, fontSize: 16),
      helperStyle: TextStyle(color: c.soft, fontSize: 13),
      counterStyle: TextStyle(color: c.soft),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.contour),
      ),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.brand, width: 1.8),
      ),
    ),
    dividerTheme: DividerThemeData(space: 1, thickness: 1, color: c.contour),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.brand,
      linearTrackColor: c.tint,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.ink,
      contentTextStyle: text.bodyMedium!.copyWith(color: c.paper, fontSize: 15),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.children,
    this.maxWidth = 660,
    this.scroll,
    this.id,
  });
  final List<Widget> children;
  final double maxWidth;
  final ScrollController? scroll;
  final String? id;
  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: ListView(
          key: id == null ? null : PageStorageKey(id),
          controller: scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            width < 360 ? 16 : 22,
            10,
            width < 360 ? 16 : 22,
            34,
          ),
          children: children,
        ),
      ),
    );
  }
}

class Group extends StatelessWidget {
  const Group({
    super.key,
    required this.children,
    this.padding = EdgeInsets.zero,
    this.lines = true,
    this.fill,
  });
  final List<Widget> children;
  final EdgeInsets padding;
  final bool lines;
  final Color? fill;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: fill ?? c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: c.contour, width: .8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: List.generate(
            children.length,
            (i) => <Widget>[
              if (lines && i != 0) const Divider(indent: 18, endIndent: 14),
              children[i],
            ],
          ).expand((x) => x).toList(),
        ),
      ),
    );
  }
}

class Caption extends StatelessWidget {
  const Caption(
    this.label, {
    super.key,
    this.center = false,
    this.tone,
    this.bold = false,
  });
  final String label;
  final bool center, bold;
  final Color? tone;
  @override
  Widget build(BuildContext context) => Text(
    label,
    textAlign: center ? TextAlign.center : TextAlign.start,
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: tone ?? context.colors.soft,
      fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
    ),
  );
}

class Section extends StatelessWidget {
  const Section(this.title, {super.key, this.action});
  final String title;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      top: action == null ? 23 : 12,
      bottom: action == null ? 12 : 5,
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: context.colors.ink,
              fontSize: 19,
              fontWeight: FontWeight.w700,
              letterSpacing: -.4,
            ),
          ),
        ),
        ?action,
      ],
    ),
  );
}

class Headline extends StatelessWidget {
  const Headline(this.title, {super.key, this.action});
  final String title;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                fontSize: context.narrow ? 28 : 33,
              ),
            ),
          ),
        ),
        ?action,
      ],
    ),
  );
}

class ActionButton extends StatelessWidget {
  const ActionButton(
    this.title,
    this.onTap, {
    super.key,
    this.icon,
    this.secondary = false,
    this.loading = false,
  });
  final String title;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool secondary, loading;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return FilledButton(
      onPressed: loading ? null : onTap,
      style: secondary
          ? FilledButton.styleFrom(
              backgroundColor: c.tint,
              foregroundColor: c.brand,
            )
          : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (loading)
            const SizedBox.square(
              dimension: 21,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else if (icon != null)
            Icon(icon, size: 21),
          if (loading || icon != null) const SizedBox(width: 9),
          Flexible(child: Text(title, textAlign: TextAlign.center)),
        ],
      ),
    );
  }
}

class FormPair extends StatelessWidget {
  const FormPair(this.a, this.b, {super.key, this.ratio = 1});
  final Widget a, b;
  final int ratio;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (context.big || box.maxWidth < 290) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [a, const SizedBox(height: 14), b],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: ratio, child: a),
          const SizedBox(width: 12),
          Expanded(child: b),
        ],
      );
    },
  );
}

class SelectField<T> extends StatelessWidget {
  const SelectField(
    this.label,
    this.value,
    this.options,
    this.onSelect, {
    super.key,
    this.enabled = true,
  });
  final String label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onSelect;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<T>(
      key: ValueKey((label, value)),
      initialValue: options.containsKey(value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      menuMaxHeight: math.min(460, MediaQuery.sizeOf(context).height * .72),
      borderRadius: BorderRadius.circular(16),
      items: [
        for (final x in options.entries)
          DropdownMenuItem<T>(
            value: x.key,
            child: Text(
              x.value,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: context.colors.ink, fontSize: 16),
            ),
          ),
      ],
      onChanged: enabled
          ? (n) {
              if (n != null) onSelect(n);
            }
          : null,
    );
  }
}

class Entry extends StatelessWidget {
  const Entry(
    this.label,
    this.controller, {
    super.key,
    this.numeric = false,
    this.decimal = false,
    this.ascii = false,
    this.upper = false,
    this.enabled = true,
    this.limit,
    this.onChanged,
    this.hint,
    this.submit,
    this.secret = false,
    this.action,
    this.auto = false,
    this.focus,
  });
  final String label;
  final TextEditingController controller;
  final bool numeric, decimal, ascii, upper, enabled, secret, auto;
  final int? limit;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final VoidCallback? submit;
  final Widget? action;
  final FocusNode? focus;
  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: enabled,
    focusNode: focus,
    autofocus: auto,
    autocorrect: false,
    enableSuggestions: false,
    onChanged: onChanged,
    onSubmitted: submit == null ? null : (_) => submit?.call(),
    obscureText: secret,
    textInputAction: submit == null
        ? TextInputAction.next
        : TextInputAction.done,
    textCapitalization: upper
        ? TextCapitalization.characters
        : TextCapitalization.none,
    smartDashesType: SmartDashesType.disabled,
    smartQuotesType: SmartQuotesType.disabled,
    keyboardType: decimal
        ? const TextInputType.numberWithOptions(decimal: true)
        : numeric
        ? TextInputType.number
        : secret
        ? TextInputType.visiblePassword
        : TextInputType.text,
    style: TextStyle(
      fontFeatures: numeric || decimal ? numbers : null,
      fontSize: 17,
    ),
    inputFormatters: [
      if (numeric) FilteringTextInputFormatter.digitsOnly,
      if (ascii) FilteringTextInputFormatter.allow(RegExp('[ -~]')),
      if (decimal) FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
      if (limit != null) LengthLimitingTextInputFormatter(limit),
    ],
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      suffixIcon: action,
    ),
  );
}

class Notice extends StatelessWidget {
  const Notice(
    this.text, {
    super.key,
    this.dismiss,
    this.warning = true,
    this.icon,
  });
  final String text;
  final VoidCallback? dismiss;
  final bool warning;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final c = context.colors, tone = warning ? c.danger : c.soft;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Icon(
              icon ??
                  (warning
                      ? Icons.error_outline_rounded
                      : Icons.info_outline_rounded),
              color: tone,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Caption(text, tone: tone, bold: warning),
            ),
            if (dismiss != null)
              IconButton(
                onPressed: dismiss,
                icon: const Icon(Icons.close_rounded),
                tooltip: 'Descartar',
              ),
          ],
        ),
      ),
    );
  }
}

void toast(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<void> act(BuildContext context, Future<void> Function() fn) async {
  try {
    await fn();
  } catch (e) {
    if (context.mounted) toast(context, readable(e));
  }
}

Future<T?> sheet<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
            child: child,
          ),
        ),
      ),
    );
