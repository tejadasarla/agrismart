import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../i18n.dart';
import '../mandi.dart';
import '../models.dart';
import '../screens/weather_screen.dart' show rainOutlook;
import 'api.dart';
import 'settings.dart';

/// One line on the Alerts screen.
class AppAlert {
  final String id; // stable, so "read" survives a refresh
  final String type; // weather | crop | soil | scheme | price
  final String title;
  final String body;
  final DateTime time;
  final String? link; // app route to open
  final String? notificationId; // row in the notifications table, if it came from the server
  const AppAlert({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.time,
    this.link,
    this.notificationId,
  });
}

/// Builds alerts from data the app already has (forecast, scheme dates, mandi prices,
/// leaf checks, soil cards) plus anything the server put in the notifications table.
/// Which ones were read is kept on the phone.
class Alerts {
  static const _readKey = 'alerts_read';
  static final unread = ValueNotifier<int>(0);
  static List<AppAlert> last = const [];

  static const _commodity = {
    'rice': 'paddy',
    'maize': 'maize',
    'cotton': 'cotton',
    'groundnut': 'groundnut',
    'chickpea': 'bengal gram',
    'pigeonpeas': 'arhar',
    'mungbean': 'green gram',
    'blackgram': 'black gram',
  };

  static Future<Set<String>> readIds() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_readKey) ?? const []).toSet();
  }

  static Future<void> markRead(Iterable<AppAlert> alerts) async {
    final prefs = await SharedPreferences.getInstance();
    final ids = prefs.getStringList(_readKey) ?? <String>[];
    for (final a in alerts) {
      if (!ids.contains(a.id)) ids.add(a.id);
    }
    // Keep the list short; old ids no longer show up anyway.
    await prefs.setStringList(_readKey, ids.length > 300 ? ids.sublist(ids.length - 300) : ids);
    final server = [for (final a in alerts) if (a.notificationId != null) a.notificationId!];
    try {
      await Api.markNotificationsRead(server);
    } catch (_) {
      // Read on the phone anyway.
    }
    await _countUnread();
  }

  static Future<void> _countUnread() async {
    final read = await readIds();
    unread.value = last.where((a) => !read.contains(a.id)).length;
  }

  /// For the Home bell: refresh quietly, never throw.
  static Future<void> refreshQuietly() async {
    try {
      await load();
    } catch (_) {}
  }

  static Future<List<AppAlert>> load() async {
    final fields = Api.cachedFields ?? await Api.fields();
    // Each source is optional: one failing should not hide the others.
    Future<T?> optional<T>(Future<T> f) => f.then<T?>((v) => v).catchError((_) => null);

    final results = await Future.wait<Object?>([
      Future.wait([for (final f in fields.take(3)) optional(Api.weather(f.id))]),
      optional(Api.schemeEvents()),
      optional(Api.schemes()),
      optional(Api.myScheme()),
      optional(Api.marketPrices()),
      optional(Api.scans()),
      optional(Api.latestSoilTests()),
      optional(Api.notifications()),
    ]);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final alerts = <AppAlert>[
      ..._weather(fields, (results[0] as List).cast<Map<String, dynamic>?>(), now),
      ..._schemes(
        results[1] as List<Map<String, dynamic>>? ?? const [],
        results[2] as List<Map<String, dynamic>>? ?? const [],
        results[3] as Map<String, String>? ?? const {},
        today,
      ),
      ..._prices(results[4] as List<Map<String, dynamic>>? ?? const [], fields),
      ..._scans(results[5] as List<LeafScan>? ?? const [], now),
      ..._soil(fields, results[6] as Map<String, SoilTest>? ?? const {}, today),
      ..._server(results[7] as List<Map<String, dynamic>>? ?? const []),
    ]
        // Not in the future, and not a type switched off in Me → Alert settings
        // (soil alerts follow the Crops switch).
        .where((a) => !a.time.isAfter(now))
        .where((a) => !Settings.mutedAlerts.value.contains(a.type == 'soil' ? 'crop' : a.type))
        .toList()
      ..sort((a, b) => b.time.compareTo(a.time));

    // Server alerts already marked read count as read here too.
    final serverRead = [
      for (final r in results[7] as List<Map<String, dynamic>>? ?? const [])
        if (r['is_read'] == true) 'db-${r['id']}',
    ];
    if (serverRead.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      final ids = {...prefs.getStringList(_readKey) ?? <String>[], ...serverRead}.toList();
      await prefs.setStringList(_readKey, ids);
    }

    last = alerts;
    await _countUnread();
    return alerts;
  }

  // ---------- sources ----------

  static Iterable<AppAlert> _weather(List<FarmField> fields, List<Map<String, dynamic>?> forecasts, DateTime now) sync* {
    for (var i = 0; i < forecasts.length; i++) {
      final w = forecasts[i];
      if (w == null) continue;
      final f = fields[i];
      final days = (w['forecast'] as List).map((d) => (d as Map).cast<String, dynamic>()).toList();
      final fetched = DateTime.tryParse('${w['fetched_at']}')?.toLocal() ?? now;
      final named = fields.length > 1 ? ' · ${f.name}' : '';

      final rain = rainOutlook(days);
      if (rain != null) {
        yield AppAlert(
          id: 'rain-${f.id}-${rain.firstDate}',
          type: 'weather',
          title: L.f('alertRain', {'days': rain.days, 'p': rain.percent}) + named,
          body: rain.hold,
          time: fetched,
          link: '/weather/${f.id}',
        );
      }
      for (final d in days.take(3)) {
        final tmax = (d['tmax'] as num?)?.toDouble() ?? 0;
        if (tmax >= 40) {
          final day = L.weekday(DateTime.parse('${d['date']}').weekday);
          yield AppAlert(
            id: 'heat-${f.id}-${d['date']}',
            type: 'weather',
            title: L.f('alertHeat', {'day': day, 't': tmax.round()}) + named,
            body: L.t('alertHeatBody'),
            time: fetched,
            link: '/weather/${f.id}',
          );
          break;
        }
      }
    }
  }

  static Iterable<AppAlert> _schemes(
    List<Map<String, dynamic>> events,
    List<Map<String, dynamic>> schemes,
    Map<String, String> mine,
    DateTime today,
  ) sync* {
    final byId = {for (final s in schemes) s['id'] as String: s};
    for (final e in events) {
      final schemeId = e['scheme_id'] as String;
      final scheme = byId[schemeId];
      final status = mine[schemeId];
      final name = scheme == null
          ? schemeId.toUpperCase()
          : ((scheme['name'] as String).length <= 16 ? scheme['name'] as String : schemeId.toUpperCase());
      final date = DateTime.parse(e['event_date'] as String);
      final daysLeft = date.difference(today).inDays;
      final title = '${e['title']}';

      if (e['type'] == 'deadline') {
        // Already handled, or not for this farmer.
        if (const {'enrolled', 'received', 'not_eligible'}.contains(status)) continue;
        if (daysLeft < 0 || daysLeft > 45) continue;
        // Remind at 45, 30, 14, 7, 3, 1 and 0 days, not every day.
        final step = [0, 1, 3, 7, 14, 30, 45].firstWhere((s) => daysLeft <= s);
        yield AppAlert(
          id: 'event-${e['id']}-$step',
          type: 'scheme',
          title: daysLeft == 0 ? L.f('alertLastDay', {'name': name}) : L.f('alertDaysLeft', {'name': name, 'n': daysLeft}),
          body: title,
          time: today.add(const Duration(hours: 8)),
          link: '/scheme/$schemeId',
        );
      } else if (daysLeft <= 0 && daysLeft >= -30) {
        // Instalment or renewal window that has opened.
        final parts = title.split(':');
        yield AppAlert(
          id: 'event-${e['id']}',
          type: 'scheme',
          title: parts.first.trim(),
          body: parts.length > 1 ? cap(parts.sublist(1).join(':').trim()) : name,
          time: date.add(const Duration(hours: 8)),
          link: '/scheme/$schemeId',
        );
      }
    }
  }

  static Iterable<AppAlert> _prices(List<Map<String, dynamic>> rows, List<FarmField> fields) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      groups.putIfAbsent('${r['commodity']}|${r['market']}', () => []).add(r);
    }
    // Only the crops this farmer grows, if any of them has prices.
    final mine = {for (final f in fields) if (_commodity[f.crop] != null) _commodity[f.crop]!};
    final relevant = groups.keys.where((k) => mine.any((c) => k.toLowerCase().startsWith(c))).toSet();

    final moves = <(int, AppAlert)>[];
    for (final entry in groups.entries) {
      if (relevant.isNotEmpty && !relevant.contains(entry.key)) continue;
      final list = entry.value..sort((a, b) => '${b['arrival_date']}'.compareTo('${a['arrival_date']}'));
      if (list.length < 2) continue;
      final now = (list[0]['modal_price'] as num).round();
      final before = (list[1]['modal_price'] as num).round();
      final change = now - before;
      if (change.abs() < 20) continue;
      moves.add((
        change.abs(),
        AppAlert(
          id: 'price-${entry.key}-${list[0]['arrival_date']}',
          type: 'price',
          title: L.f(change > 0 ? 'alertPriceUp' : 'alertPriceDown', {
            'crop': mandiName('${list[0]['commodity']}'),
            'n': change.abs(),
            'market': list[0]['market'],
          }),
          body: L.f('alertPriceNow', {'p': now}),
          time: DateTime.parse('${list[0]['arrival_date']}').add(const Duration(hours: 7, minutes: 30)),
          link: '/market',
        ),
      ));
    }
    // Live prices cover every market in the state: keep the three biggest moves.
    moves.sort((a, b) => b.$1.compareTo(a.$1));
    return moves.take(3).map((m) => m.$2);
  }

  static Iterable<AppAlert> _scans(List<LeafScan> scans, DateTime now) sync* {
    final seenCrops = <String>{};
    for (final s in scans) {
      final at = s.createdAt;
      if (at == null || s.id == null || now.difference(at).inDays > 30) continue;
      final crop = cap(s.crop);
      if (s.status == 'reviewed') {
        yield AppAlert(
          id: 'scan-reviewed-${s.id}',
          type: 'crop',
          title: L.t('alertReviewed'),
          body: '$crop: ${s.expertNote ?? L.t('alertReviewedBody')}',
          time: at,
          link: '/scan',
        );
      }
      // Newest check of each crop only: if it found a problem, check again after a week.
      if (!seenCrops.add(s.crop)) continue;
      if (!s.isHealthy) {
        yield AppAlert(
          id: 'scan-again-${s.id}',
          type: 'crop',
          title: L.f('alertScanAgain', {'crop': crop}),
          body: L.f('alertScanAgainBody', {'what': s.diseaseName}),
          time: at.add(const Duration(days: 7)),
          link: '/scan',
        );
      }
    }
  }

  static Iterable<AppAlert> _soil(List<FarmField> fields, Map<String, SoilTest> cards, DateTime today) sync* {
    for (final f in fields) {
      final card = cards[f.id];
      if (card == null) {
        yield AppAlert(
          id: 'soil-missing-${f.id}',
          type: 'soil',
          title: L.f('alertNoSoil', {'field': f.name}),
          body: L.t('alertNoSoilBody'),
          time: today.subtract(const Duration(hours: 15)), // shows under "Earlier"
          link: '/soil/${f.id}',
        );
      } else if (card.testDate != null) {
        final renew = DateTime(card.testDate!.year + 3, card.testDate!.month, card.testDate!.day);
        final left = renew.difference(today).inDays;
        if (left <= 90) {
          yield AppAlert(
            id: 'soil-renew-${f.id}-${renew.year}',
            type: 'soil',
            title: L.f('alertRenewSoil', {'field': f.name}),
            body: L.t('alertNoSoilBody'),
            time: today.add(const Duration(hours: 8)),
            link: '/soil/${f.id}',
          );
        }
      }
    }
  }

  static Iterable<AppAlert> _server(List<Map<String, dynamic>> rows) sync* {
    for (final r in rows) {
      yield AppAlert(
        id: 'db-${r['id']}',
        type: '${r['type']}',
        title: '${r['title']}',
        body: '${r['body'] ?? ''}',
        time: DateTime.parse('${r['created_at']}').toLocal(),
        link: r['link'] as String?,
        notificationId: '${r['id']}',
      );
    }
  }
}
