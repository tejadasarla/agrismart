import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../i18n.dart';
import '../intercrops.dart' show intercropKey;
import '../mandi.dart';
import '../services/api.dart';
import '../theme.dart';
import '../widgets/common.dart';

const _cardTitle = TextStyle(fontFamily: AppFonts.heading, fontSize: 16, fontWeight: FontWeight.w800);

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _day(DateTime d) {
  final now = DateTime.now();
  if (d.year == now.year && d.month == now.month && d.day == now.day) return L.t('today');
  return '${d.day} ${_months[d.month - 1]}';
}

/// 2150 → "2,150" (prices stay under a lakh, so one comma is enough).
String _rs(double v) {
  final s = v.round().toString();
  return s.length > 3 ? '${s.substring(0, s.length - 3)},${s.substring(s.length - 3)}' : s;
}

/// Mandi prices (design 20): pick a crop and a market, today's modal price,
/// the last 7 price days and the same crop at other markets.
class MarketScreen extends StatefulWidget {
  const MarketScreen({super.key});

  @override
  State<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends State<MarketScreen> {
  late Future<(MandiData, Set<String>)> _data = _load();
  String? _commodity;
  String? _market;

  static Future<(MandiData, Set<String>)> _load({bool refresh = false}) async {
    final prices = Api.mandi(refresh: refresh);
    var crops = <String>{};
    try {
      crops = {for (final f in await Api.fields()) if (f.crop != null) intercropKey(f.crop)};
    } catch (_) {
      // Prices still show without the farmer's fields.
    }
    return (await prices, crops);
  }

  Future<void> _refresh() async {
    final next = _load(refresh: true);
    setState(() {
      _data = next;
    });
    await next;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const PageTitle('mandiPrices')),
      body: AsyncView<(MandiData, Set<String>)>(
        future: _data,
        onRetry: () => setState(() {
          _data = _load();
        }),
        builder: (d) => RefreshIndicator(onRefresh: _refresh, child: _body(d.$1, d.$2)),
      ),
    );
  }

  Widget _body(MandiData data, Set<String> myCrops) {
    if (data.series.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [AppCard(child: Text(L.t('noPrices')))],
      );
    }

    // Crops: the farmer's own first, then the ones reported by the most markets.
    final count = <String, int>{};
    for (final s in data.series) {
      count[s.commodity] = (count[s.commodity] ?? 0) + 1;
    }
    final commodities = count.keys.toList()
      ..sort((a, b) {
        final mine = (myCrops.contains(mandiCrop(b)) ? 1 : 0) - (myCrops.contains(mandiCrop(a)) ? 1 : 0);
        return mine != 0 ? mine : count[b]!.compareTo(count[a]!);
      });
    final commodity = commodities.contains(_commodity) ? _commodity! : commodities.first;

    // Markets for that crop: the farmer's district first, then the freshest prices.
    final home = data.district?.toLowerCase();
    final markets = data.series.where((s) => s.commodity == commodity).toList()
      ..sort((a, b) {
        final near = (b.district?.toLowerCase() == home ? 1 : 0) - (a.district?.toLowerCase() == home ? 1 : 0);
        if (near != 0) return near;
        final fresh = b.latest.date.compareTo(a.latest.date);
        return fresh != 0 ? fresh : a.market.compareTo(b.market);
      });
    final s = markets.firstWhere((m) => m.market == _market, orElse: () => markets.first);

    final others = markets.where((m) => m != s).toList()
      ..sort((a, b) {
        final near = (b.district == s.district ? 1 : 0) - (a.district == s.district ? 1 : 0);
        return near != 0 ? near : b.latest.modal.compareTo(a.latest.modal);
      });

    final cropLabel = mandiName(commodity) +
        (s.variety.isEmpty || s.variety.toLowerCase() == 'other' ? '' : ' (${s.variety.toLowerCase()})');

    return ListView(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        Row(children: [
          Expanded(
            child: _Picker(
              label: L.t('cropLabel'),
              value: cropLabel,
              onTap: () => _pick(
                title: L.t('pickCrop'),
                options: [
                  for (final c in commodities)
                    (c, mandiName(c), L.f('nMarkets', {'n': count[c]!})),
                ],
                selected: commodity,
                onSelected: (c) => setState(() {
                  _commodity = c;
                  _market = null;
                }),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _Picker(
              label: L.t('marketLabel'),
              value: s.market,
              onTap: () => _pick(
                title: L.t('pickMarket'),
                options: [
                  for (final m in markets)
                    (m.market, m.market, '${m.district ?? ''} · ₹${_rs(m.latest.modal)}'),
                ],
                selected: s.market,
                onSelected: (m) => setState(() {
                  _market = m;
                }),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        _PriceHero(series: s),
        const SizedBox(height: 12),
        _TrendCard(series: s),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(L.t('otherMarkets'), style: _cardTitle),
                const SizedBox(height: 4),
                for (final (i, m) in others.take(5).indexed)
                  InkWell(
                    onTap: () => setState(() {
                      _market = m.market;
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        border: i == math.min(others.length, 5) - 1
                            ? null
                            : const Border(bottom: BorderSide(color: Color(0xFFEEF0EA))),
                      ),
                      child: Row(children: [
                        Expanded(
                          child: Text.rich(TextSpan(children: [
                            TextSpan(text: m.market),
                            if (m.district != null)
                              TextSpan(text: ' · ${m.district}', style: const TextStyle(color: AppColors.muted)),
                          ])),
                        ),
                        Text(
                          '₹${_rs(m.latest.modal)}${m.latest.modal > s.latest.modal ? ' ▲' : ''}',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: m.latest.modal > s.latest.modal ? AppColors.good : AppColors.ink,
                          ),
                        ),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        SizedBox(
          height: 48,
          child: OutlinedButton(
            onPressed: () => launchUrl(Uri.parse('https://enam.gov.in/web/'), mode: LaunchMode.externalApplication),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 48),
              side: const BorderSide(color: AppColors.ink, width: 2),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: Text(L.t('sellEnam'), overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 8),
              const Icon(Icons.north_east, size: 18),
            ]),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          [
            L.f('priceSource', {'date': _day(s.latest.date)}),
            if (data.updatedAt != null && !s.sample)
              '${L.t('updatedAt')} ${data.updatedAt!.hour.toString().padLeft(2, '0')}:${data.updatedAt!.minute.toString().padLeft(2, '0')}',
            if (s.sample) L.t('sampleData'),
          ].join(' · '),
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ],
    );
  }

  void _pick({
    required String title,
    required List<(String, String, String)> options, // value, label, detail
    required String selected,
    required ValueChanged<String> onSelected,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(title, style: _cardTitle),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.only(bottom: 12 + MediaQuery.paddingOf(sheet).bottom),
                children: [
                  for (final (value, label, detail) in options)
                    ListTile(
                      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(detail),
                      trailing: value == selected ? const Icon(Icons.check, color: AppColors.good) : null,
                      onTap: () {
                        Navigator.pop(sheet);
                        onSelected(value);
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Picker extends StatelessWidget {
  final String label, value;
  final VoidCallback onTap;
  const _Picker({required this.label, required this.value, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.line),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.keyboard_arrow_down, size: 18),
            ]),
          ),
        ),
      );
}

class _PriceHero extends StatelessWidget {
  final MandiSeries series;
  const _PriceHero({required this.series});

  @override
  Widget build(BuildContext context) {
    final now = series.latest;
    final before = series.previous;
    final change = before == null ? null : now.modal - before.modal;

    Widget? changePill;
    if (change != null && before != null) {
      final pct = before.modal == 0 ? 0 : change / before.modal * 100;
      final text = L.f('vsDay', {
        'arrow': change > 0 ? '▲' : (change < 0 ? '▼' : '='),
        'n': _rs(change.abs()),
        'date': _day(before.date),
        'pct': '${change >= 0 ? '+' : '−'}${pct.abs().toStringAsFixed(1)}%',
      });
      changePill = change > 0 ? Pill(text) : (change < 0 ? Pill.bad(text) : Pill.neutral(text));
    }

    return HeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                L.f('modalPriceOn', {'date': _day(now.date)}),
                style: const TextStyle(fontSize: 13, color: AppColors.onSoilMuted),
              ),
            ),
            series.sample ? Pill.warn(L.t('sampleData')) : Pill(L.t('livePrice')),
          ]),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              text: '₹${_rs(now.modal)}',
              style: const TextStyle(
                fontFamily: AppFonts.heading,
                fontSize: 38,
                fontWeight: FontWeight.w800,
                height: 1,
              ),
              children: [
                TextSpan(
                  text: ' / ${L.t('quintal')}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.onSoilMuted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (changePill != null) changePill,
              Text(
                'Min ₹${now.min == null ? '–' : _rs(now.min!)} · Max ₹${now.max == null ? '–' : _rs(now.max!)}',
                style: const TextStyle(fontSize: 13, color: AppColors.onSoilMuted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrendCard extends StatelessWidget {
  final MandiSeries series;
  const _TrendCard({required this.series});

  @override
  Widget build(BuildContext context) {
    final points = series.points.length > 7 ? series.points.sublist(series.points.length - 7) : series.points;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(L.t('last7'), style: _cardTitle)),
            Text('₹ / ${L.t('quintal')}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
          const SizedBox(height: 8),
          if (points.length < 2)
            Text(L.t('trendSoon'), style: const TextStyle(color: AppColors.muted))
          else
            SizedBox(
              height: 136,
              width: double.infinity,
              child: CustomPaint(
                painter: _TrendPainter(
                  values: [for (final p in points) p.modal],
                  labels: [
                    for (final p in points)
                      _day(p.date) == L.t('today') ? L.t('today') : L.weekday(p.date.weekday),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Line of modal prices with three grid lines, rupee labels on the left and
/// the day under each point. The newest point is the turmeric dot.
class _TrendPainter extends CustomPainter {
  final List<double> values;
  final List<String> labels;
  _TrendPainter({required this.values, required this.labels});

  static const _left = 40.0, _top = 8.0, _chartBottom = 104.0;

  TextPainter _text(String s, {bool bold = false}) => TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
            fontFamily: AppFonts.body,
            fontSize: 11.5,
            color: bold ? AppColors.ink : AppColors.muted,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    var lo = values.reduce(math.min), hi = values.reduce(math.max);
    if (hi - lo < 20) {
      // Keep a flat week from looking like a crash or a jump.
      lo -= 10;
      hi += 10;
    }
    final grid = Paint()
      ..color = const Color(0xFFE4E7DF)
      ..strokeWidth = 1;
    double y(double v) => _chartBottom - (v - lo) / (hi - lo) * (_chartBottom - _top);

    for (final v in [hi, (hi + lo) / 2, lo]) {
      canvas.drawLine(Offset(_left - 4, y(v)), Offset(size.width, y(v)), grid);
      final t = _text(_rs(v));
      t.paint(canvas, Offset(0, y(v) - t.height / 2));
    }

    final step = (size.width - _left - 24) / (values.length - 1);
    double x(int i) => _left + 12 + i * step;

    final path = Path()..moveTo(x(0), y(values[0]));
    for (var i = 1; i < values.length; i++) {
      path.lineTo(x(i), y(values[i]));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );

    final last = Offset(x(values.length - 1), y(values.last));
    canvas.drawCircle(last, 6, Paint()..color = AppColors.turmeric);
    canvas.drawCircle(
      last,
      6,
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    for (var i = 0; i < labels.length; i++) {
      final t = _text(labels[i], bold: i == labels.length - 1);
      t.paint(canvas, Offset(x(i) - t.width / 2, _chartBottom + 14));
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) => old.values != values || old.labels != labels;
}
