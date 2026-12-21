import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../i18n.dart';
import '../models.dart';
import '../services/api.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/field_form.dart';
import '../widgets/field_thumb.dart';
import 'field_scans_screen.dart' show trendKey;
import 'scan_result_screen.dart' show dayMonth;
import 'soil_card_screen.dart' show monthYear, toneColors;

class FieldDetailsScreen extends StatefulWidget {
  final String id;
  const FieldDetailsScreen({super.key, required this.id});
  @override
  State<FieldDetailsScreen> createState() => _FieldDetailsScreenState();
}

class _FieldDetailsScreenState extends State<FieldDetailsScreen> {
  late Future<FarmField> _field = Api.field(widget.id);
  late Future<SoilTest?> _soil = Api.latestSoilTest(widget.id);
  late Future<List<LeafScan>> _scans = Api.fieldScans(widget.id);
  bool _deleting = false;
  void _reload() => setState(() { _field = Api.field(widget.id); });

  @override
  void initState() {
    super.initState();
    Api.scansChanged.addListener(_reloadScans);
  }

  @override
  void dispose() {
    Api.scansChanged.removeListener(_reloadScans);
    super.dispose();
  }

  void _reloadScans() => setState(() { _scans = Api.fieldScans(widget.id); });

  Future<void> _openSoilCard() async {
    final saved = await context.push<bool>('/soil/${widget.id}');
    if (saved == true && mounted) setState(() { _soil = Api.latestSoilTest(widget.id); });
  }

  Future<void> _edit(FarmField f) async {
    final d = await showFieldForm(context, initial: f);
    if (d == null) return;
    try {
      await Api.updateField(f.id, d);
      _reload();
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
    }
  }

  Future<void> _delete(FarmField f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${L.t('delete')}?'),
        content: Text('${f.name} and its advice history will be removed. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete', style: TextStyle(color: AppColors.bad))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _deleting = true);
    try {
      await Api.deleteField(f.id);
    } catch (e) {
      if (mounted) {
        setState(() => _deleting = false);
        showSnack(context, e.toString());
      }
      return;
    }
    if (!mounted) return;
    showSnack(context, '${f.name} deleted');
    context.canPop() ? context.pop() : context.go('/fields');
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<FarmField>(
        future: _field,
        initialData: Api.cachedField(widget.id),
        builder: (context, snap) => Scaffold(
          appBar: AppBar(title: PageTitle('fieldDetails', title: snap.data?.name), actions: [
            if (snap.data != null)
              IconButton(onPressed: () => _edit(snap.data!), icon: const Icon(Icons.edit_outlined), tooltip: 'Edit field'),
          ]),
          body: AsyncView<FarmField>(
            future: _field,
            initialData: Api.cachedField(widget.id),
            onRetry: _reload,
            builder: _details,
          ),
        ),
      );

  Widget _details(FarmField f) => ListView(padding: EdgeInsets.fromLTRB(20, 4, 20, bottomGap(context)), children: [
        Stack(children: [
          FieldMapThumb(points: f.boundary, height: 190, radius: 22),
          // Reshape the field: drag its corners on the map.
          Positioned(
            right: 10,
            bottom: 10,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                backgroundColor: Colors.white,
                foregroundColor: AppColors.ink,
              ),
              onPressed: () async {
                final changed = await context.push<bool>('/draw?edit=${f.id}');
                if (changed == true && mounted) _reload();
              },
              icon: const Icon(Icons.edit_location_alt_outlined, size: 20),
              label: Text(L.t('editBoundary')),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        GridView.count(
          // A grid inside a list must not add the screen's safe-area padding
          // (with the floating bottom bar that left a big empty gap).
          padding: EdgeInsets.zero,
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.6,
          children: [
            StatTile(L.t('area'), '${f.areaAcres.toStringAsFixed(2)} acres'),
            StatTile(L.t('crop'), '${cap(f.crop)} ${f.season == null ? '' : '(${cap(f.season)})'}'),
            StatTile(L.t('soil'), cap(f.soilType)),
            StatTile(L.t('water'), cap(f.waterSource)),
            StatTile(L.t('perimeter'), f.perimeterKm == null ? '—' : '${f.perimeterKm!.toStringAsFixed(2)} km'),
            StatTile('Location', '${f.lat.toStringAsFixed(3)}, ${f.lng.toStringAsFixed(3)}'),
          ],
        ),
        const SizedBox(height: 12),
        FutureBuilder<SoilTest?>(
          future: _soil,
          builder: (context, snap) => _SoilSummary(
            test: snap.data,
            loading: snap.connectionState != ConnectionState.done,
            onTap: _openSoilCard,
          ),
        ),
        const SizedBox(height: 10),
        FutureBuilder<List<LeafScan>>(
          future: _scans,
          builder: (context, snap) => _ScanSummary(
            scans: snap.connectionState == ConnectionState.done ? snap.data ?? const [] : null,
            onTap: () => context.push('/scans/${f.id}'),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(onPressed: () => context.push('/advice/${f.id}/crop'), icon: const Icon(Icons.eco_outlined), label: Text(L.t('cropAdvice'))),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => context.push('/advice/${f.id}/fertilizer'), child: Text(L.t('fertilizer')))),
          const SizedBox(width: 10),
          Expanded(child: OutlinedButton(onPressed: () => context.push('/advice/${f.id}/irrigation'), child: Text(L.t('irrigation')))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => context.push('/yield/${f.id}'),
              icon: const Icon(Icons.insights_outlined),
              label: Text(L.t('yieldEstimate')),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => context.push('/weather/${f.id}'),
              icon: const Icon(Icons.cloud_outlined),
              label: Text(L.t('weather')),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        // Which crops can share this field at the same time (intercropping).
        OutlinedButton.icon(
          onPressed: () => context.push('/intercrop/${f.id}'),
          icon: const Icon(Icons.grass),
          label: Text(L.t('intercropTitle')),
        ),
        const SizedBox(height: 10),
        // Sentinel-2 greenness map: which part of the field is weaker.
        OutlinedButton.icon(
          onPressed: () => context.push('/health/${f.id}'),
          icon: const Icon(Icons.satellite_alt_outlined),
          label: Text(L.t('cropHealth')),
        ),
        const SizedBox(height: 16),
        TextButton(
          onPressed: _deleting ? null : () => _delete(f),
          child: _deleting
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(L.t('delete'), style: const TextStyle(color: AppColors.bad, fontWeight: FontWeight.w700)),
        ),
      ]);
}

/// Dark card from the design: card date, renewal and the key ratings, or a prompt to add one.
class _SoilSummary extends StatelessWidget {
  final SoilTest? test;
  final bool loading;
  final VoidCallback onTap;
  const _SoilSummary({required this.test, required this.loading, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = test;
    final String subtitle;
    if (loading) {
      subtitle = '…';
    } else if (t == null) {
      subtitle = L.t('noSoilCard');
    } else if (t.testDate != null) {
      final renew = DateTime(t.testDate!.year + 3, t.testDate!.month);
      subtitle = '${cap(L.t('tested'))} ${monthYear(t.testDate!)} · ${L.t('renewBy')} ${monthYear(renew)}';
    } else {
      subtitle = '${L.t('savedCard')} · ${monthYear(t.createdAt)}';
    }

    // N, P, K and pH always; then any other value that is low.
    final pills = <Widget>[];
    if (t != null) {
      for (final p in soilParams) {
        final v = t.values[p.key];
        if (v == null) continue;
        final r = p.rate(v);
        if (p.key == 'ph') {
          pills.add(_pill('pH ${soilNumber(v)}', AppColors.soil2, Colors.white));
        } else if (const ['n', 'p', 'k'].contains(p.key) || r.code == 'low') {
          final (bg, fg) = toneColors(r.tone);
          pills.add(_pill('${p.short} ${L.t('rate_${r.code}')}', bg, fg));
        }
      }
    }

    return Material(
      color: AppColors.soil,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: loading ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.science_outlined, color: AppColors.turmeric),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    L.t('soilCard'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                  Text(subtitle, style: const TextStyle(fontSize: 12.5, color: AppColors.onSoilMuted)),
                ]),
              ),
              const SizedBox(width: 8),
              Text(
                t == null ? L.t('add') : L.t('view'),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.turmeric),
              ),
            ]),
            if (pills.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: pills),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _pill(String text, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: fg)),
      );
}

/// Newest leaf check for this field and the trend; opens the full history.
class _ScanSummary extends StatelessWidget {
  final List<LeafScan>? scans; // null while loading
  final VoidCallback onTap;
  const _ScanSummary({required this.scans, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final list = scans;
    final latest = list == null || list.isEmpty ? null : list.first;
    final sick = latest != null && !latest.isHealthy && !latest.isUnclear;
    final trend = list == null ? ScanTrend.first : scanTrend(list);
    final trendColor = switch (trend) {
      ScanTrend.healthy || ScanTrend.better => AppColors.good,
      ScanTrend.worse || ScanTrend.newProblem => AppColors.bad,
      _ => AppColors.warn,
    };

    final String subtitle;
    if (list == null) {
      subtitle = '…';
    } else if (latest == null) {
      subtitle = L.t('noScans');
    } else {
      subtitle = '${latest.diseaseName} · ${dayMonth(latest.createdAt)}';
    }

    return AppCard(
      onTap: onTap,
      child: Row(children: [
        Icon(
          sick ? Icons.coronavirus_outlined : Icons.eco_outlined,
          color: sick ? AppColors.warn : AppColors.good,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L.t('scanHistory'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
            ),
            if (trend != ScanTrend.first)
              Text(
                L.t(trendKey(trend)),
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: trendColor),
              ),
          ]),
        ),
        const SizedBox(width: 8),
        Text(
          L.t('view'),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.good),
        ),
      ]),
    );
  }
}
