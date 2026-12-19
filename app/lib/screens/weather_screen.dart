import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../i18n.dart';
import '../models.dart';
import '../services/api.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Material icon for a WMO weather code (Open-Meteo `weather_code`).
IconData weatherIcon(int? code, {bool isDay = true}) {
  if (code == null) return Icons.cloud_outlined;
  if (code == 0) return isDay ? Icons.wb_sunny_outlined : Icons.nightlight_outlined;
  if (code <= 3) return Icons.wb_cloudy_outlined;
  if (code <= 48) return Icons.foggy;
  if (code <= 67 || (code >= 80 && code <= 82)) return Icons.water_drop_outlined;
  if (code >= 95) return Icons.thunderstorm_outlined;
  return Icons.cloud_outlined;
}

/// Short description for a WMO weather code.
String weatherText(int? code) {
  if (code == null) return '';
  if (code == 0) return L.t('wxClear');
  if (code <= 2) return L.t('wxCloudy');
  if (code == 3) return L.t('wxOvercast');
  if (code <= 48) return L.t('wxFog');
  if (code >= 95) return L.t('wxStorm');
  return L.t('wxRain');
}

String _hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

class WeatherScreen extends StatefulWidget {
  final String fieldId;
  const WeatherScreen({super.key, required this.fieldId});

  @override
  State<WeatherScreen> createState() => _WeatherScreenState();
}

class _WeatherScreenState extends State<WeatherScreen> {
  Map<String, dynamic>? _last; // shown while a refresh loads, so the screen never goes blank
  late Future<Map<String, dynamic>> _w = _load();
  Timer? _timer;

  Future<Map<String, dynamic>> _load({bool refresh = false}) async {
    final w = await Api.weather(widget.fieldId, refresh: refresh);
    _last = w;
    return w;
  }

  @override
  void initState() {
    super.initState();
    // Keep it live while the screen is open: the server refreshes every 15 minutes.
    _timer = Timer.periodic(const Duration(minutes: 15), (_) => _refresh(force: false));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh({bool force = true}) async {
    final next = _load(refresh: force);
    setState(() { _w = next; });
    try {
      await next;
    } catch (_) {
      // AsyncView shows the error.
    }
  }

  void _pickField(List<FarmField> fields) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final f in fields)
            ListTile(
              title: Text(f.name),
              subtitle: Text(f.summary),
              trailing: f.id == widget.fieldId ? const Icon(Icons.check, color: AppColors.good) : null,
              onTap: () {
                Navigator.pop(sheet);
                if (f.id != widget.fieldId) context.pushReplacement('/weather/${f.id}');
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final field = Api.cachedField(widget.fieldId);
    final fields = Api.cachedFields ?? const <FarmField>[];
    return Scaffold(
      appBar: AppBar(
        title: const PageTitle('weather'),
        actions: [
          if (field != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  side: const BorderSide(color: AppColors.line),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: () => _pickField(fields),
                icon: const Icon(Icons.place_outlined, size: 18),
                label: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 130),
                  child: Text(field.name, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: AsyncView<Map<String, dynamic>>(
          future: _w,
          initialData: _last,
          onRetry: _refresh,
          builder: _body,
        ),
      ),
    );
  }

  Widget _body(Map<String, dynamic> w) {
    final now = (w['current'] as Map).cast<String, dynamic>();
    final days = (w['forecast'] as List).map((d) => (d as Map).cast<String, dynamic>()).toList();
    final hours = ((w['hourly'] as List?) ?? const [])
        .map((h) => (h as Map).cast<String, dynamic>())
        .toList();
    final fetched = DateTime.tryParse('${w['fetched_at']}')?.toLocal();
    final soil = w['soil_moisture_3_9cm'] as num?;
    final feels = now['feels_c'] as num?;
    final isDay = now['is_day'] != false;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        if (w['stale'] == true) ...[
          const ErrorBox('Weather service unavailable. Showing the last saved forecast.'),
          const SizedBox(height: 10),
        ],
        HeroCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(weatherIcon(now['code'] as int?, isDay: isDay), color: AppColors.turmeric, size: 54),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    '${(now['temp_c'] as num).round()}°C',
                    style: const TextStyle(
                      fontFamily: AppFonts.heading,
                      fontSize: 44,
                      fontWeight: FontWeight.w800,
                      height: 1,
                    ),
                  ),
                  Text(
                    [
                      weatherText(now['code'] as int?),
                      if (feels != null) '${L.t('feels')} ${feels.round()}°C',
                    ].join(' · '),
                    style: const TextStyle(color: AppColors.onSoilMuted, fontSize: 14),
                  ),
                ]),
              ),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              _tile('${days.first['rain_prob'] ?? 0}%', L.t('rainChance')),
              _tile('${now['humidity']}%', L.t('humidity')),
              _tile('${(now['wind_kmh'] as num).round()}', L.t('windKmh')),
              _tile('${days.first['et0_mm'] ?? '–'}', 'ET₀ mm', highlight: true),
            ]),
            if (soil != null) ...[
              const SizedBox(height: 10),
              Text(
                'Topsoil moisture (3–9 cm): ${soil.toStringAsFixed(2)} m³/m³',
                style: const TextStyle(color: AppColors.onSoilMuted, fontSize: 13),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        _Advisory(days: days, windNow: (now['wind_kmh'] as num).toDouble()),
        if (hours.isNotEmpty) ...[
          const SizedBox(height: 6),
          SectionTitle(L.t('next24')),
          SizedBox(
            height: 108,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: hours.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) => _HourChip(hour: hours[i], first: i == 0),
            ),
          ),
        ],
        const SizedBox(height: 6),
        SectionTitle(L.t('next7')),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(children: [
            for (var i = 0; i < days.length; i++) _dayRow(days[i], i == 0),
          ]),
        ),
        const SizedBox(height: 8),
        Text(
          '${L.t('barRain')} · ${L.t('source')}: ${w['source']}'
          '${fetched == null ? '' : ' · ${L.t('updatedAt')} ${_hhmm(fetched)}'}'
          ' · ${L.t('pullToRefresh')}',
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ],
    );
  }

  Widget _tile(String value, String label, {bool highlight = false}) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(color: AppColors.soil2, borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: highlight ? AppColors.turmeric : Colors.white,
              ),
            ),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: AppColors.onSoilMuted),
            ),
          ]),
        ),
      );

  Widget _dayRow(Map<String, dynamic> d, bool today) {
    final date = DateTime.parse(d['date'] as String);
    final prob = (d['rain_prob'] as num?)?.toDouble() ?? 0;
    return SizedBox(
      height: 44,
      child: Row(children: [
        SizedBox(
          width: 56,
          child: Text(
            today ? L.t('today') : L.weekday(date.weekday),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        Icon(weatherIcon(d['code'] as int?), size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: prob / 100,
              minHeight: 8,
              color: AppColors.rain,
              backgroundColor: const Color(0xFFE4E7DF),
            ),
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            '${prob.round()}%',
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 13, color: AppColors.rain, fontWeight: FontWeight.w600),
          ),
        ),
        SizedBox(
          width: 76,
          child: Text(
            '${(d['tmax'] as num?)?.round() ?? '–'}° / ${(d['tmin'] as num?)?.round() ?? '–'}°',
            textAlign: TextAlign.right,
          ),
        ),
      ]),
    );
  }
}

class _HourChip extends StatelessWidget {
  final Map<String, dynamic> hour;
  final bool first;
  const _HourChip({required this.hour, required this.first});

  @override
  Widget build(BuildContext context) {
    final time = '${hour['time']}';
    final h = int.tryParse(time.split(':').first) ?? 12;
    final prob = (hour['rain_prob'] as num?)?.round() ?? 0;
    return Container(
      width: 64,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: first ? AppColors.soil : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: first ? null : Border.all(color: AppColors.line),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            first ? L.t('now') : time,
            style: TextStyle(fontSize: 12, color: first ? AppColors.onSoilMuted : AppColors.muted),
          ),
          Icon(
            weatherIcon(hour['code'] as int?, isDay: h >= 6 && h < 18),
            size: 22,
            color: first ? AppColors.turmeric : AppColors.ink,
          ),
          Text(
            '${(hour['temp'] as num?)?.round() ?? '–'}°',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: first ? Colors.white : AppColors.ink,
            ),
          ),
          Text(
            '$prob%',
            style: const TextStyle(fontSize: 11.5, color: AppColors.rain, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Rain of 60% or more in the next 3 days, and the day spraying can start again.
/// Shared by the weather tip and the Alerts screen.
class RainOutlook {
  final String days; // "Thu–Fri"
  final String percent; // "70–80"
  final String hold; // "Hold pesticide spraying until Sat."
  final String firstDate; // date of the first wet day, for a stable alert id
  const RainOutlook(this.days, this.percent, this.hold, this.firstDate);
}

RainOutlook? rainOutlook(List<Map<String, dynamic>> days) {
  final wet = days.take(3).where((d) => ((d['rain_prob'] as num?) ?? 0) >= 60).toList();
  if (wet.isEmpty) return null;
  String name(Map<String, dynamic> d) =>
      d == days.first ? L.t('today') : L.weekday(DateTime.parse('${d['date']}').weekday);
  final together = days.indexOf(wet.last) - days.indexOf(wet.first) == wet.length - 1;
  final names = wet.length == 1
      ? name(wet.first)
      : together
          ? '${name(wet.first)}–${name(wet.last)}'
          : wet.map(name).join(', ');
  final probs = wet.map((d) => (d['rain_prob'] as num).round()).toList()..sort();
  final p = probs.first == probs.last ? '${probs.first}' : '${probs.first}–${probs.last}';
  final afterWet = days.skip(days.indexOf(wet.last) + 1).where((d) => ((d['rain_prob'] as num?) ?? 0) < 40);
  final hold = afterWet.isEmpty
      ? L.t('tipHoldWeek')
      : L.f('tipHold', {'day': L.weekday(DateTime.parse('${afterWet.first['date']}').weekday)});
  return RainOutlook(names, p, hold, '${wet.first['date']}');
}

/// One plain-language tip from the forecast: rain coming, windy now, or a dry spell.
class _Advisory extends StatelessWidget {
  final List<Map<String, dynamic>> days;
  final double windNow;
  const _Advisory({required this.days, required this.windNow});

  @override
  Widget build(BuildContext context) {
    final rain = rainOutlook(days);

    String text;
    bool warning = true;
    if (rain != null) {
      text = '${L.f('tipRain', {'days': rain.days, 'p': rain.percent})} ${rain.hold}';
    } else if (windNow >= 15) {
      text = L.f('tipWind', {'w': windNow.round()});
    } else {
      text = L.t('tipDry');
      warning = false;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: warning ? AppColors.badSoft : AppColors.goodSoft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(children: [
        Icon(
          warning ? Icons.warning_amber_rounded : Icons.check_circle_outline,
          color: warning ? AppColors.bad : AppColors.good,
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 14, height: 1.35))),
      ]),
    );
  }
}
