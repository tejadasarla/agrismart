import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../i18n.dart';
import '../models.dart';
import '../services/alerts.dart';
import '../services/api.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'weather_screen.dart' show weatherIcon, weatherText;

class _HomeData {
  final Map<String, dynamic>? profile;
  final List<FarmField> fields;
  final Map<String, dynamic>? deadline; // next scheme deadline, if any
  _HomeData(this.profile, this.fields, this.deadline);
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<_HomeData> _data = _load();
  _HomeData? _last; // last good load, shown straight away on refresh
  int _version = 0;

  Future<_HomeData> _load() async {
    // Run the requests together; the scheme dates are optional and must not hold up the screen.
    Future<List<Map<String, dynamic>>?> optional(Future<List<Map<String, dynamic>>> f) =>
        f.timeout(const Duration(seconds: 8)).then<List<Map<String, dynamic>>?>((v) => v).catchError((_) => null);
    final profileF = Api.profile();
    final fieldsF = Api.fields();
    final schemesF = optional(Api.schemes());
    final eventsF = optional(Api.schemeEvents());
    try {
      final profile = await profileF.timeout(const Duration(seconds: 15));
      final fields = await fieldsF.timeout(const Duration(seconds: 15));
      final schemes = await schemesF;
      final events = await eventsF;
      final deadline = (schemes == null || events == null)
          ? null
          : _nextDeadline(profile?['state'] as String?, schemes, events);
      return _last = _HomeData(profile, fields, deadline);
    } on TimeoutException {
      throw ApiException('Slow connection. Pull down to try again.');
    }
  }

  // Next deadline for a central scheme or one from the user's state.
  Map<String, dynamic>? _nextDeadline(
    String? state,
    List<Map<String, dynamic>> schemes,
    List<Map<String, dynamic>> events,
  ) {
    final today = DateTime.now();
    final wanted = (state ?? '').toLowerCase();
    for (final e in events) {
      if (e['type'] != 'deadline') continue;
      final date = DateTime.tryParse('${e['event_date']}');
      if (date == null || date.isBefore(DateTime(today.year, today.month, today.day))) continue;
      final scheme = schemes.where((s) => s['id'] == e['scheme_id']).firstOrNull;
      if (scheme == null) continue;
      final st = (scheme['state'] as String?)?.toLowerCase();
      if (st == null || st == wanted) return {...e, 'date': date};
    }
    return null;
  }

  void _reload() => setState(() {
        _version++;
        _data = _load();
      });

  // While reloading, show the last data with the up-to-date field list from memory.
  _HomeData? get _quick {
    final last = _last;
    if (last == null) return null;
    return _HomeData(last.profile, Api.cachedFields ?? last.fields, last.deadline);
  }

  @override
  void initState() {
    super.initState();
    Api.fieldsChanged.addListener(_reload);
    Api.homeRefresh.addListener(_reload);
    Alerts.refreshQuietly(); // for the dot on the bell
  }

  @override
  void dispose() {
    Api.fieldsChanged.removeListener(_reload);
    Api.homeRefresh.removeListener(_reload);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: L.lang,
      builder: (context, _, __) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: lightStatusBar,
        child: Scaffold(
          body: RefreshIndicator(
            onRefresh: () async => _reload(),
            child: AsyncView<_HomeData>(
              key: ValueKey(_version),
              future: _data,
              initialData: _quick,
              onRetry: _reload,
              builder: _body,
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(_HomeData d) {
    final field = d.fields.isEmpty ? null : d.fields.first;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _Header(profile: d.profile, field: field),
        Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, bottomGap(context)),
          child: field == null ? _noFields() : _today(field, d.deadline),
        ),
      ],
    );
  }

  Widget _noFields() => AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              L.t('noFields'),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => context.push('/draw'),
              icon: const Icon(Icons.add_location_alt_outlined),
              label: Text(L.t('drawField')),
            ),
          ],
        ),
      );

  Widget _today(FarmField f, Map<String, dynamic>? deadline) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(
                L.t('todayOnFarm'),
                style: const TextStyle(
                  fontFamily: AppFonts.heading,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(
              L.alt('todayOnFarm'),
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _IrrigationCard(key: ValueKey('irr-${f.id}'), field: f),
        if (deadline != null) ...[
          const SizedBox(height: 10),
          _DeadlineCard(event: deadline),
        ],
        const SizedBox(height: 10),
        const _AskBar(),
        const SizedBox(height: 12),
        GridView.count(
          padding: EdgeInsets.zero,
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.1,
          children: [
            _Tile(Icons.eco_outlined, AppColors.good, L.t('cropAdvice'),
                () => context.push('/advice/${f.id}/crop')),
            _Tile(Icons.inventory_2_outlined, AppColors.warn, L.t('fertilizer'),
                () => context.push('/advice/${f.id}/fertilizer')),
            _Tile(Icons.water_drop_outlined, AppColors.rain, L.t('irrigation'),
                () => context.push('/advice/${f.id}/irrigation')),
            _Tile(Icons.insights_outlined, AppColors.warn, L.t('yieldEstimate'),
                () => context.push('/yield/${f.id}')),
            _Tile(Icons.currency_rupee, AppColors.good, L.t('mandiPrices'),
                () => context.push('/market')),
            _Tile(Icons.cloud_outlined, AppColors.rain, L.t('sevenDay'),
                () => context.push('/weather/${f.id}')),
          ],
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  final Map<String, dynamic>? profile;
  final FarmField? field;
  const _Header({required this.profile, required this.field});

  String get _greeting {
    final h = DateTime.now().hour;
    final key = h < 12 ? 'greetMorning' : (h < 17 ? 'greetAfternoon' : 'greetEvening');
    return 'नमस्ते · ${L.t(key)}';
  }

  @override
  Widget build(BuildContext context) {
    final name = (profile?['full_name'] as String?)?.split(' ').first ?? '';
    final place = [profile?['district'], profile?['state']]
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .join(', ');

    return Container(
      padding: EdgeInsets.fromLTRB(20, MediaQuery.of(context).padding.top + 18, 20, 18),
      decoration: const BoxDecoration(
        color: AppColors.soil,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _greeting,
                      style: const TextStyle(
                        color: AppColors.turmeric,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontFamily: AppFonts.heading,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                    if (place.isNotEmpty)
                      Row(children: [
                        const Icon(Icons.place_outlined, size: 15, color: AppColors.onSoilMuted),
                        const SizedBox(width: 4),
                        Text(place, style: const TextStyle(color: AppColors.onSoilMuted, fontSize: 13)),
                      ]),
                  ],
                ),
              ),
              // Alerts; the dot shows while any are unread.
              Material(
                color: AppColors.soil2,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () async {
                    await context.push('/alerts');
                    Alerts.refreshQuietly();
                  },
                  child: SizedBox(
                    width: 46,
                    height: 46,
                    child: Stack(children: [
                      Center(
                        child: Icon(
                          Icons.notifications_none,
                          color: Colors.white,
                          semanticLabel: L.t('alerts'),
                        ),
                      ),
                      ValueListenableBuilder<int>(
                        valueListenable: Alerts.unread,
                        builder: (context, count, _) => count == 0
                            ? const SizedBox.shrink()
                            : Positioned(
                                top: 10,
                                right: 11,
                                child: Container(
                                  width: 9,
                                  height: 9,
                                  decoration: BoxDecoration(
                                    color: AppColors.turmeric,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: AppColors.soil2, width: 2),
                                  ),
                                ),
                              ),
                      ),
                    ]),
                  ),
                ),
              ),
            ],
          ),
          if (field != null) ...[
            const SizedBox(height: 14),
            _WeatherStrip(key: ValueKey('wx-${field!.id}'), field: field!),
          ],
        ],
      ),
    );
  }
}

class _WeatherStrip extends StatefulWidget {
  final FarmField field;
  const _WeatherStrip({super.key, required this.field});

  @override
  State<_WeatherStrip> createState() => _WeatherStripState();
}

class _WeatherStripState extends State<_WeatherStrip> {
  late final Future<Map<String, dynamic>> _weather = Api.weather(widget.field.id);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _weather,
      builder: (context, snap) {
        final w = snap.data;
        final now = (w?['current'] as Map?)?.cast<String, dynamic>();
        final today = (w?['forecast'] as List?)?.cast<Map>().firstOrNull;

        return InkWell(
          onTap: () => context.push('/weather/${widget.field.id}'),
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.soil2,
              borderRadius: BorderRadius.circular(20),
            ),
            child: now == null
                ? Text(
                    snap.hasError ? snap.error.toString() : '…',
                    style: const TextStyle(color: AppColors.onSoilMuted),
                  )
                : Row(children: [
                    Icon(weatherIcon(now['code'] as int?), color: AppColors.turmeric, size: 38),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${(now['temp_c'] as num).round()}°C',
                          style: const TextStyle(
                            color: Colors.white,
                            fontFamily: AppFonts.heading,
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            height: 1,
                          ),
                        ),
                        Text(
                          weatherText(now['code'] as int?),
                          style: const TextStyle(color: AppColors.onSoilMuted, fontSize: 13),
                        ),
                      ],
                    ),
                    const Spacer(),
                    _mini('${today?['rain_prob'] ?? '–'}%', L.t('wxRain')),
                    _mini('${now['humidity']}%', 'Humid'),
                    _mini('${(now['wind_kmh'] as num).round()}', 'km/h'),
                  ]),
          ),
        );
      },
    );
  }

  Widget _mini(String value, String label) => Padding(
        padding: const EdgeInsets.only(left: 12),
        child: Column(children: [
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
          Text(label, style: const TextStyle(color: AppColors.onSoilMuted, fontSize: 11.5)),
        ]),
      );
}

class _IrrigationCard extends StatefulWidget {
  final FarmField field;
  const _IrrigationCard({super.key, required this.field});

  @override
  State<_IrrigationCard> createState() => _IrrigationCardState();
}

class _IrrigationCardState extends State<_IrrigationCard> {
  late Future<Map<String, dynamic>> _advice = Api.advise(widget.field.id, 'irrigation');
  String _lang = L.lang.value;

  @override
  Widget build(BuildContext context) {
    // reload when the language changes
    if (_lang != L.lang.value) {
      _lang = L.lang.value;
      _advice = Api.advise(widget.field.id, 'irrigation');
    }

    return FutureBuilder<Map<String, dynamic>>(
      future: _advice,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const AppCard(child: LinearProgressIndicator());
        }
        if (snap.hasError) return ErrorBox(snap.error.toString());

        final ex = (snap.data!['explanation'] as Map?)?.cast<String, dynamic>() ?? {};
        final skip = (snap.data!['result'] as Map?)?['decision'] == 'skip';
        final route = '/advice/${widget.field.id}/irrigation';

        return AppCard(
          onTap: () => context.push(route),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: skip ? AppColors.goodSoft : AppColors.turmericSoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  skip ? Icons.water_drop_outlined : Icons.water_drop,
                  color: skip ? AppColors.good : AppColors.warn,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${ex['title'] ?? ''}',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.25),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${ex['summary'] ?? ''}',
                      style: const TextStyle(fontSize: 14, height: 1.4, color: Color(0xFF3D4A42)),
                    ),
                    const SizedBox(height: 6),
                    Row(children: [
                      skip ? Pill(L.t('skipToday')) : Pill.warn(L.t('waterToday')),
                      const SizedBox(width: 8),
                      Text(
                        L.t('whyQ'),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ]),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DeadlineCard extends StatelessWidget {
  final Map<String, dynamic> event;
  const _DeadlineCard({required this.event});

  @override
  Widget build(BuildContext context) {
    final date = event['date'] as DateTime;
    final now = DateTime.now();
    final days = date.difference(DateTime(now.year, now.month, now.day)).inDays;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

    return Material(
      color: AppColors.turmericSoft,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => context.go('/schemes'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            const Icon(Icons.event_outlined, color: AppColors.warn),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                    text: '${event['title']}\n',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(
                    text: '${L.t('enrolBy')} ${date.day} ${months[date.month - 1]} · '
                        '$days ${L.t('daysLeft')}',
                  ),
                ]),
                style: const TextStyle(fontSize: 14, height: 1.35),
              ),
            ),
            const Icon(Icons.chevron_right),
          ]),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;
  const _Tile(this.icon, this.color, this.label, this.onTap);

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.all(12),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const Spacer(),
            Text(
              label,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, height: 1.2),
            ),
          ],
        ),
      );
}

class _AskBar extends StatelessWidget {
  const _AskBar();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.ink, width: 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => context.push('/ask'),
        child: SizedBox(
          height: 56,
          child: Row(children: [
            const SizedBox(width: 16),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${L.t('askBar')} '),
                  TextSpan(
                    text: L.alt('askAnything'),
                    style: const TextStyle(color: Color(0xFF7A847E)),
                  ),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, color: AppColors.muted),
              ),
            ),
            Container(
              width: 44,
              height: 44,
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(
                color: AppColors.turmeric,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.auto_awesome, color: AppColors.ink),
            ),
          ]),
        ),
      ),
    );
  }
}
