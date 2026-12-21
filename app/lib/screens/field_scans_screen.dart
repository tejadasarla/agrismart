import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../i18n.dart';
import '../models.dart';
import '../services/api.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'scan_result_screen.dart';

// Lighter colours for the dots and icons on the dark card.
const _onSoilHealthy = Color(0xFF7BC68F);
const _onSoilSick = Color(0xFFE48A6F);
const _onSoilUnclear = Color(0xFF6B7A70);

/// Translation key for a trend, e.g. 'trendBetter'.
String trendKey(ScanTrend trend) => switch (trend) {
      ScanTrend.healthy => 'trendHealthy',
      ScanTrend.better => 'trendBetter',
      ScanTrend.worse => 'trendWorse',
      ScanTrend.newProblem => 'trendNew',
      ScanTrend.changed => 'trendChanged',
      ScanTrend.same => 'trendSame',
      ScanTrend.first => 'trendFirst',
    };

/// Leaf check history, newest first, with swipe-to-delete.
/// For one field it also shows whether the leaves are getting better (did a spray
/// work, is a disease spreading). Without a field it lists all of the farmer's checks.
class FieldScansScreen extends StatefulWidget {
  final String? fieldId;
  const FieldScansScreen({super.key, this.fieldId});

  @override
  State<FieldScansScreen> createState() => _FieldScansScreenState();
}

class _FieldScansScreenState extends State<FieldScansScreen> {
  late Future<List<LeafScan>> _scans = _load();
  final _gone = <String>{}; // swiped away, hidden until the list reloads
  bool _deletingAll = false;

  @override
  void initState() {
    super.initState();
    Api.scansChanged.addListener(_reload);
  }

  @override
  void dispose() {
    Api.scansChanged.removeListener(_reload);
    super.dispose();
  }

  Future<List<LeafScan>> _load() {
    final id = widget.fieldId;
    return id == null ? Api.scans(limit: 100) : Api.fieldScans(id);
  }

  void _reload() {
    setState(() {
      _scans = _load();
    });
  }

  Future<void> _refresh() async {
    _reload();
    try {
      await _scans;
    } catch (_) {
      // AsyncView shows the error with a retry button.
    }
  }

  // The Scan tab, with this field already chosen.
  void _checkLeaf() {
    final id = widget.fieldId;
    context.go(id == null ? '/scan' : '/scan?field=$id');
  }

  /// Used by swipe-to-delete: true only when the check is really gone.
  Future<bool> _deleteOne(String id) async {
    if (!await confirmDeleteChecks(context, 1)) return false;
    try {
      await Api.deleteScan(id);
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
      return false;
    }
    if (mounted) showSnack(context, L.t('checkDeleted'));
    return true;
  }

  Future<void> _deleteAll(int count) async {
    final id = widget.fieldId;
    if (!await confirmDeleteChecks(context, count, allFields: id == null) || !mounted) return;
    setState(() {
      _deletingAll = true;
    });
    try {
      final n = id == null ? await Api.deleteAllScans() : await Api.deleteFieldScans(id);
      if (mounted) showSnack(context, L.f('checksDeleted', {'n': n}));
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _deletingAll = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: PageTitle(widget.fieldId == null ? 'myScans' : 'scanHistory')),
        body: RefreshIndicator(
          onRefresh: _refresh,
          child: AsyncView<List<LeafScan>>(
            future: _scans,
            onRetry: _reload,
            builder: _list,
          ),
        ),
      );

  Widget _list(List<LeafScan> all) {
    final scans = all.where((s) => !_gone.contains(s.id)).toList();
    final fieldId = widget.fieldId;
    final fieldName = fieldId == null ? null : Api.cachedField(fieldId)?.name;
    final latest = scans.isEmpty ? null : scans.first;
    final lastDate = latest?.createdAt;
    final days = lastDate == null ? 0 : DateTime.now().difference(lastDate).inDays;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(), // pull to refresh even when short
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: [
        if (latest == null)
          _Empty(fieldName: fieldName, messageKey: fieldId == null ? 'noScans' : 'noFieldScans')
        else if (fieldId != null)
          _TrendCard(fieldName: fieldName, scans: scans), // a trend across fields means nothing
        // Still sick and not checked for a week: remind them to check the treatment.
        if (fieldId != null && latest != null && !latest.isHealthy && !latest.isUnclear && days >= 7) ...[
          const SizedBox(height: 10),
          AppCard(
            color: AppColors.warnSoft,
            child: Row(children: [
              const Icon(Icons.schedule, color: AppColors.warn),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  L.f('checkAgainHint', {'n': days}),
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ]),
          ),
        ],
        if (fieldId != null || latest == null) const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: _checkLeaf,
          icon: const Icon(Icons.center_focus_weak),
          label: Text(L.both('checkLeaf')),
        ),
        if (scans.isNotEmpty) ...[
          const SizedBox(height: 20),
          SectionTitle(L.t('pastScans'), trailing: '${scans.length}'),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              L.t('swipeToDelete'),
              style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
            ),
          ),
          for (final s in scans) _swipeToDelete(s),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _deletingAll ? null : () => _deleteAll(scans.length),
            child: _deletingAll
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(
                    L.t('deleteAllChecks'),
                    style: const TextStyle(color: AppColors.bad, fontWeight: FontWeight.w700),
                  ),
          ),
        ],
      ],
    );
  }

  Widget _swipeToDelete(LeafScan scan) {
    final id = scan.id;
    final tile = _ScanTile(scan: scan, showField: widget.fieldId == null);
    if (id == null) return tile;
    return Dismissible(
      key: ValueKey(id),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => _deleteOne(id),
      onDismissed: (_) {
        setState(() {
          _gone.add(id);
        });
      },
      background: Container(
        margin: const EdgeInsets.only(bottom: 8), // same gap as the tiles
        padding: const EdgeInsets.only(right: 20),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: AppColors.badSoft,
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Icon(Icons.delete_outline, color: AppColors.bad),
      ),
      child: tile,
    );
  }
}

class _Empty extends StatelessWidget {
  final String? fieldName;
  final String messageKey;
  const _Empty({required this.fieldName, required this.messageKey});

  @override
  Widget build(BuildContext context) {
    final name = fieldName;
    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Column(children: [
        const Icon(Icons.eco_outlined, size: 40, color: AppColors.muted),
        const SizedBox(height: 8),
        if (name != null)
          Text(
            name,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
        const SizedBox(height: 4),
        Text(
          L.t(messageKey),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14.5, height: 1.35, color: AppColors.muted),
        ),
      ]),
    );
  }
}

/// Dark card: how the leaves changed, and a strip of the last 12 checks.
class _TrendCard extends StatelessWidget {
  final String? fieldName;
  final List<LeafScan> scans; // newest first, not empty
  const _TrendCard({required this.fieldName, required this.scans});

  static String _describe(LeafScan s) {
    final severity = severityText(s.severity);
    return severity.isEmpty || s.isHealthy ? s.diseaseName : '${s.diseaseName} ($severity)';
  }

  @override
  Widget build(BuildContext context) {
    final trend = scanTrend(scans);
    final (icon, color) = switch (trend) {
      ScanTrend.healthy => (Icons.check_circle_outline, _onSoilHealthy),
      ScanTrend.better => (Icons.trending_up, _onSoilHealthy),
      ScanTrend.worse || ScanTrend.newProblem => (Icons.warning_amber_rounded, _onSoilSick),
      ScanTrend.changed => (Icons.swap_horiz, AppColors.turmeric),
      ScanTrend.same => (Icons.remove_circle_outline, AppColors.turmeric),
      ScanTrend.first => (Icons.schedule, AppColors.onSoilMuted),
    };

    final clear = scans.where((s) => !s.isUnclear).toList();
    final String change;
    final String note;
    if (clear.length >= 2) {
      change = '${_describe(clear[1])}  →  ${_describe(clear[0])}';
      note = L.f('comparedWith', {'date': dayMonth(clear[1].createdAt)});
    } else {
      change = clear.isEmpty ? scans.first.diseaseName : _describe(clear.first);
      note = L.t('trendOne');
    }

    final oldest = dayMonth(scans.last.createdAt);
    final count = scans.length == 1
        ? L.f('oneCheck', {'date': oldest})
        : L.f('checksSince', {'n': scans.length, 'date': oldest});
    final recent = scans.take(12).toList().reversed.toList(); // oldest on the left
    final name = fieldName;

    return HeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                L.t('leafHealth'),
                style: const TextStyle(
                  color: AppColors.turmeric,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
            ),
            if (name != null)
              Text(name, style: const TextStyle(fontSize: 13, color: AppColors.onSoilMuted)),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                L.t(trendKey(trend)),
                style: const TextStyle(
                  fontSize: 26,
                  fontFamily: AppFonts.heading,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                ),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Text(change, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          Text(note, style: const TextStyle(fontSize: 13, color: AppColors.onSoilMuted)),
          const SizedBox(height: 16),
          Row(children: [
            for (var i = 0; i < recent.length; i++) ...[
              if (i > 0) Expanded(child: Container(height: 2, color: const Color(0x33FFFFFF))),
              _Dot(scan: recent[i], newest: i == recent.length - 1),
            ],
          ]),
          if (recent.length > 1) ...[
            const SizedBox(height: 4),
            Row(children: [
              Text(L.t('older'), style: const TextStyle(fontSize: 12, color: AppColors.onSoilMuted)),
              const Spacer(),
              Text(L.t('newer'), style: const TextStyle(fontSize: 12, color: AppColors.onSoilMuted)),
            ]),
          ],
          const SizedBox(height: 10),
          Wrap(spacing: 12, runSpacing: 4, children: [
            _legend(_onSoilHealthy, L.t('dotHealthy')),
            _legend(AppColors.turmeric, L.t('sev_mild')),
            _legend(_onSoilSick, L.t('dotSick')),
            _legend(_onSoilUnclear, L.t('dotUnclear')),
          ]),
          const SizedBox(height: 8),
          Text(count, style: const TextStyle(fontSize: 12.5, color: AppColors.onSoilMuted)),
        ],
      ),
    );
  }

  Widget _legend(Color color, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(text, style: const TextStyle(fontSize: 12, color: AppColors.onSoilMuted)),
      ]);
}

class _Dot extends StatelessWidget {
  final LeafScan scan;
  final bool newest;
  const _Dot({required this.scan, required this.newest});

  @override
  Widget build(BuildContext context) {
    final Color color;
    if (scan.isUnclear) {
      color = _onSoilUnclear;
    } else if (scan.isHealthy) {
      color = _onSoilHealthy;
    } else if (scan.severity == 'mild') {
      color = AppColors.turmeric;
    } else {
      color = _onSoilSick;
    }
    final size = newest ? 18.0 : 14.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: newest ? Border.all(color: Colors.white, width: 2) : null,
      ),
    );
  }
}

class _ScanTile extends StatelessWidget {
  final LeafScan scan;
  final bool showField; // in the all-checks list, say which crop and field
  const _ScanTile({required this.scan, required this.showField});

  String get _cropAndField {
    final id = scan.fieldId;
    final field = id == null ? L.t('noField') : Api.cachedField(id)?.name;
    return [cap(scan.crop), if (field != null) field].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final severity = scan.isHealthy ? '' : severityText(scan.severity);
    final photos = scan.imagePaths.length;
    final details = [
      shortDate(scan.createdAt),
      if (severity.isNotEmpty) severity,
      if (photos > 1) '$photos ${L.t('photosCount')}',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.all(10),
        onTap: () => context.push('/scan-result', extra: ScanResultArgs(scan)),
        child: Row(children: [
          _Thumb(path: scan.imagePaths.isEmpty ? null : scan.imagePaths.first),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  scan.diseaseName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                if (showField)
                  Text(
                    _cropAndField,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: AppColors.ink),
                  ),
                Text(details, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          statusPill(scan.status),
        ]),
      ),
    );
  }
}

/// First photo of a check. The bucket is private, so it loads through a signed link.
class _Thumb extends StatefulWidget {
  final String? path;
  const _Thumb({required this.path});

  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  static const _size = 56.0;
  // Asked for once, not on every rebuild.
  late final Future<String>? _url = widget.path == null ? null : Api.leafPhotoUrl(widget.path!);

  @override
  Widget build(BuildContext context) {
    final blank = Container(
      width: _size,
      height: _size,
      color: const Color(0xFFE4E7DF),
      child: const Icon(Icons.eco_outlined, color: AppColors.muted),
    );
    final url = _url;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: url == null
          ? blank
          : FutureBuilder<String>(
              future: url,
              builder: (_, snap) => snap.hasData
                  ? Image.network(
                      snap.data!,
                      width: _size,
                      height: _size,
                      fit: BoxFit.cover,
                      cacheWidth: 168, // 3x the box, enough for sharp phones
                      errorBuilder: (_, __, ___) => blank,
                    )
                  : blank,
            ),
    );
  }
}
