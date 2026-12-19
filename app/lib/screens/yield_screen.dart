import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../i18n.dart';
import '../intercrops.dart' show intercropKey;
import '../models.dart';
import '../services/api.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// "₹34,400" with Indian digit grouping (12,34,567).
String rupees(num value) {
  final s = value.round().toString();
  if (s.length <= 3) return '₹$s';
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '₹${parts.join(',')},$last3';
}

String _q(num v) => soilNumber(v.toDouble());

/// Yield estimate for one field: range per acre, whole field, income at today's
/// mandi price, a district trend chart and what is pushing the number up or down.
class YieldScreen extends StatefulWidget {
  final String fieldId;
  const YieldScreen({super.key, required this.fieldId});

  @override
  State<YieldScreen> createState() => _YieldScreenState();
}

class _YieldScreenState extends State<YieldScreen> {
  late Future<Map<String, dynamic>> _advice = Api.advise(widget.fieldId, 'yield');

  void _retry() => setState(() { _advice = Api.advise(widget.fieldId, 'yield'); });

  @override
  Widget build(BuildContext context) {
    final field = Api.cachedField(widget.fieldId);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(L.t('yieldEstimate')),
            Text(
              [
                L.alt('yieldEstimate'),
                if (field != null) field.name,
                if (field?.crop != null) cap(field!.crop),
              ].join(' · '),
              style: const TextStyle(
                fontFamily: AppFonts.body,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
      ),
      body: AsyncView<Map<String, dynamic>>(
        future: _advice,
        onRetry: _retry,
        builder: (a) => _body((a['result'] as Map).cast<String, dynamic>()),
      ),
    );
  }

  Widget _body(Map<String, dynamic> r) {
    final low = r['low_q_acre'] as num;
    final high = r['high_q_acre'] as num;
    final likely = r['likely_q_acre'] as num;
    final price = (r['price'] as Map?)?.cast<String, dynamic>();
    final factors = ((r['factors'] as List?) ?? const []).map((f) => (f as Map).cast<String, dynamic>()).toList();
    final history = ((r['history'] as List?) ?? const []).map((h) => (h as Map).cast<String, dynamic>()).toList();
    final key = 'crop_${intercropKey(r['crop'] as String?)}';
    final crop = L.t(key) == key ? cap(r['crop'] as String?) : L.t(key);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: [
        HeroCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L.t('expectedSeason'), style: const TextStyle(color: AppColors.onSoilMuted, fontSize: 14)),
            const SizedBox(height: 4),
            Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: '${_q(low)}–${_q(high)} ',
                  style: const TextStyle(fontFamily: AppFonts.heading, fontSize: 36, fontWeight: FontWeight.w800),
                ),
                TextSpan(text: L.t('qPerAcre'), style: const TextStyle(fontSize: 15, color: AppColors.onSoilMuted)),
              ]),
            ),
            const SizedBox(height: 4),
            Text(
              '${L.t('likeliest')} ${_q(likely)} · ${L.t('wholeField')} ≈ ${r['field_total_q']} ${L.t('quintals')}',
              style: const TextStyle(fontSize: 14, color: Colors.white),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        AppCard(
          child: price == null
              ? Text(L.t('noPrice'), style: const TextStyle(color: AppColors.muted))
              : Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        '${L.t('incomePerAcre')} ${rupees(price['modal_price'] as num)}/q',
                        style: const TextStyle(fontSize: 13, color: AppColors.muted),
                      ),
                      Text(
                        '${rupees(price['income_low'] as num)} – ${rupees(price['income_high'] as num)}',
                        style: const TextStyle(fontFamily: AppFonts.heading, fontSize: 20, fontWeight: FontWeight.w800),
                      ),
                    ]),
                  ),
                  TextButton.icon(
                    onPressed: () => context.push('/market'),
                    icon: const Icon(Icons.currency_rupee, size: 18),
                    label: Text(L.t('prices')),
                  ),
                ]),
        ),
        if (history.isNotEmpty) ...[
          const SizedBox(height: 10),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(
                    switch (r['basis']) {
                      'des_district' => L.f('districtYieldIn', {'crop': crop, 'district': '${r['district']}'}),
                      'des_state' => L.f('stateYield', {'crop': crop}),
                      _ => L.f('districtYield', {'crop': crop}),
                    },
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                ),
                if (r['basis'] == 'sample') Pill.neutral(L.t('sample')),
              ]),
              Text(L.t('qPerAcre'), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              const SizedBox(height: 8),
              SizedBox(
                height: 150,
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _YieldChart(
                    years: [for (final h in history) h['year'] as int],
                    values: [for (final h in history) (h['q_acre'] as num).toDouble()],
                    likely: likely.toDouble(),
                    low: low.toDouble(),
                    high: high.toDouble(),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(L.t('chartNote'), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              if ('${r['basis']}'.startsWith('des'))
                Text(L.t('yieldSourceDes'), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
        ],
        if (factors.isNotEmpty) ...[
          SectionTitle(L.t('whatMoves')),
          AppCard(
            child: Column(children: [
              for (final f in factors) _factorRow(f),
            ]),
          ),
        ],
        const SizedBox(height: 10),
        Text(
          L.t('${r['basis']}'.startsWith('des') ? 'yieldNoteDes' : 'yieldNote'),
          style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
        ),
      ],
    );
  }

  Widget _factorRow(Map<String, dynamic> f) {
    final effect = f['effect'] as String?;
    final (IconData icon, Color color) = switch (effect) {
      'up' => (Icons.add_circle, AppColors.good),
      'down' => (Icons.remove_circle, AppColors.bad),
      _ => (Icons.info, AppColors.muted),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(L.t('f_${f['key']}'), style: const TextStyle(fontSize: 14.5))),
      ]),
    );
  }
}

/// Black line: district average by year. Gold dot and bar: this season's estimate and range.
class _YieldChart extends CustomPainter {
  final List<int> years;
  final List<double> values;
  final double likely, low, high;
  _YieldChart({required this.years, required this.values, required this.likely, required this.low, required this.high});

  @override
  void paint(Canvas canvas, Size size) {
    const left = 30.0, bottom = 20.0, top = 6.0;
    final plotW = size.width - left - 8;
    final plotH = size.height - bottom - top;
    final all = [...values, low, high];
    var minY = (all.reduce(math.min) * 0.9).floorToDouble();
    var maxY = (all.reduce(math.max) * 1.05).ceilToDouble();
    if (maxY - minY < 2) maxY = minY + 2;

    final count = values.length + 1; // history + this season
    double x(int i) => left + plotW * i / (count - 1);
    double y(double v) => top + plotH * (1 - (v - minY) / (maxY - minY));

    final grid = Paint()
      ..color = AppColors.line
      ..strokeWidth = 1;
    const label = TextStyle(fontSize: 11, color: AppColors.muted, fontFamily: AppFonts.body);
    for (var k = 0; k < 3; k++) {
      final v = minY + (maxY - minY) * k / 2;
      canvas.drawLine(Offset(left, y(v)), Offset(size.width - 8, y(v)), grid);
      _text(canvas, v.round().toString(), Offset(0, y(v) - 7), label);
    }
    for (var i = 0; i < count; i++) {
      final year = i < years.length ? years[i] : years.last + 1;
      _text(canvas, '$year', Offset(x(i) - 14, size.height - 15), label);
    }

    // District line
    final line = Paint()
      ..color = AppColors.ink
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(x(0), y(values.first));
    for (var i = 1; i < values.length; i++) {
      path.lineTo(x(i), y(values[i]));
    }
    canvas.drawPath(path, line);
    for (var i = 0; i < values.length; i++) {
      canvas.drawCircle(Offset(x(i), y(values[i])), 3, Paint()..color = AppColors.ink);
    }

    // This season: range bar + likely dot, joined to the last year with a dashed hint
    final xs = x(count - 1);
    canvas.drawLine(
      Offset(xs, y(high)),
      Offset(xs, y(low)),
      Paint()
        ..color = AppColors.turmeric.withValues(alpha: 0.45)
        ..strokeWidth = 12
        ..strokeCap = StrokeCap.round,
    );
    final link = Paint()
      ..color = AppColors.turmeric
      ..strokeWidth = 2;
    final from = Offset(x(values.length - 1), y(values.last));
    final to = Offset(xs, y(likely));
    const dashes = 6;
    for (var d = 0; d < dashes; d += 2) {
      canvas.drawLine(Offset.lerp(from, to, d / dashes)!, Offset.lerp(from, to, (d + 1) / dashes)!, link);
    }
    canvas.drawCircle(to, 6, Paint()..color = AppColors.turmeric);
    canvas.drawCircle(
      to,
      6,
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  void _text(Canvas canvas, String s, Offset at, TextStyle style) {
    final tp = TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(_YieldChart old) =>
      old.likely != likely || old.low != low || old.high != high || old.values != values;
}
