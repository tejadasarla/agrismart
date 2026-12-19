import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../i18n.dart';
import '../models.dart';
import '../scheme_rules.dart';
import '../services/api.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'schemes_screen.dart' show SchemesData, dayMonth, daysUntil, schemeStatusPill;

/// One scheme in full: benefit, a rough eligibility check against the farmer's own
/// fields, papers to keep ready, the next date, the farmer's status and the official link.
class SchemeDetailScreen extends StatefulWidget {
  final String id;
  const SchemeDetailScreen({super.key, required this.id});

  @override
  State<SchemeDetailScreen> createState() => _SchemeDetailScreenState();
}

class _SchemeDetailScreenState extends State<SchemeDetailScreen> {
  late Future<SchemesData> _data = SchemesData.load();

  void _reload() => setState(() { _data = SchemesData.load(); });

  Future<void> _updateStatus(Map<String, dynamic> scheme, String current) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: SectionTitle(L.t('myStatus')),
          ),
          for (final s in const [
            'not_checked',
            'likely_eligible',
            'applied',
            'enrolled',
            'received',
            'not_eligible',
            'rejected',
          ])
            ListTile(
              leading: Icon(
                s == current ? Icons.radio_button_checked : Icons.radio_button_off,
                color: s == current ? AppColors.good : AppColors.muted,
              ),
              title: Text(statusLabel(s)),
              onTap: () => Navigator.pop(sheet, s),
            ),
        ]),
      ),
    );
    if (picked == null || picked == current) return;
    try {
      await Api.setSchemeStatus(scheme['id'] as String, picked);
      if (mounted) showSnack(context, statusLabel(picked));
      _reload();
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
    }
  }

  void _launch(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.chevron_left),
          onPressed: () => context.canPop() ? context.pop() : context.go('/schemes'),
        ),
      ),
      body: AsyncView<SchemesData>(
        future: _data,
        initialData: SchemesData.last, // opens instantly from the list's copy
        onRetry: _reload,
        builder: (d) {
          final scheme = d.schemes.cast<Map<String, dynamic>?>().firstWhere(
                (s) => s!['id'] == widget.id,
                orElse: () => null,
              );
          if (scheme == null) {
            return ListView(padding: const EdgeInsets.all(20), children: [ErrorBox(L.t('schemeMissing'))]);
          }
          return _body(d, scheme);
        },
      ),
    );
  }

  Widget _body(SchemesData d, Map<String, dynamic> s) {
    final status = d.statusOf(s['id'] as String);
    final event = d.nextEvent(s['id'] as String);
    final days = event == null ? null : daysUntil(event['event_date'] as String);
    final checks = eligibility(s, d.fields, d.profile);
    final url = s['official_url'] as String?;
    final host = url == null ? null : Uri.tryParse(url)?.host.replaceFirst('www.', '');

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        Row(children: [
          Pill.neutral(
            '${s['state'] == null ? L.t('centralScheme') : L.f('stateScheme', {'state': s['state']})}'
            ' · ${cap(s['category'] as String?)}',
          ),
          const Spacer(),
          if (event != null && event['type'] == 'deadline' && days != null && days >= 0)
            Pill.warn(L.f('nDaysLeft', {'n': days})),
        ]),
        const SizedBox(height: 10),
        Text(
          '${s['name']}',
          style: const TextStyle(fontFamily: AppFonts.heading, fontSize: 26, fontWeight: FontWeight.w800, height: 1.15),
        ),
        if (s['name_hi'] != null)
          Text(
            '${s['name_hi']}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFF3D4A42)),
          ),
        const SizedBox(height: 12),
        HeroCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L.t('benefit'), style: const TextStyle(color: AppColors.onSoilMuted, fontSize: 13)),
            const SizedBox(height: 4),
            Text(
              '${s['benefit'] ?? s['summary']}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.3, color: Colors.white),
            ),
            if (s['benefit'] != null) ...[
              const SizedBox(height: 6),
              Text('${s['summary']}', style: const TextStyle(fontSize: 14, color: AppColors.onSoilMuted, height: 1.35)),
            ],
          ]),
        ),
        SectionTitle(L.t('areYouEligible')),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final c in checks) _checkRow(c),
            if (s['eligibility'] != null)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(Icons.help_outline, size: 20, color: AppColors.warn),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text('${s['eligibility']}', style: const TextStyle(fontSize: 14.5, height: 1.35))),
                if (url != null)
                  TextButton(onPressed: () => _launch(url), child: Text(L.t('checkLink'))),
              ]),
          ]),
        ),
        SectionTitle(L.t('keepReady')),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final doc in documentsFor(s['category'] as String?))
            Chip(
              avatar: const Icon(Icons.description_outlined, size: 18),
              label: Text(doc),
              backgroundColor: Colors.white,
              side: const BorderSide(color: AppColors.line),
            ),
        ]),
        const SizedBox(height: 4),
        Text(L.t('docsNote'), style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
        if (event != null) ...[
          const SizedBox(height: 12),
          AppCard(
            color: AppColors.warnSoft,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.event_outlined, color: AppColors.warn),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${event['title']} · ${dayMonth(event['event_date'] as String)}',
                  style: const TextStyle(fontSize: 14, height: 1.35),
                ),
              ),
            ]),
          ),
        ],
        if (s['status'] == 'verify') ...[
          const SizedBox(height: 10),
          Text(L.t('verifyNote'), style: const TextStyle(color: AppColors.warn, fontWeight: FontWeight.w600)),
        ],
        SectionTitle(L.t('myStatus')),
        AppCard(
          child: Row(children: [
            schemeStatusPill(status),
            const Spacer(),
            // The theme makes buttons full width; inside a Row it needs a real size.
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () => _updateStatus(s, status),
              child: Text(L.t('updateStatus')),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        if (url != null)
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
            onPressed: () => _launch(url),
            icon: const Icon(Icons.open_in_new),
            label: Text(L.f('applyOn', {'site': host ?? url})),
          ),
        if (s['status_url'] != null && s['status_url'] != url)
          TextButton(
            onPressed: () => _launch(s['status_url'] as String),
            child: Text(L.t('checkAppStatus')),
          ),
        const SizedBox(height: 10),
        Text(
          L.f('checkedOn', {'date': '${s['last_checked'] ?? '—'}', 'source': '${s['source'] ?? '—'}'}),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
        ),
      ],
    );
  }

  Widget _checkRow(EligibilityItem c) {
    final (IconData icon, Color color) = switch (c.state) {
      Check.yes => (Icons.check_circle, AppColors.good),
      Check.no => (Icons.cancel, AppColors.bad),
      Check.unknown => (Icons.help_outline, AppColors.warn),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 20, color: color)),
        const SizedBox(width: 10),
        Expanded(child: Text(c.text, style: const TextStyle(fontSize: 14.5, height: 1.35))),
      ]),
    );
  }
}
