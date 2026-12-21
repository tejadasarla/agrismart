import 'package:flutter/material.dart';

import '../i18n.dart';
import '../theme.dart';

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final VoidCallback? onTap;
  final Color borderColor;
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.color = AppColors.card,
    this.onTap,
    this.borderColor = AppColors.line,
  });

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color == AppColors.card ? borderColor : color),
      ),
      child: child,
    );
    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(borderRadius: BorderRadius.circular(20), onTap: onTap, child: box),
    );
  }
}

/// Dark "soil" card used for the main number on a screen.
class HeroCard extends StatelessWidget {
  final Widget child;
  const HeroCard({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.soil, borderRadius: BorderRadius.circular(24)),
        child: DefaultTextStyle.merge(style: const TextStyle(color: Colors.white), child: child),
      );
}

class Pill extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;
  const Pill(this.text, {super.key, this.bg = AppColors.goodSoft, this.fg = AppColors.good});
  factory Pill.warn(String t) => Pill(t, bg: AppColors.warnSoft, fg: AppColors.warn);
  factory Pill.bad(String t) => Pill(t, bg: AppColors.badSoft, fg: AppColors.bad);
  factory Pill.neutral(String t) => Pill(t, bg: const Color(0xFFE4E7DF), fg: const Color(0xFF3D4A42));

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w700)),
      );
}

class SectionTitle extends StatelessWidget {
  final String text;
  final String? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 8),
        child: Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 18, fontFamily: AppFonts.heading, fontWeight: FontWeight.w800))),
          if (trailing != null) Text(trailing!, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
        ]),
      );
}

class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final bool dark;
  const StatTile(this.label, this.value, {super.key, this.dark = false});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: dark ? AppColors.soil2 : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: dark ? null : Border.all(color: AppColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontSize: 12, color: dark ? AppColors.onSoilMuted : AppColors.muted)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: dark ? Colors.white : AppColors.ink)),
        ]),
      );
}

/// Loading / error / data wrapper for a Future, with a retry button.
class AsyncView<T> extends StatelessWidget {
  final Future<T>? future;
  final Widget Function(T data) builder;
  final VoidCallback onRetry;
  final T? initialData; // e.g. cached data, shown while the fresh copy loads

  const AsyncView({
    super.key,
    required this.future,
    required this.builder,
    required this.onRetry,
    this.initialData,
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: future,
        initialData: initialData,
        builder: (context, snap) {
          if (snap.hasError) return ErrorBox(snap.error.toString(), onRetry: onRetry);
          // Keep showing what we have while a reload runs: no spinner flash.
          if (snap.hasData) return builder(snap.data as T);
          if (snap.connectionState != ConnectionState.done) {
            return const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
          }
          return builder(snap.data as T);
        },
      );
}

class ErrorBox extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const ErrorBox(this.message, {super.key, this.onRetry});
  @override
  Widget build(BuildContext context) => AppCard(
        color: AppColors.badSoft,
        child: Row(children: [
          const Icon(Icons.error_outline, color: AppColors.bad),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: const TextStyle(fontSize: 14))),
          if (onRetry != null) TextButton(onPressed: onRetry, child: Text(L.t('tryAgain'))),
        ]),
      );
}

/// Short pop-up message. A new one replaces the old one instead of queueing
/// (e.g. after deleting several checks quickly). Look: snackBarTheme in theme.dart.
void showSnack(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(
    content: Row(children: [
      const Icon(Icons.info_outline, size: 20, color: AppColors.turmeric),
      const SizedBox(width: 10),
      Expanded(child: Text(text)),
    ]),
    duration: const Duration(seconds: 3),
  ));

/// Dropdown with a label. DropdownButtonFormField.value is deprecated, so we
/// wrap a plain DropdownButton instead.
class LabeledDropdown<T> extends StatelessWidget {
  final String label;
  final T? value;
  final List<T> options;
  final String Function(T) display;
  final ValueChanged<T?> onChanged;
  const LabeledDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.display,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => InputDecorator(
        decoration: InputDecoration(labelText: label, contentPadding: const EdgeInsets.fromLTRB(14, 6, 8, 6)),
        isEmpty: value == null,
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            isExpanded: true,
            isDense: true,
            items: [for (final o in options) DropdownMenuItem<T>(value: o, child: Text(display(o), overflow: TextOverflow.ellipsis))],
            onChanged: onChanged,
          ),
        ),
      );
}

/// Screen title with the same words in the other language underneath.
class PageTitle extends StatelessWidget {
  final String textKey;
  final String? title; // e.g. a field's name instead of a translated key
  const PageTitle(this.textKey, {super.key, this.title});

  @override
  Widget build(BuildContext context) {
    final sub = L.alt(textKey);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title ?? L.t(textKey)),
        if (sub.isNotEmpty)
          Text(
            sub,
            style: const TextStyle(
              fontFamily: AppFonts.body,
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.muted,
            ),
          ),
      ],
    );
  }
}

/// Bottom padding for pages inside the tab shell. The glass bottom bar floats over the
/// page, so lists need room to scroll their last item above it.
double bottomGap(BuildContext context, [double extra = 24]) =>
    MediaQuery.paddingOf(context).bottom + extra;

/// Rounded dashed outline; Flutter has no dashed BoxBorder built in.
class DashedBorderPainter extends CustomPainter {
  final Color color;
  final double width;
  final double radius;
  final double dash;
  DashedBorderPainter({required this.color, required this.width, required this.radius, this.dash = 8});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = width
      ..style = PaintingStyle.stroke;
    final rect = Offset(width / 2, width / 2) & Size(size.width - width, size.height - width);
    final outline = Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    for (final metric in outline.computeMetrics()) {
      for (double d = 0; d < metric.length; d += dash * 2) {
        canvas.drawPath(metric.extractPath(d, d + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(DashedBorderPainter old) =>
      old.color != color || old.width != width || old.radius != radius || old.dash != dash;
}
