import 'i18n.dart';

/// Agmarknet commodity names start like these; the value is the app's crop key
/// (the one used for crop_* text and for the farmer's fields).
const _cropPrefixes = {
  'paddy': 'rice',
  'maize': 'maize',
  'cotton': 'cotton',
  'groundnut': 'groundnut',
  'arhar': 'redgram',
  'green gram': 'greengram',
  'black gram': 'blackgram',
  'bengal gram': 'chickpea',
  'dry chillies': 'chilli',
  'turmeric': 'turmeric',
  'jowar': 'jowar',
  'soyabean': 'soybean',
  'sunflower': 'sunflower',
  'castor': 'castor',
  'mustard': 'mustard',
};

String? mandiCrop(String commodity) {
  final c = commodity.toLowerCase();
  for (final e in _cropPrefixes.entries) {
    if (c.startsWith(e.key)) return e.value;
  }
  return null;
}

/// "Paddy(Dhan)(Common)" → "Paddy" in English, "వరి" in Telugu.
String mandiName(String commodity) {
  final crop = mandiCrop(commodity);
  if (crop != null && L.lang.value != 'en') {
    final name = L.t('crop_$crop');
    if (name != 'crop_$crop') return name;
  }
  final i = commodity.indexOf('(');
  final short = (i > 0 ? commodity.substring(0, i) : commodity).trim();
  return short.isEmpty ? commodity : short;
}

class MandiPoint {
  final DateTime date;
  final double modal;
  final double? min, max;
  MandiPoint(this.date, this.modal, this.min, this.max);
}

/// One crop at one market, oldest price first.
class MandiSeries {
  final String commodity, market, variety;
  final String? district, crop;
  final bool sample;
  final List<MandiPoint> points;
  MandiSeries(this.commodity, this.market, this.variety, this.district, this.sample, this.points)
      : crop = mandiCrop(commodity);

  MandiPoint get latest => points.last;
  MandiPoint? get previous => points.length > 1 ? points[points.length - 2] : null;
}

class MandiData {
  final List<MandiSeries> series;
  final String? district;
  final DateTime? updatedAt;
  MandiData(this.series, this.district, this.updatedAt);

  bool get live => series.any((s) => !s.sample);

  /// Rows from market_prices (newest first or not) → one series per crop and market.
  /// When a market reports several varieties of a crop, the one with the newest and
  /// most prices is kept, so markets compare like with like.
  factory MandiData.fromRows(List<Map<String, dynamic>> rows, {String? district, DateTime? updatedAt}) {
    final byVariety = <String, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      byVariety.putIfAbsent('${r['commodity']}|${r['market']}|${r['variety'] ?? ''}', () => []).add(r);
    }

    final best = <String, List<Map<String, dynamic>>>{};
    for (final list in byVariety.values) {
      list.sort((a, b) => '${a['arrival_date']}'.compareTo('${b['arrival_date']}'));
      final key = '${list.first['commodity']}|${list.first['market']}';
      final current = best[key];
      final newer = current == null ||
          '${list.last['arrival_date']}'.compareTo('${current.last['arrival_date']}') > 0 ||
          ('${list.last['arrival_date']}' == '${current.last['arrival_date']}' && list.length > current.length);
      if (newer) best[key] = list;
    }

    final series = <MandiSeries>[];
    for (final list in best.values) {
      // Several grades can share a day; keep one price per day, the last 8 days with prices.
      final perDay = <String, Map<String, dynamic>>{};
      for (final r in list) {
        perDay['${r['arrival_date']}'.substring(0, 10)] = r;
      }
      final days = perDay.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
      final points = [
        for (final d in days.skip(days.length > 8 ? days.length - 8 : 0))
          MandiPoint(
            DateTime.parse(d.key),
            (d.value['modal_price'] as num).toDouble(),
            (d.value['min_price'] as num?)?.toDouble(),
            (d.value['max_price'] as num?)?.toDouble(),
          ),
      ];
      final first = list.first;
      series.add(MandiSeries(
        '${first['commodity']}',
        '${first['market']}',
        '${first['variety'] ?? ''}',
        first['district'] as String?,
        list.any((r) => r['source'] == 'SAMPLE'),
        points,
      ));
    }
    series.sort((a, b) => '${a.commodity}|${a.market}'.compareTo('${b.commodity}|${b.market}'));
    return MandiData(series, district, updatedAt);
  }
}
