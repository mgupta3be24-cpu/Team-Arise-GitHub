import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'labflow_ui.dart';

class LabChartGrid extends StatelessWidget {
  const LabChartGrid({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, c) {
    final columns = c.maxWidth >= 760 ? 2 : 1;
    final width = (c.maxWidth - (columns - 1) * 14) / columns;
    return Wrap(spacing: 14, runSpacing: 12, children: [
      for (final child in children) SizedBox(width: width, height: 258, child: child),
    ]);
  });
}

class _ChartPanel extends StatelessWidget {
  const _ChartPanel({required this.title, required this.subtitle, required this.child});
  final String title, subtitle;
  final Widget child;
  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(title, style: Theme.of(context).textTheme.titleLarge),
    const SizedBox(height: 4), Text(subtitle, style: const TextStyle(color: LabColors.muted, fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
    const SizedBox(height: 16), Expanded(child: child),
  ])));
}

class _EmptyChart extends StatelessWidget {
  const _EmptyChart(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
    const Icon(Icons.insights_outlined, size: 38, color: Color(0xFFB9C3D8)), const SizedBox(height: 10), Text(message, textAlign: TextAlign.center, style: const TextStyle(color: LabColors.muted, fontSize: 13)),
  ]));
}

class LabTrendCard extends StatelessWidget {
  const LabTrendCard({super.key, required this.title, required this.subtitle, required this.values, required this.color, required this.empty});
  final String title, subtitle, empty;
  final Map<String, double> values;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final entries = values.entries.where((e) => e.value.isFinite).toList();
    final visible = entries.skip(math.max(0, entries.length - 7)).toList();
    return _ChartPanel(title: title, subtitle: subtitle, child: visible.isEmpty ? _EmptyChart(empty) : Column(children: [
      Row(children: [Text('${visible.last.value.toStringAsFixed(1)}%', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: color)), const SizedBox(width: 8), const Expanded(child: Text('Latest recorded', style: TextStyle(color: LabColors.muted, fontSize: 11)))]),
      const SizedBox(height: 8),
      Expanded(child: Semantics(label: visible.map((e) => '${e.key}: ${e.value.toStringAsFixed(1)} percent').join(', '), child: RepaintBoundary(child: TweenAnimationBuilder<double>(
        key: ValueKey(visible.map((e) => '${e.key}:${e.value}').join('|')),
        tween: Tween(begin: 0.0, end: 1.0), duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 450), curve: Curves.easeOutCubic,
        builder: (_, progress, __) => CustomPaint(painter: _TrendPainter(visible, color, progress, Directionality.of(context)), child: const SizedBox.expand()),
      )))),
    ]));
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.values, this.color, this.progress, this.direction);
  final List<MapEntry<String, double>> values;
  final Color color;
  final double progress;
  final TextDirection direction;
  void label(Canvas canvas, String text, Offset offset, {double maxWidth = 50}) {
    final painter = TextPainter(text: TextSpan(text: text, style: const TextStyle(fontSize: 10, color: LabColors.muted)), textDirection: direction, maxLines: 1, ellipsis: '…')..layout(maxWidth: math.max(1.0, maxWidth));
    painter.paint(canvas, offset);
  }
  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 80 || size.height < 50) return;
    final rect = Rect.fromLTRB(36, 8, size.width - 12, size.height - 24);
    final grid = Paint()..color = LabColors.border..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = rect.bottom - rect.height * i / 4;
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), grid);
      label(canvas, '${i * 25}%', Offset(0, y - 6), maxWidth: 34);
    }
    final points = <Offset>[];
    final step = values.length == 1 ? rect.width : rect.width / (values.length - 1);
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1 ? rect.center.dx : rect.left + step * i;
      final y = rect.bottom - rect.height * values[i].value.clamp(0.0, 100.0).toDouble() / 100 * progress;
      points.add(Offset(x, y));
      final raw = values[i].key;
      final caption = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw) ? raw.substring(5) : raw;
      final width = math.min(60.0, rect.width / values.length);
      label(canvas, caption, Offset((x - width / 2).clamp(0.0, size.width - width).toDouble(), rect.bottom + 7), maxWidth: width);
    }
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) { line.lineTo(p.dx, p.dy); }
    if (points.length > 1) {
      final area = Path.from(line)..lineTo(points.last.dx, rect.bottom)..lineTo(points.first.dx, rect.bottom)..close();
      canvas.drawPath(area, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withOpacity(.23), color.withOpacity(.015)]).createShader(rect));
      canvas.drawPath(line, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2.6..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round);
    }
    for (final p in points) { canvas.drawCircle(p, 4, Paint()..color = color); canvas.drawCircle(p, 1.8, Paint()..color = Colors.white); }
  }
  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) => oldDelegate.progress != progress || oldDelegate.values != values || oldDelegate.color != color || oldDelegate.direction != direction;
}

class LabProgressCard extends StatelessWidget {
  const LabProgressCard({super.key, required this.completed, required this.expected});
  final int completed, expected;
  @override
  Widget build(BuildContext context) {
    final ratio = expected <= 0 ? 0.0 : (completed / expected).clamp(0.0, 1.0).toDouble();
    return _ChartPanel(title: 'Evaluation completion', subtitle: 'Student–activity evaluation records', child: expected == 0 ? const _EmptyChart('Add lab activities to start tracking progress.') : Row(children: [
      Expanded(child: Center(child: SizedBox(width: 130, height: 130, child: TweenAnimationBuilder<double>(tween: Tween<double>(begin: 0.0, end: ratio), duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 500), curve: Curves.easeOutCubic, builder: (_, value, __) => Stack(alignment: Alignment.center, children: [
        SizedBox.expand(child: CircularProgressIndicator(value: value, strokeWidth: 12, backgroundColor: const Color(0xFFE8EAF5), color: LabColors.primary, strokeCap: StrokeCap.round)),
        Text('${(ratio * 100).round()}%', style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800)),
      ]))))), const SizedBox(width: 16), Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$completed completed', style: const TextStyle(fontWeight: FontWeight.w700, color: LabColors.primary)), const SizedBox(height: 12), Text('${math.max(0, expected - completed)} pending', style: const TextStyle(color: LabColors.muted)), const SizedBox(height: 12), Text('$expected total', style: const TextStyle(color: LabColors.muted, fontSize: 12)),
      ])),
    ]));
  }
}

class LabTeamCard extends StatelessWidget {
  const LabTeamCard({super.key, required this.values, this.sizes = const {}});
  final Map<String, double> values;
  final Map<String, int> sizes;
  @override
  Widget build(BuildContext context) {
    final counts = values.isEmpty;
    final data = counts ? sizes.map((key, value) => MapEntry(key, value.toDouble())) : values;
    final teams = data.entries.where((e) => e.value.isFinite).toList()..sort((a,b) => b.value.compareTo(a.value));
    final scale = counts && teams.isNotEmpty ? math.max(1.0, teams.first.value) : 100.0;
    return _ChartPanel(title: counts ? 'Team distribution' : 'Team performance', subtitle: counts ? 'Active students per team' : 'Average recorded score • ${teams.length} evaluated teams', child: teams.isEmpty ? const _EmptyChart('Assign students to teams to see the distribution.') : ListView.separated(itemCount: teams.length, separatorBuilder: (_, __) => const SizedBox(height: 10), itemBuilder: (_, index) {
      final e = teams[index];
      return Row(children: [SizedBox(width: 86, child: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))), Expanded(child: TweenAnimationBuilder<double>(tween: Tween<double>(begin: 0.0, end: (e.value / scale).clamp(0.0, 1.0).toDouble()), duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 400), builder: (_, v, __) => ClipRRect(borderRadius: BorderRadius.circular(5), child: LinearProgressIndicator(value: v, minHeight: 10, color: LabColors.primary, backgroundColor: const Color(0xFFE8EAF5))))), const SizedBox(width: 8), SizedBox(width: 47, child: Text(counts ? '${e.value.toInt()}' : '${e.value.toStringAsFixed(0)}%', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)))]);
    }));
  }
}
