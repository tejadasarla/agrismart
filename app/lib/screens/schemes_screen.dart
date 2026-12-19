import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../i18n.dart';
import '../models.dart';
import '../scheme_rules.dart';
import '../services/api.dart';
import '../theme.dart';
import '../widgets/common.dart';

class SchemesData {
  final Map<String, dynamic>? profile;
  final List<Map<String, dynamic>> schemes; // only central + the farmer's state
  final Map<String, String> mine;
  final List<Map<String, dynamic>> events;
  final List<FarmField> fields;
  SchemesData(this.profile, this.schemes, this.mine, this.events, this.fields);

  /// Last loaded copy, so the list and the details page show at once while refreshing.
  static SchemesData? last;

  String statusOf(String id) => mine[id] ?? 'not_checked';

  /// Next date for a scheme that is still ahead (or opened in the last month).
  Map<String, dynamic>? nextEvent(String id) {
    final today = DateTime.now().subtract(const Duration(days: 1));
    for (final e in events) {
      if (e['scheme_id'] == id && DateTime.parse(e['event_date'] as String).isAfter(today)) return e;
    }
    return null;
  }

  static Future<SchemesData> load() async {
    final r = await Future.wait([Api.profile(), Api.schemes(), Api.myScheme(), Api.schemeEvents(), Api.fields()]);
    final profile = r[0] as Map<String, dynamic>?;
    final state = (profile?['state'] as String? ?? '').trim().toLowerCase();
    final schemes = (r[1] as List<Map<String, dynamic>>).where((s) {
      final st = (s['state'] as String?)?.toLowerCase();
      return st == null || st == state;
    }).toList();
    return last = SchemesData(
      profile,
      schemes,
      r[2] as Map<String, String>,
      r[3] as List<Map<String, dynamic>>,
      r[4] as List<FarmField>,
    );
  }
}

int daysUntil(String date) {
  final now = DateTime.now();
  return DateTime.parse(date).difference(DateTime(now.year, now.month, now.day)).inDays;
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String dayMonth(String date) {
  final d = DateTime.parse(date);
  return '${d.day} ${_months[d.month - 1]}';
}

/// Pill for a tracker status.
Widget schemeStatusPill(String status) => switch (status) {
      'not_eligible' || 'rejected' => Pill.bad(statusLabel(status)),
      'applied' => Pill.warn(statusLabel(status)),
      'not_checked' => Pill.neutral(statusLabel(status)),
      _ => Pill(statusLabel(status)),
    };

/// Three views of the same schemes: For you (not tracked yet, best matches first),
/// My schemes (the tracker) and All.
class SchemesScreen extends StatefulWidget {
  const SchemesScreen({super.key});
  @override
  State<SchemesScreen> createState() => _SchemesScreenState();
}

class _SchemesScreenState extends State<SchemesScreen> {
  late Future<SchemesData> _data = SchemesData.load();
  String _tab = 'forYou';

  void _reload() => setState(() { _data = SchemesData.load(); });

  Future<void> _open(Map<String, dynamic> s) async {
    await context.push('/scheme/${s['id']}');
    if (mounted) _reload();
  }

  Future<void> _setStatus(Map<String, dynamic> s, String status) async {
    try {
      await Api.setSchemeStatus(s['id'] as String, status);
      if (mounted) showSnack(context, '${s['name']}: ${statusLabel(status)}');
      _reload();
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<SchemesData>(
        future: _data,
        initialData: SchemesData.last,
        builder: (context, snap) {
          final d = snap.data;
          final state = (d?.profile?['state'] as String? ?? '').trim();
          return Scaffold(
            appBar: AppBar(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(L.t('govSchemes')),
                  Text(
                    [L.alt(_tab == 'mine' ? 'mySchemes' : 'govSchemes'), if (state.isNotEmpty) state].join(' · '),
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
            body: RefreshIndicator(
              onRefresh: () async => _reload(),
              child: AsyncView<SchemesData>(
                future: _data,
                initialData: SchemesData.last,
                onRetry: _reload,
                builder: _body,
              ),
            ),
          );
        },
      );

  Widget _body(SchemesData d) {
    final tracked = d.schemes.where((s) => trackedStatuses.contains(d.statusOf(s['id'] as String))).toList();
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(20, 4, 20, bottomGap(context)),
      children: [
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: 'forYou', label: Text(L.t('forYou'))),
            ButtonSegment(value: 'mine', label: Text('${L.t('mySchemes')} ${tracked.length}')),
            ButtonSegment(value: 'all', label: Text('${L.t('tab_all')} (${d.schemes.length})')),
          ],
          selected: {_tab},
          onSelectionChanged: (s) => setState(() => _tab = s.first),
        ),
        const SizedBox(height: 12),
        ...switch (_tab) {
          'mine' => _mine(d, tracked),
          'all' => _all(d),
          _ => _forYou(d),
        },
      ],
    );
  }

  // ---------- For you ----------

  List<Widget> _forYou(SchemesData d) {
    final ids = d.schemes.map((s) => s['id']).toSet();
    final now = DateTime.now();
    final thisMonth = d.events.where((e) {
      final date = DateTime.parse(e['event_date'] as String);
      return ids.contains(e['scheme_id']) && date.year == now.year && date.month == now.month;
    }).toList();

    final open = d.schemes.where((s) => !trackedStatuses.contains(d.statusOf(s['id'] as String))).toList();
    final hints = {for (final s in open) s['id']: eligibilityHint(s, d.fields, d.profile)};
    open.sort((a, b) => (hints[b['id']]!.likely ? 1 : 0) - (hints[a['id']]!.likely ? 1 : 0));

    return [
      if (thisMonth.isNotEmpty) ...[
        AppCard(
          color: AppColors.turmericSoft,
          child: Row(children: [
            const Icon(Icons.event_outlined, color: AppColors.warn),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${L.f('datesThisMonth', {'n': thisMonth.length})} · '
                '${thisMonth.map((e) => '${e['title']}'.split(RegExp(r'[:(]')).first.trim()).join(', ')}',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 10),
      ],
      if ((d.profile?['state'] as String? ?? '').trim().isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(L.t('addStateHint'), style: const TextStyle(color: AppColors.muted)),
        ),
      if (open.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(L.t('allTracked'), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
        ),
      for (final s in open) ...[
        _ForYouCard(
          scheme: s,
          hint: hints[s['id']]!,
          event: d.nextEvent(s['id'] as String),
          onTap: () => _open(s),
          onTrack: () => _setStatus(s, 'likely_eligible'),
        ),
        const SizedBox(height: 10),
      ],
      Text(L.t('likelyNote'), style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
    ];
  }

  // ---------- My schemes (tracker) ----------

  List<Widget> _mine(SchemesData d, List<Map<String, dynamic>> tracked) {
    return [
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(children: [
          for (var i = 0; i < trackerSteps.length; i++) ...[
            if (i > 0) const Icon(Icons.arrow_forward, size: 14, color: AppColors.muted),
            Expanded(
              child: Text(
                L.t('step_${trackerSteps[i]}'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ]),
      ),
      const SizedBox(height: 10),
      if (tracked.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(L.t('noTracked'), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
        ),
      for (final s in tracked) ...[
        _TrackerCard(
          scheme: s,
          status: d.statusOf(s['id'] as String),
          event: d.nextEvent(s['id'] as String),
          onTap: () => _open(s),
          onNext: (next) => _setStatus(s, next),
        ),
        const SizedBox(height: 10),
      ],
    ];
  }

  // ---------- All ----------

  List<Widget> _all(SchemesData d) => [
        for (final s in d.schemes) ...[
          AppCard(
            onTap: () => _open(s),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(_name(s), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700))),
                schemeStatusPill(d.statusOf(s['id'] as String)),
              ]),
              if (s['benefit'] != null) ...[
                const SizedBox(height: 4),
                Text('${s['benefit']}', style: const TextStyle(fontSize: 14, color: Color(0xFF3D4A42))),
              ],
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                Pill.neutral(cap(s['category'] as String?)),
                Pill.neutral(s['state'] == null ? L.t('central') : '${s['state']}'),
                if (s['status'] == 'verify') Pill.warn(L.t('checkDetails')),
              ]),
            ]),
          ),
          const SizedBox(height: 10),
        ],
      ];
}

String _name(Map<String, dynamic> s) =>
    L.lang.value == 'hi' && s['name_hi'] != null ? s['name_hi'] as String : s['name'] as String;

class _ForYouCard extends StatelessWidget {
  final Map<String, dynamic> scheme;
  final ({bool likely, String reason}) hint;
  final Map<String, dynamic>? event;
  final VoidCallback onTap;
  final VoidCallback onTrack;
  const _ForYouCard({
    required this.scheme,
    required this.hint,
    required this.event,
    required this.onTap,
    required this.onTrack,
  });

  @override
  Widget build(BuildContext context) {
    final e = event;
    final deadline = e != null && e['type'] == 'deadline' ? L.f('applyBy', {'date': dayMonth(e['event_date'] as String)}) : null;
    return AppCard(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_name(scheme), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
        if (scheme['benefit'] != null) ...[
          const SizedBox(height: 2),
          Text('${scheme['benefit']}', style: const TextStyle(fontSize: 13.5, color: Color(0xFF3D4A42))),
        ],
        const SizedBox(height: 8),
        Row(children: [
          if (hint.likely) ...[Pill(L.t('likely')), const SizedBox(width: 8)],
          Expanded(
            child: Text(
              deadline ?? hint.reason,
              style: TextStyle(
                fontSize: 13,
                fontWeight: deadline != null ? FontWeight.w700 : FontWeight.w500,
                color: deadline != null ? AppColors.warn : AppColors.muted,
              ),
            ),
          ),
          TextButton(onPressed: onTrack, child: Text(L.t('track'))),
        ]),
      ]),
    );
  }
}

class _TrackerCard extends StatelessWidget {
  final Map<String, dynamic> scheme;
  final String status;
  final Map<String, dynamic>? event;
  final VoidCallback onTap;
  final ValueChanged<String> onNext;
  const _TrackerCard({
    required this.scheme,
    required this.status,
    required this.event,
    required this.onTap,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final step = trackerSteps.indexOf(status); // -1 for rejected
    final next = step >= 0 && step < trackerSteps.length - 1 ? trackerSteps[step + 1] : null;
    final e = event;
    String line;
    if (e != null) {
      final days = daysUntil(e['event_date'] as String);
      line = e['type'] == 'deadline'
          ? L.f('applyByLeft', {'date': dayMonth(e['event_date'] as String), 'n': days})
          : '${e['title']}';
    } else {
      line = '${scheme['benefit'] ?? scheme['summary'] ?? ''}';
    }

    return AppCard(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(_name(scheme), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700))),
          schemeStatusPill(status),
        ]),
        const SizedBox(height: 8),
        // Progress through Eligible → Applied → Enrolled → Paid
        Row(children: [
          for (var i = 0; i < trackerSteps.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: Container(
                height: 5,
                decoration: BoxDecoration(
                  color: i <= step ? AppColors.good : AppColors.line,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text(line, style: const TextStyle(fontSize: 13, color: AppColors.muted))),
          if (next != null)
            TextButton(
              onPressed: () => onNext(next),
              child: Text(L.f('markAs', {'status': L.t('step_$next')})),
            ),
        ]),
      ]),
    );
  }
}
