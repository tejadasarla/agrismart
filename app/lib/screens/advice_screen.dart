import 'package:flutter/material.dart';

import '../i18n.dart';
import '../models.dart';
import '../services/api.dart';
import '../theme.dart';
import '../widgets/common.dart';

// Shared screen for crop, fertilizer and irrigation advice.
class AdviceScreen extends StatefulWidget {
  final String fieldId;
  final String type;
  const AdviceScreen({super.key, required this.fieldId, required this.type});
  @override
  State<AdviceScreen> createState() => _AdviceScreenState();
}

class _AdviceScreenState extends State<AdviceScreen> {
  late Future<Map<String, dynamic>> _advice = Api.advise(widget.fieldId, widget.type);

  String get _titleKey => switch (widget.type) {
        'crop' => 'cropAdvice',
        'fertilizer' => 'fertilizer',
        _ => 'irrigation',
      };

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: PageTitle(_titleKey)),
        body: AsyncView<Map<String, dynamic>>(
          future: _advice,
          onRetry: () => setState(() { _advice = Api.advise(widget.fieldId, widget.type); }),
          builder: (a) {
            final ex = (a['explanation'] as Map?)?.cast<String, dynamic>() ?? {};
            final r = (a['result'] as Map?)?.cast<String, dynamic>() ?? {};
            final reasons = (ex['reasons'] as List?)?.cast<String>() ?? const [];
            final details = switch (widget.type) {
              'crop' => _crop(r),
              'fertilizer' => _fertilizer(r),
              _ => _irrigation(r),
            };
            return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), children: [
              HeroCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${ex['title'] ?? ''}', style: const TextStyle(fontSize: 24, fontFamily: AppFonts.heading, fontWeight: FontWeight.w800, height: 1.2)),
                  const SizedBox(height: 6),
                  Text('${ex['summary'] ?? ''}', style: const TextStyle(fontSize: 15.5, color: AppColors.onSoilMuted, height: 1.4)),
                ]),
              ),
              const SizedBox(height: 14),
              ...details,
              if (reasons.isNotEmpty) ...[
                SectionTitle(L.t('why')),
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final s in reasons)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.check_circle_outline, size: 18, color: AppColors.good)),
                          const SizedBox(width: 8),
                          Expanded(child: Text(s, style: const TextStyle(fontSize: 15, height: 1.35))),
                        ]),
                      ),
                  ]),
                ),
              ],
              if ((ex['caution'] as String?)?.isNotEmpty ?? false) ...[
                const SizedBox(height: 12),
                AppCard(
                  color: AppColors.warnSoft,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.warning_amber_rounded, color: AppColors.warn),
                    const SizedBox(width: 10),
                    Expanded(child: Text('${ex['caution']}', style: const TextStyle(fontSize: 14.5))),
                  ]),
                ),
              ],
              const SizedBox(height: 14),
              _sources(a),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => setState(() { _advice = Api.advise(widget.fieldId, widget.type, refresh: true); }),
                icon: const Icon(Icons.refresh),
                label: Text(L.t('getAgain')),
              ),
            ]);
          },
        ),
      );

  List<Widget> _crop(Map<String, dynamic> r) {
    final level = r['confidence_level'] as String? ?? 'low';
    final alts = (r['alternatives'] as List?)?.cast<Map>() ?? const [];
    final inputs = (r['inputs'] as Map?)?.cast<String, dynamic>() ?? {};
    final pill = switch (level) { 'high' => Pill('High confidence'), 'medium' => Pill.warn('Medium confidence'), _ => Pill.bad('Low confidence') };
    return [
      AppCard(
        child: Row(children: [
          const Icon(Icons.eco, color: AppColors.good, size: 34),
          const SizedBox(width: 12),
          Expanded(child: Text(cap(r['top'] as String?), style: const TextStyle(fontSize: 22, fontFamily: AppFonts.heading, fontWeight: FontWeight.w800))),
          pill,
        ]),
      ),
      if (r['note'] != null) ...[const SizedBox(height: 8), Text('${r['note']}', style: const TextStyle(fontSize: 13.5, color: AppColors.muted))],
      if (alts.isNotEmpty) ...[
        const SizedBox(height: 6),
        SectionTitle(L.t('otherCrops')),
        AppCard(
          child: Column(children: [
            for (final c in alts) _bar(cap(c['crop'] as String?), ((c['probability'] as num?) ?? 0).toDouble(), AppColors.good),
          ]),
        ),
      ],
      const SizedBox(height: 6),
      SectionTitle(L.t('modelInputs'), trailing: '${r['season_filter'] ?? ''}'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in inputs.entries) Pill.neutral('${e.key}: ${e.value}'),
      ]),
      const SizedBox(height: 6),
    ];
  }

  List<Widget> _fertilizer(Map<String, dynamic> r) {
    final products = (r['products'] as List?)?.cast<Map>() ?? const [];
    final splits = (r['urea_splits'] as List?)?.cast<Map>() ?? const [];
    final nut = (r['nutrients_kg_acre'] as Map?)?.cast<String, dynamic>() ?? {};
    final adj = (r['adjustments'] as Map?)?.cast<String, dynamic>() ?? {};
    return [
      SectionTitle(L.t('whatToBuy'), trailing: '${r['area_acres']} acres'),
      for (final p in products) ...[
        AppCard(
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${p['name']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                Text('${p['kg_per_acre']} kg per acre', style: const TextStyle(fontSize: 13.5, color: AppColors.muted)),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('${p['kg_total']} kg', style: const TextStyle(fontSize: 20, fontFamily: AppFonts.heading, fontWeight: FontWeight.w800)),
              Text(
                p['bags_45kg'] != null ? '${p['bags_45kg']} bags of 45 kg' : '${p['bags_50kg']} bags of 50 kg',
                style: const TextStyle(fontSize: 13, color: AppColors.muted),
              ),
            ]),
          ]),
        ),
        const SizedBox(height: 8),
      ],
      if (splits.isNotEmpty) ...[
        SectionTitle(L.t('ureaSplits')),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(children: [
            for (var i = 0; i < splits.length; i++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(backgroundColor: AppColors.turmericSoft, child: Text('${i + 1}', style: const TextStyle(color: AppColors.ink))),
                title: Text('${splits[i]['stage']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                trailing: Text('${splits[i]['kg']} kg', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
          ]),
        ),
      ],
      if (r['zinc_low'] == true) ...[
        const SizedBox(height: 8),
        AppCard(color: AppColors.warnSoft, child: const Text('Soil card shows low zinc. Ask your agriculture officer about zinc sulphate for this crop.')),
      ],
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final k in ['N', 'P2O5', 'K2O']) Pill.neutral('$k ${nut[k]} kg/acre'),
        for (final e in adj.entries) Pill.neutral('${e.key}: ${e.value}'),
      ]),
      if (r['source'] != null) ...[
        const SizedBox(height: 6),
        Text('Dose source: ${r['source']}', style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
      ],
      const SizedBox(height: 6),
    ];
  }

  List<Widget> _irrigation(Map<String, dynamic> r) {
    final days = (r['days'] as List?)?.cast<Map>() ?? const [];
    final maxNeed = days.fold<double>(1, (m, d) => [m, ((d['need_mm'] as num?) ?? 0).toDouble(), ((d['rain_mm'] as num?) ?? 0).toDouble()].reduce((a, b) => a > b ? a : b));
    final soil = r['soil_moisture_3_9cm'] as num?;
    return [
      GridView.count(
        padding: EdgeInsets.zero,
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 2.4,
        children: [
          StatTile('Crop needs today', '${r['crop_water_need_mm_day']} mm'),
          StatTile('Rain chance tomorrow', '${r['rain_prob_tomorrow']}%'),
          StatTile('Rain, next 2 days', '${r['rain_next_2_days_mm']} mm'),
          StatTile('Topsoil moisture', soil == null ? '—' : soil.toStringAsFixed(2)),
        ],
      ),
      if (r['next_watering'] != null) ...[
        const SizedBox(height: 8),
        AppCard(
          color: AppColors.goodSoft,
          child: Row(children: [
            const Icon(Icons.event_outlined, color: AppColors.good),
            const SizedBox(width: 10),
            Text('${L.t('nextWatering')}: ${_niceDate(r['next_watering'] as String)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ]),
        ),
      ],
      const SizedBox(height: 6),
      SectionTitle(L.t('waterNeed')),
      AppCard(
        child: Column(children: [
          for (final d in days)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                SizedBox(width: 64, child: Text(_niceDate(d['date'] as String), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5))),
                Expanded(
                  child: Column(children: [
                    _thinBar(((d['need_mm'] as num?) ?? 0) / maxNeed, AppColors.warn),
                    const SizedBox(height: 3),
                    _thinBar(((d['rain_mm'] as num?) ?? 0) / maxNeed, AppColors.rain),
                  ]),
                ),
                SizedBox(width: 92, child: Text('${d['need_mm']} / ${d['rain_mm'] ?? 0} mm', textAlign: TextAlign.right, style: const TextStyle(fontSize: 13))),
              ]),
            ),
          const SizedBox(height: 4),
          const Row(children: [
            Icon(Icons.square, size: 12, color: AppColors.warn),
            Text(' crop need   ', style: TextStyle(fontSize: 12.5)),
            Icon(Icons.square, size: 12, color: AppColors.rain),
            Text(' rain', style: TextStyle(fontSize: 12.5)),
          ]),
        ]),
      ),
      const SizedBox(height: 6),
    ];
  }

  Widget _bar(String label, double v, Color color) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          SizedBox(width: 100, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(child: _thinBar(v, color, height: 10)),
          SizedBox(width: 48, child: Text('${(v * 100).round()}%', textAlign: TextAlign.right)),
        ]),
      );

  Widget _thinBar(num v, Color color, {double height = 6}) => ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(value: v.clamp(0, 1).toDouble(), minHeight: height, color: color, backgroundColor: const Color(0xFFE4E7DF)),
      );

  Widget _sources(Map<String, dynamic> a) {
    final s = (a['sources'] as Map?)?.cast<String, dynamic>() ?? {};
    final t = DateTime.tryParse('${s['weather_time']}')?.toLocal();
    final parts = [
      if (s['weather'] != null) 'Weather: ${s['weather']}${t == null ? '' : ' at ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}'}',
      s['soil_card'] != null ? 'Soil Health Card of ${s['soil_card']}' : 'No soil card: typical values for this soil type',
      if (a['model_version'] != null) 'Model: ${a['model_version']}',
      if (a['cached'] == true) 'Saved advice from today',
    ];
    return Text('${L.t('source')}: ${parts.join(' · ')}', style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.4));
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String _niceDate(String iso) {
    final d = DateTime.tryParse(iso);
    return d == null ? iso : '${d.day} ${_months[d.month - 1]}';
  }
}
