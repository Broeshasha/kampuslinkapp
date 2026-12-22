import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/god/god_api.dart';
import '../../data/god/god_values.dart';

/// Eagle Eye building blocks: a section card that loads on its own (with
/// "Try again" and the date of a saved copy), a big tile, a tiny bar chart.

String hhmm(DateTime d) {
  final l = d.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

String whenText(DateTime d) {
  final l = d.toLocal();
  return '${isoDay(l)} ${hhmm(l)}';
}

Color levelColor(BuildContext context, Level l) => switch (l) {
  Level.green => context.kc.success,
  Level.amber => context.kc.warning,
  Level.red => context.kc.danger,
  Level.grey => context.kc.textSecondary,
};

String levelWord(Level l) => switch (l) {
  Level.green => 'green',
  Level.amber => 'amber',
  Level.red => 'red',
  Level.grey => 'unknown',
};

/// A dashboard section. [async] = its own source; [body] builds from the data.
class GodSection<T> extends StatelessWidget {
  const GodSection({
    super.key,
    required this.title,
    required this.meaning,
    required this.async,
    required this.body,
    required this.onRetry,
    this.at,
    this.stale,
  });

  final String title;

  /// One line: what this section is for.
  final String meaning;
  final AsyncValue<T> async;
  final Widget Function(BuildContext context, T data) body;
  final VoidCallback onRetry;
  final DateTime? Function(T data)? at;
  final bool Function(T data)? stale;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final child = async.when(
      skipLoadingOnRefresh: false,
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: KSpace.md),
        child: LinearProgressIndicator(minHeight: 3),
      ),
      error: (e, _) => _Problem(error: e, onRetry: onRetry),
      data: (d) {
        final when = at?.call(d);
        final old = stale?.call(d) ?? false;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            body(context, d),
            if (when != null)
              Padding(
                padding: const EdgeInsets.only(top: KSpace.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        old ? 'Offline: saved copy from ${whenText(when)}' : 'Updated ${whenText(when)}',
                        key: old ? const Key('god-stale') : null,
                        style: t.bodySmall?.copyWith(color: old ? context.kc.warning : context.kc.textSecondary),
                      ),
                    ),
                    if (old) TextButton(onPressed: onRetry, child: const Text('Try again')),
                  ],
                ),
              ),
          ],
        );
      },
    );
    return Card(
      margin: const EdgeInsets.only(bottom: KSpace.md),
      child: Padding(
        padding: const EdgeInsets.all(KSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: t.titleMedium),
            const SizedBox(height: 2),
            Text(meaning, style: t.bodySmall?.copyWith(color: context.kc.textSecondary)),
            const SizedBox(height: KSpace.sm),
            child,
          ],
        ),
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final notAdmin = error is GodNotAdmin;
    return Row(
      children: [
        Expanded(
          child: Text(
            notAdmin ? 'Not available for this account.' : 'Could not load (no network, or the server is slow).',
            style: TextStyle(color: context.kc.textSecondary),
          ),
        ),
        if (!notAdmin) TextButton(key: const Key('god-retry'), onPressed: onRetry, child: const Text('Try again')),
      ],
    );
  }
}

/// One of the 5 big tiles at the top.
class GodTile extends StatelessWidget {
  const GodTile({
    super.key,
    required this.label,
    required this.value,
    required this.meaning,
    this.trend = Trend.none,
    this.before,
    this.color,
  });

  final String label;
  final String value;
  final String meaning;
  final Trend trend;
  final String? before;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final arrow = switch (trend) {
      Trend.up => Icons.arrow_upward_rounded,
      Trend.down => Icons.arrow_downward_rounded,
      Trend.same => Icons.arrow_forward_rounded,
      Trend.none => null,
    };
    final arrowColor = switch (trend) {
      Trend.up => context.kc.success,
      Trend.down => context.kc.danger,
      _ => context.kc.textSecondary,
    };
    return Container(
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: context.kc.surfaceRaised,
        borderRadius: BorderRadius.circular(KRadius.chip),
        border: Border.all(color: color ?? context.kc.border, width: color == null ? 1 : 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: t.labelMedium?.copyWith(color: context.kc.textSecondary), maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 4),
          Row(
            children: [
              Flexible(
                child: Text(value, style: t.headlineSmall?.copyWith(color: color, fontWeight: FontWeight.w700),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              if (arrow != null) ...[const SizedBox(width: 4), Icon(arrow, size: 18, color: arrowColor)],
            ],
          ),
          if (before != null)
            Text('last week: $before', style: t.bodySmall?.copyWith(color: context.kc.textSecondary)),
          const SizedBox(height: 4),
          Text(meaning, style: t.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

/// A tiny bar chart (one bar per day). "<10" / missing days = a faint stub,
/// never a made-up height.
class GodBars extends StatelessWidget {
  const GodBars({super.key, required this.points, this.height = 64, this.label});

  final List<({DateTime day, Object? v})> points;
  final double height;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme.bodySmall?.copyWith(color: context.kc.textSecondary);
    if (points.isEmpty) return Text('No saved days yet.', style: t);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (label != null) Text(label!, style: t),
        SizedBox(
          height: height,
          child: CustomPaint(
            painter: _BarsPainter([for (final p in points) countValue(p.v)], context.kc.accent, context.kc.border),
          ),
        ),
        Row(
          children: [
            Text(isoDay(points.first.day).substring(5), style: t),
            const Spacer(),
            Text('${isoDay(points.last.day).substring(5)}: ${countText(points.last.v)}', style: t),
          ],
        ),
      ],
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.values, this.color, this.faint);

  final List<num?> values;
  final Color color;
  final Color faint;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxV = values.fold<num>(0, (m, v) => v != null && v > m ? v : m);
    final w = size.width / values.length;
    final p = Paint()..color = color;
    final f = Paint()..color = faint;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      final x = i * w + w * 0.15;
      final bw = w * 0.7;
      if (v == null) {
        canvas.drawRect(Rect.fromLTWH(x, size.height - 3, bw, 3), f);
      } else {
        final h = maxV == 0 ? 0.0 : (v / maxV) * (size.height - 2);
        canvas.drawRect(Rect.fromLTWH(x, size.height - h, bw, h), p);
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.values != values || old.color != color;
}

/// A small 2-column table (label, values...).
class GodTable extends StatelessWidget {
  const GodTable({super.key, required this.head, required this.rows, this.empty = 'Nothing yet.'});

  final List<String> head;
  final List<List<String>> rows;
  final String empty;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme.bodySmall;
    if (rows.isEmpty) return Text(empty, style: t?.copyWith(color: context.kc.textSecondary));
    Widget cell(String s, {bool bold = false, bool first = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
      child: Text(s, style: bold ? t?.copyWith(fontWeight: FontWeight.w700) : t,
          textAlign: first ? TextAlign.start : TextAlign.end, maxLines: 2, overflow: TextOverflow.ellipsis),
    );
    return Table(
      columnWidths: {0: const FlexColumnWidth(3), for (var i = 1; i < head.length; i++) i: const FlexColumnWidth(1.2)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(children: [for (var i = 0; i < head.length; i++) cell(head[i], bold: true, first: i == 0)]),
        for (final r in rows) TableRow(children: [for (var i = 0; i < r.length; i++) cell(r[i], first: i == 0)]),
      ],
    );
  }
}

/// "Label ........ value" line.
class GodLine extends StatelessWidget {
  const GodLine(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );
}
