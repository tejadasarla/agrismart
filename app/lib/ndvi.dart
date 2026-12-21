import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Satellite crop health for one field, from the `crop-health` function
/// (Sentinel-2, Copernicus Data Space).
class CropHealth {
  final DateTime? imageDate; // newest mostly cloud-free day
  final List<NdviDay> series; // oldest first
  final Uint8List? gridPng;
  final List<double>? bbox; // west, south, east, north
  final bool cached;

  CropHealth({
    required this.imageDate,
    required this.series,
    required this.gridPng,
    required this.bbox,
    required this.cached,
  });

  factory CropHealth.fromJson(Map<String, dynamic> m) {
    final png = m['grid_png'] as String?;
    final box = (m['bbox'] as List?)?.map((v) => (v as num).toDouble()).toList();
    return CropHealth(
      imageDate: DateTime.tryParse('${m['image_date']}'),
      series: [
        for (final d in (m['series'] as List?) ?? const [])
          if (DateTime.tryParse('${d['date']}') != null)
            NdviDay(DateTime.parse('${d['date']}'), (d['mean'] as num).toDouble()),
      ],
      gridPng: png == null || png.isEmpty ? null : base64Decode(png),
      bbox: box != null && box.length == 4 ? box : null,
      cached: m['cached'] == true,
    );
  }

  NdviGrid? get grid {
    final png = gridPng;
    return png == null ? null : NdviGrid.fromPng(png);
  }
}

class NdviDay {
  final DateTime date;
  final double mean;
  const NdviDay(this.date, this.mean);
}

enum Greenness { bare, low, medium, high }

/// Rough bands for a field average. NDVI also depends on the crop's stage.
Greenness greennessOf(double ndvi) => ndvi < 0.2
    ? Greenness.bare
    : ndvi < 0.4
        ? Greenness.low
        : ndvi < 0.6
            ? Greenness.medium
            : Greenness.high;

enum NdviTrend { up, down, steady }

/// Newest clear day against the last one at least a week before it (so two
/// passes a few days apart don't count as a change). Null with no earlier day.
({NdviTrend trend, NdviDay before})? ndviTrend(List<NdviDay> series) {
  if (series.length < 2) return null;
  final now = series.last;
  NdviDay? before;
  for (final d in series.reversed.skip(1)) {
    if (now.date.difference(d.date).inDays >= 7) {
      before = d;
      break;
    }
  }
  if (before == null) return null;
  final change = now.mean - before.mean;
  final trend = change >= 0.05
      ? NdviTrend.up
      : change <= -0.05
          ? NdviTrend.down
          : NdviTrend.steady;
  return (trend: trend, before: before);
}

/// The NDVI picture: one value per 10 m pixel, row by row from the north edge,
/// null where cloud hid the ground or the pixel is outside the field.
class NdviGrid {
  final int width;
  final int height;
  final List<double?> values;

  NdviGrid(this.width, this.height, this.values) : assert(values.length == width * height);

  /// Red holds NDVI as 0-255 (value / 127.5 - 1), alpha is 255 for clear pixels.
  factory NdviGrid.fromPng(Uint8List png) {
    final image = img.decodePng(png);
    if (image == null) return NdviGrid(0, 0, const []);
    final values = <double?>[];
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final p = image.getPixel(x, y);
        values.add(p.a < 128 ? null : p.r / 127.5 - 1);
      }
    }
    return NdviGrid(image.width, image.height, values);
  }

  double? at(int x, int y) => values[y * width + x];

  Iterable<double> get clear => values.whereType<double>();
}

/// What the picture says about the field.
class NdviSummary {
  final double mean;
  final int clearPixels;

  /// Pixels clearly below the field's own average (null when there is too
  /// little crop or too few pixels to compare).
  final Set<int> weak;
  final double? weakShare;

  /// Where most weak pixels are: 'north', 'north_east', … or 'spread'.
  final String? weakSide;

  final WeakReason? noPatchesBecause;

  const NdviSummary({
    required this.mean,
    required this.clearPixels,
    required this.weak,
    required this.weakShare,
    required this.weakSide,
    required this.noPatchesBecause,
  });
}

enum WeakReason { tooSmall, cropNotUp }

// A pixel is weak when its NDVI is this far below the field average.
const weakGap = 0.1;
// Below this field average the ground is mostly bare, so patches mean nothing yet.
const minCropNdvi = 0.3;
const _minPixels = 6;
const _sides = ['east', 'north_east', 'north', 'north_west', 'west', 'south_west', 'south', 'south_east'];

NdviSummary summarize(NdviGrid grid) {
  final clear = grid.clear.toList();
  final mean = clear.isEmpty ? 0.0 : clear.reduce((a, b) => a + b) / clear.length;
  WeakReason? reason;
  if (clear.length < _minPixels) {
    reason = WeakReason.tooSmall;
  } else if (mean < minCropNdvi) {
    reason = WeakReason.cropNotUp;
  }
  if (reason != null) {
    return NdviSummary(
      mean: mean,
      clearPixels: clear.length,
      weak: const {},
      weakShare: null,
      weakSide: null,
      noPatchesBecause: reason,
    );
  }

  final weak = <int>{};
  var cx = 0.0, cy = 0.0, wx = 0.0, wy = 0.0;
  for (var i = 0; i < grid.values.length; i++) {
    final v = grid.values[i];
    if (v == null) continue;
    final x = i % grid.width, y = i ~/ grid.width;
    cx += x;
    cy += y;
    if (v < mean - weakGap) {
      weak.add(i);
      wx += x;
      wy += y;
    }
  }

  String? side;
  if (weak.isNotEmpty) {
    // From the middle of the field to the middle of the weak pixels, as a share of the field size.
    final dx = (wx / weak.length - cx / clear.length) / grid.width;
    final dy = (wy / weak.length - cy / clear.length) / grid.height;
    if (math.sqrt(dx * dx + dy * dy) < 0.12) {
      side = 'spread';
    } else {
      final angle = math.atan2(-dy, dx); // y grows southwards in the picture
      side = _sides[((angle / (math.pi / 4)).round() % 8 + 8) % 8];
    }
  }

  return NdviSummary(
    mean: mean,
    clearPixels: clear.length,
    weak: weak,
    weakShare: weak.length / clear.length,
    weakSide: side,
    noPatchesBecause: null,
  );
}

/// Map colour for an NDVI value: brown soil → yellow → greens.
(int, int, int) ndviColour(double v) {
  const stops = <(double, int, int, int)>[
    (0.0, 140, 98, 57),
    (0.2, 196, 160, 82),
    (0.35, 233, 212, 96),
    (0.5, 160, 200, 80),
    (0.65, 76, 160, 70),
    (0.8, 27, 105, 48),
  ];
  if (v <= stops.first.$1) return (stops.first.$2, stops.first.$3, stops.first.$4);
  for (var i = 1; i < stops.length; i++) {
    final (x1, r1, g1, b1) = stops[i];
    if (v <= x1) {
      final (x0, r0, g0, b0) = stops[i - 1];
      final t = (v - x0) / (x1 - x0);
      int mix(int a, int b) => (a + (b - a) * t).round();
      return (mix(r0, r1), mix(g0, g1), mix(b0, b1));
    }
  }
  return (stops.last.$2, stops.last.$3, stops.last.$4);
}

/// PNG to lay over the map: NDVI colours, or weak pixels in red.
Uint8List overlayPng(NdviGrid grid, NdviSummary summary, {required bool weakOnly}) {
  final out = img.Image(width: grid.width, height: grid.height, numChannels: 4);
  for (var i = 0; i < grid.values.length; i++) {
    final v = grid.values[i];
    final x = i % grid.width, y = i ~/ grid.width;
    if (v == null) {
      out.setPixelRgba(x, y, 0, 0, 0, 0);
    } else if (weakOnly) {
      summary.weak.contains(i)
          ? out.setPixelRgba(x, y, 214, 69, 48, 235)
          : out.setPixelRgba(x, y, 255, 255, 255, 70);
    } else {
      final (r, g, b) = ndviColour(v);
      out.setPixelRgba(x, y, r, g, b, 235);
    }
  }
  return img.encodePng(out);
}
