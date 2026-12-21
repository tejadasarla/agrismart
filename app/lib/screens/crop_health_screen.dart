import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
// Only LatLng: latlong2 also has a Path class, which clashes with Flutter's Path in the chart.
import 'package:latlong2/latlong.dart' show LatLng;

import '../config.dart';
import '../i18n.dart';
import '../models.dart';
import '../ndvi.dart';
import '../services/api.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'scan_result_screen.dart' show dayMonth;

// Lighter colours for icons on the dark card.
const _onSoilUp = Color(0xFF7BC68F);
const _onSoilDown = Color(0xFFE48A6F);

/// Satellite crop health: Sentinel-2 greenness (NDVI) over the field, where
/// the crop is weaker than the rest, and how greenness changed this season.
class CropHealthScreen extends StatefulWidget {
  final String fieldId;
  const CropHealthScreen({super.key, required this.fieldId});

  @override
  State<CropHealthScreen> createState() => _CropHealthScreenState();
}

class _Data {
  final FarmField field;
  final CropHealth health;
  final NdviSummary? summary;
  final Uint8List? colourPng; // NDVI colours
  final Uint8List? weakPng; // weak pixels in red
  _Data(this.field, this.health, this.summary, this.colourPng, this.weakPng);
}

class _CropHealthScreenState extends State<CropHealthScreen> {
  late Future<_Data> _data = _load();
  bool _weakView = false;
  bool _refreshing = false;

  Future<_Data> _load({bool refresh = false}) async {
    final field = Api.cachedField(widget.fieldId) ?? await Api.field(widget.fieldId);
    final health = await Api.cropHealth(widget.fieldId, refresh: refresh);
    final grid = health.grid;
    if (grid == null || grid.values.isEmpty) return _Data(field, health, null, null, null);
    final summary = summarize(grid);
    // Both pictures are made once here, so switching views doesn't flicker.
    return _Data(
      field,
      health,
      summary,
      overlayPng(grid, summary, weakOnly: false),
      overlayPng(grid, summary, weakOnly: true),
    );
  }

  Future<void> _refresh() async {
    setState(() {
      _refreshing = true;
      _data = _load(refresh: true);
    });
    try {
      await _data;
    } catch (_) {
      // AsyncView shows the error.
    } finally {
      if (mounted) {
        setState(() {
          _refreshing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const PageTitle('cropHealth'),
          actions: [
            IconButton(
              tooltip: L.t('getAgain'),
              onPressed: _refreshing ? null : _refresh,
              icon: _refreshing
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh),
            ),
          ],
        ),
        body: AsyncView<_Data>(
          future: _data,
          onRetry: () => setState(() {
            _data = _load();
          }),
          builder: _body,
        ),
      );

  String _ago(DateTime date) {
    final days = DateTime.now().difference(date).inDays;
    if (days <= 0) return L.t('today');
    if (days == 1) return L.t('yesterday');
    return L.f('daysAgo', {'n': days});
  }

  Widget _body(_Data d) {
    final h = d.health;
    final date = h.imageDate;
    final picture = _weakView ? d.weakPng : d.colourPng;
    const small = TextStyle(fontSize: 12.5, color: AppColors.muted);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: [
        _MapCard(field: d.field, bbox: h.bbox, png: picture),
        if (d.colourPng != null) ...[
          const SizedBox(height: 10),
          Row(children: [
            ChoiceChip(
              label: Text(L.t('viewGreenness')),
              selected: !_weakView,
              onSelected: (_) => setState(() {
                _weakView = false;
              }),
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              label: Text(L.t('viewWeak')),
              selected: _weakView,
              onSelected: (_) => setState(() {
                _weakView = true;
              }),
            ),
          ]),
          const SizedBox(height: 8),
          _weakView ? const _WeakLegend() : const _ColourLegend(),
        ],
        if (date != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              L.f('pictureFrom', {'date': dayMonth(date), 'ago': _ago(date)}),
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ),
        const SizedBox(height: 14),
        if (date == null || h.series.isEmpty)
          AppCard(
            color: AppColors.warnSoft,
            child: Row(children: [
              const Icon(Icons.cloud_outlined, color: AppColors.warn),
              const SizedBox(width: 10),
              Expanded(child: Text(L.t('noClearPicture'), style: const TextStyle(fontSize: 14.5))),
            ]),
          )
        else ...[
          _GreennessCard(mean: h.series.last.mean, trend: ndviTrend(h.series)),
          const SizedBox(height: 12),
          if (d.summary != null) _PatchCard(summary: d.summary!),
        ],
        if (h.series.length >= 2) ...[
          const SizedBox(height: 8),
          SectionTitle(L.t('greennessOverTime')),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                height: 150,
                child: CustomPaint(size: Size.infinite, painter: _NdviChart(h.series)),
              ),
              const SizedBox(height: 6),
              Text(L.t('chartCloudNote'), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
        ],
        const SizedBox(height: 14),
        Text(L.t('ndviNote'), style: small),
        const SizedBox(height: 6),
        Text(L.t('pixelNote'), style: small),
        const SizedBox(height: 6),
        // Attribution the Copernicus licence asks for, plus the map photos' credit.
        Text(
          'Contains modified Copernicus Sentinel data ${(date ?? DateTime.now()).year} · ${Config.satelliteCredit}',
          style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
        ),
      ],
    );
  }
}

/// Satellite photo of the field with the NDVI picture laid over it.
class _MapCard extends StatelessWidget {
  final FarmField field;
  final List<double>? bbox; // west, south, east, north
  final Uint8List? png;
  const _MapCard({required this.field, required this.bbox, required this.png});

  @override
  Widget build(BuildContext context) {
    final box = bbox;
    final picture = png;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: SizedBox(
        height: 260,
        child: ColoredBox(
          color: const Color(0xFF3D5A3A), // shows until the tiles load
          child: FlutterMap(
            options: MapOptions(
              initialCameraFit: CameraFit.coordinates(
                coordinates: field.boundary,
                padding: const EdgeInsets.all(28),
              ),
              maxZoom: 19,
              // Zoom only: dragging would fight the page scroll.
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.pinchZoom | InteractiveFlag.doubleTapZoom,
              ),
            ),
            children: [
              TileLayer(
                urlTemplate: Config.satelliteUrl,
                maxNativeZoom: 18,
                userAgentPackageName: 'com.agrismart.app',
              ),
              if (box != null && picture != null)
                OverlayImageLayer(overlayImages: [
                  OverlayImage(
                    bounds: LatLngBounds(LatLng(box[1], box[0]), LatLng(box[3], box[2])),
                    imageProvider: MemoryImage(picture),
                    gaplessPlayback: true,
                  ),
                ]),
              PolygonLayer(polygons: [
                Polygon(
                  points: field.boundary,
                  color: Colors.transparent,
                  borderColor: Colors.white,
                  borderStrokeWidth: 2.5,
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

Color _colour(double v) {
  final (r, g, b) = ndviColour(v);
  return Color.fromARGB(255, r, g, b);
}

class _ColourLegend extends StatelessWidget {
  const _ColourLegend();

  @override
  Widget build(BuildContext context) {
    const label = TextStyle(fontSize: 12, color: AppColors.muted);
    return Column(children: [
      Container(
        height: 10,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          gradient: LinearGradient(colors: [for (final v in [0.0, 0.2, 0.35, 0.5, 0.65, 0.8]) _colour(v)]),
        ),
      ),
      const SizedBox(height: 4),
      Row(children: [
        Text(L.t('legendBare'), style: label),
        const Spacer(),
        const Text('0.4', style: label),
        const Spacer(),
        Text(L.t('legendDense'), style: label),
      ]),
    ]);
  }
}

class _WeakLegend extends StatelessWidget {
  const _WeakLegend();

  @override
  Widget build(BuildContext context) => Row(children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: const Color(0xFFD64530), borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(L.t('legendWeak'), style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
        ),
      ]);
}

/// Dark card: how green the crop is now, and the change since an earlier pass.
class _GreennessCard extends StatelessWidget {
  final double mean;
  final ({NdviTrend trend, NdviDay before})? trend;
  const _GreennessCard({required this.mean, required this.trend});

  @override
  Widget build(BuildContext context) {
    final t = trend;
    return HeroCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          L.t('greennessLabel'),
          style: const TextStyle(
            color: AppColors.turmeric,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: 6),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Text(
              L.t('g_${greennessOf(mean).name}'),
              style: const TextStyle(
                fontSize: 24,
                fontFamily: AppFonts.heading,
                fontWeight: FontWeight.w800,
                height: 1.15,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            mean.toStringAsFixed(2),
            style: const TextStyle(
              fontSize: 28,
              fontFamily: AppFonts.heading,
              fontWeight: FontWeight.w800,
              color: AppColors.turmeric,
            ),
          ),
        ]),
        if (t != null) ...[
          const SizedBox(height: 8),
          Row(children: [
            Icon(
              switch (t.trend) {
                NdviTrend.up => Icons.trending_up,
                NdviTrend.down => Icons.trending_down,
                NdviTrend.steady => Icons.trending_flat,
              },
              color: switch (t.trend) {
                NdviTrend.up => _onSoilUp,
                NdviTrend.down => _onSoilDown,
                NdviTrend.steady => AppColors.onSoilMuted,
              },
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                L.f(
                  switch (t.trend) {
                    NdviTrend.up => 'trendUp',
                    NdviTrend.down => 'trendDown',
                    NdviTrend.steady => 'trendSteady',
                  },
                  {'date': dayMonth(t.before.date)},
                ),
                style: const TextStyle(fontSize: 14.5),
              ),
            ),
          ]),
          if (t.trend == NdviTrend.down) ...[
            const SizedBox(height: 4),
            Text(L.t('downHint'), style: const TextStyle(fontSize: 13, color: AppColors.onSoilMuted)),
          ],
        ],
      ]),
    );
  }
}

/// Where the crop is weaker than the rest of the field, or why that can't be told yet.
class _PatchCard extends StatelessWidget {
  final NdviSummary summary;
  const _PatchCard({required this.summary});

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final share = s.weakShare ?? 0;
    final String text;
    String? hint;
    IconData icon = Icons.info_outline;
    Color colour = AppColors.muted;
    if (s.noPatchesBecause == WeakReason.tooSmall) {
      text = L.t('weakTooSmall');
    } else if (s.noPatchesBecause == WeakReason.cropNotUp) {
      text = L.t('weakNotYet');
    } else if (share < 0.05) {
      text = L.t('weakNone');
      icon = Icons.check_circle_outline;
      colour = AppColors.good;
    } else {
      final percent = (share * 100).round();
      text = s.weakSide == 'spread'
          ? L.f('weakSpread', {'p': percent})
          : L.f('weakShare', {'p': percent, 'side': L.t('dir_${s.weakSide}')});
      hint = L.t('weakCheck');
      icon = Icons.warning_amber_rounded;
      colour = AppColors.warn;
    }

    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: colour),
          const SizedBox(width: 10),
          Expanded(
            child: Text(L.t('viewWeak'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 6),
        Text(text, style: const TextStyle(fontSize: 14.5, height: 1.35)),
        if (hint != null) ...[
          const SizedBox(height: 6),
          Text(hint, style: const TextStyle(fontSize: 13.5, color: AppColors.muted)),
        ],
      ]),
    );
  }
}

/// Field average NDVI on each clear day, dots in the map colours.
class _NdviChart extends CustomPainter {
  final List<NdviDay> days; // oldest first, at least two
  _NdviChart(this.days);

  @override
  void paint(Canvas canvas, Size size) {
    const left = 28.0, right = 8.0, top = 6.0, bottom = 20.0;
    final plotW = size.width - left - right;
    final plotH = size.height - top - bottom;
    final first = days.first.date;
    final span = math.max(1, days.last.date.difference(first).inDays);
    double x(DateTime d) => left + plotW * d.difference(first).inDays / span;
    double y(double v) => top + plotH * (1 - v.clamp(0.0, 1.0));

    const label = TextStyle(fontSize: 11, color: AppColors.muted, fontFamily: AppFonts.body);
    final grid = Paint()
      ..color = AppColors.line
      ..strokeWidth = 1;
    for (final v in [0.0, 0.5, 1.0]) {
      canvas.drawLine(Offset(left, y(v)), Offset(size.width - right, y(v)), grid);
      _text(canvas, v == 0.5 ? '0.5' : v.toStringAsFixed(0), Offset(0, y(v) - 7), label);
    }
    _text(canvas, dayMonth(first), Offset(left, size.height - 15), label);
    final end = _layout(dayMonth(days.last.date), label);
    end.paint(canvas, Offset(size.width - right - end.width, size.height - 15));

    final path = Path()..moveTo(x(days.first.date), y(days.first.mean));
    for (final d in days.skip(1)) {
      path.lineTo(x(d.date), y(d.mean));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.ink
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
    for (final d in days) {
      final at = Offset(x(d.date), y(d.mean));
      canvas.drawCircle(at, 4.5, Paint()..color = _colour(d.mean));
      canvas.drawCircle(
        at,
        4.5,
        Paint()
          ..color = AppColors.ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }
  }

  TextPainter _layout(String s, TextStyle style) =>
      TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr)..layout();

  void _text(Canvas canvas, String s, Offset at, TextStyle style) => _layout(s, style).paint(canvas, at);

  @override
  bool shouldRepaint(_NdviChart old) => old.days != days;
}
