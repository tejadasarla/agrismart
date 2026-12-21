import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../i18n.dart';
import '../models.dart';
import '../scheme_rules.dart' show trackedStatuses;
import '../services/api.dart';
import '../services/settings.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/language_picker.dart';

/// Everything the Me screen shows, loaded together.
class _MeData {
  final Map<String, dynamic>? profile;
  final List<FarmField> fields;
  final int schemesTracked;
  final int soilCards;
  const _MeData(this.profile, this.fields, this.schemesTracked, this.soilCards);

  double get acres => fields.fold(0, (a, f) => a + f.areaAcres);

  static Future<_MeData> load() async {
    final r = await Future.wait([
      Api.profile(),
      Api.fields(),
      Api.myScheme().catchError((_) => <String, String>{}),
      Api.latestSoilTests().catchError((_) => <String, SoilTest>{}),
    ]);
    final fields = r[1] as List<FarmField>;
    final cards = r[3] as Map<String, SoilTest>;
    return _MeData(
      r[0] as Map<String, dynamic>?,
      fields,
      (r[2] as Map<String, String>).values.where(trackedStatuses.contains).length,
      fields.where((f) => cards.containsKey(f.id)).length,
    );
  }
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static _MeData? _last; // shown at once next time while it refreshes
  late Future<_MeData> _data = _load();

  Future<_MeData> _load() async => _last = await _MeData.load();

  void _reload() => setState(() { _data = _load(); });

  /// Soil Health Card belongs to a field: open it straight away if there is one field,
  /// otherwise ask which.
  Future<void> _openSoilCard() async {
    List<FarmField> fields;
    try {
      fields = Api.cachedFields ?? await Api.fields();
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
      return;
    }
    if (!mounted) return;
    if (fields.isEmpty) {
      showSnack(context, L.t('needField'));
      return;
    }
    var field = fields.first;
    if (fields.length > 1) {
      final picked = await showModalBottomSheet<FarmField>(
        context: context,
        useRootNavigator: true, // cover the bottom bar
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: SectionTitle(L.t('whichField')),
            ),
            for (final f in fields)
              ListTile(
                title: Text(f.name),
                subtitle: Text(f.summary),
                onTap: () => Navigator.pop(sheet, f),
              ),
          ]),
        ),
      );
      if (picked == null || !mounted) return;
      field = picked;
    }
    await context.push('/soil/${field.id}');
    if (mounted) _reload();
  }

  Future<void> _edit(Map<String, dynamic> p) async {
    final c = {
      for (final k in ['full_name', 'village', 'district', 'state']) k: TextEditingController(text: p[k] as String? ?? ''),
    };
    final labels = {'full_name': L.t('fullName'), 'village': L.t('village'), 'district': L.t('district'), 'state': L.t('state')};
    // Age group only (no birth date): some schemes, like the pension, depend on it.
    String? age = p['age_band'] as String?;
    final ok = await showModalBottomSheet<bool>(
      useRootNavigator: true, // cover the bottom bar
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            20, 0, 20,
            MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom + 20,
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SectionTitle(L.t('myDetails')),
            for (final k in c.keys) ...[
              TextField(controller: c[k], decoration: InputDecoration(labelText: labels[k])),
              const SizedBox(height: 10),
            ],
            Text(L.t('ageGroup'), style: const TextStyle(fontSize: 13, color: AppColors.muted)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final band in const ['18-40', '41-59', '60+'])
                ChoiceChip(
                  label: Text(band),
                  selected: age == band,
                  onSelected: (on) => setSheet(() => age = on ? band : null),
                ),
            ]),
            const SizedBox(height: 14),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(L.t('save'))),
          ]),
        ),
      ),
    );
    if (ok == true) {
      try {
        await sb.from('profiles').update({
          for (final e in c.entries) e.key: e.value.text.trim(),
          'age_band': age,
        }).eq('id', p['id']);
        _reload();
      } catch (e) {
        if (mounted) showSnack(context, e.toString());
      }
    }
  }

  // ---------- small sheets ----------

  Future<void> _sheet(Widget Function(BuildContext sheet) build) => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true, // cover the bottom bar
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: build(sheet),
          ),
        ),
      );

  void _pickLanguage() => _sheet((sheet) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        SectionTitle(L.t('languageRow')),
        LanguageGrid(
          selected: L.lang.value,
          languages: L.languages,
          onChanged: () => Navigator.pop(sheet),
        ),
        const SizedBox(height: 10),
        Text(
          '${L.t('aiTranslated')}: ${L.languages.skip(3).map((l) => l.name).join(', ')}',
          style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
        ),
      ]));

  void _alertSettings() => _sheet((sheet) => ValueListenableBuilder<Set<String>>(
        valueListenable: Settings.mutedAlerts,
        builder: (context, muted, _) => Column(mainAxisSize: MainAxisSize.min, children: [
          SectionTitle(L.t('alertSettings')),
          Text(L.t('alertSettingsNote'), style: const TextStyle(color: AppColors.muted)),
          const SizedBox(height: 4),
          for (final (type, icon, label) in const [
            ('weather', Icons.cloud_outlined, 'tab_weather'),
            ('crop', Icons.eco_outlined, 'tab_crops'),
            ('scheme', Icons.event_note_outlined, 'tab_schemes'),
            ('price', Icons.currency_rupee, 'tab_prices'),
          ])
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(icon),
              title: Text(L.t(label)),
              value: !muted.contains(type),
              onChanged: (on) => Settings.setAlertType(type, on),
            ),
        ]),
      ));

  void _help() => _sheet((sheet) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        SectionTitle(L.t('helpSupport')),
        AppCard(
          onTap: () => launchUrl(Uri.parse('tel:18001801551')),
          child: Row(children: [
            const Icon(Icons.call_outlined, color: AppColors.good),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(L.t('kcc'), style: const TextStyle(fontWeight: FontWeight.w700)),
                const Text('1800-180-1551', style: TextStyle(fontSize: 16, color: AppColors.good, fontWeight: FontWeight.w700)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        for (final tip in ['helpOfficer', 'helpTip1', 'helpTip2', 'helpTip3'])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(
                padding: EdgeInsets.only(top: 3),
                child: Icon(Icons.check_circle_outline, size: 18, color: AppColors.good),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(L.t(tip), style: const TextStyle(height: 1.4))),
            ]),
          ),
      ]));

  void _about() => _sheet((sheet) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        SectionTitle(L.t('aboutData')),
        Text(L.t('aboutText'), style: const TextStyle(fontSize: 14.5, height: 1.45)),
        const SizedBox(height: 10),
        Text(L.t('versionLine'), style: const TextStyle(color: AppColors.muted)),
      ]));

  // ---------- layout ----------

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
        valueListenable: L.lang,
        builder: (context, lang, _) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: lightStatusBar,
          child: Scaffold(
            body: AsyncView<_MeData>(
              future: _data,
              initialData: _last,
              onRetry: _reload,
              builder: (d) => RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView(
                  padding: EdgeInsets.only(bottom: bottomGap(context)),
                  children: [
                    _header(d),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        _menu(d, lang),
                        const SizedBox(height: 14),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(50),
                            foregroundColor: AppColors.bad,
                            side: const BorderSide(color: AppColors.bad, width: 2),
                          ),
                          onPressed: () => sb.auth.signOut(),
                          icon: const Icon(Icons.logout, size: 20),
                          label: Text(L.t('logout')),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          L.t('versionLine'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12, color: AppColors.muted),
                        ),
                      ]),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  Widget _header(_MeData d) {
    final p = d.profile;
    final name = (p?['full_name'] as String? ?? '').trim();
    final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final initials = words.isEmpty
        ? (sb.auth.currentUser?.email ?? '?')[0].toUpperCase()
        : words.take(2).map((w) => w[0].toUpperCase()).join();
    final place = [p?['village'], p?['district'], p?['state']]
        .whereType<String>()
        .where((s) => s.trim().isNotEmpty)
        .join(', ');

    return Container(
      padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 22, 20, 20),
      decoration: const BoxDecoration(
        color: AppColors.soil,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Column(children: [
        Row(children: [
          Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.turmeric, borderRadius: BorderRadius.circular(22)),
            child: Text(
              initials,
              style: const TextStyle(
                fontFamily: AppFonts.heading,
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                name.isEmpty ? L.t('me') : name,
                style: const TextStyle(
                  fontFamily: AppFonts.heading,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  height: 1.15,
                ),
              ),
              Text(sb.auth.currentUser?.email ?? '', style: const TextStyle(fontSize: 13.5, color: AppColors.onSoilMuted)),
              if (place.isNotEmpty)
                Text(place, style: const TextStyle(fontSize: 13.5, color: AppColors.onSoilMuted)),
            ]),
          ),
          if (p != null)
            Material(
              color: AppColors.soil2,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _edit(p),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(Icons.edit_outlined, color: Colors.white, semanticLabel: L.t('myDetails')),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          _stat('${d.fields.length}', L.t('statFields')),
          const SizedBox(width: 8),
          _stat(soilNumber(d.acres), L.t('statAcres')),
          const SizedBox(width: 8),
          _stat('${d.schemesTracked}', L.t('statSchemes'), highlight: true),
        ]),
      ]),
    );
  }

  Widget _stat(String value, String label, {bool highlight = false}) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(color: AppColors.soil2, borderRadius: BorderRadius.circular(14)),
          child: Column(children: [
            Text(
              value,
              style: TextStyle(
                fontFamily: AppFonts.heading,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: highlight ? AppColors.turmeric : Colors.white,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.onSoilMuted),
            ),
          ]),
        ),
      );

  Widget _menu(_MeData d, String lang) {
    final p = d.profile;
    final rows = <Widget>[
      _row(Icons.person_outline, L.t('myDetails'), onTap: p == null ? null : () => _edit(p)),
      _row(Icons.map_outlined, L.t('myFields'), onTap: () => context.go('/fields')),
      _row(
        Icons.science_outlined,
        L.t('soilCards'),
        value: d.fields.isEmpty ? null : L.f('nOfM', {'n': d.soilCards, 'm': d.fields.length}),
        onTap: _openSoilCard,
      ),
      _row(Icons.center_focus_weak, L.t('myScans'), onTap: () => context.push('/scans')),
      _row(Icons.language, L.t('languageRow'), value: L.language(lang).name, onTap: _pickLanguage),
      ValueListenableBuilder<bool>(
        valueListenable: Settings.readAloud,
        builder: (context, on, _) => _row(
          Icons.volume_up_outlined,
          L.t('readAloud'),
          trailing: Switch(value: on, onChanged: Settings.setReadAloud),
          onTap: () => Settings.setReadAloud(!on),
        ),
      ),
      _row(Icons.notifications_none, L.t('alertSettings'), onTap: _alertSettings),
      _row(Icons.help_outline, L.t('helpSupport'), onTap: _help),
      _row(Icons.storage_outlined, L.t('aboutData'), onTap: _about),
    ];
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14, color: Color(0xFFEEF0EA)),
          rows[i],
        ],
      ]),
    );
  }

  Widget _row(IconData icon, String title, {String? value, Widget? trailing, VoidCallback? onTap}) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 52,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(children: [
                Icon(icon, size: 22, color: AppColors.ink),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                if (value != null) ...[
                  Text(value, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                  const SizedBox(width: 4),
                ],
                trailing ?? const Icon(Icons.chevron_right, size: 20, color: AppColors.muted),
              ]),
            ),
          ),
        ),
      );
}
