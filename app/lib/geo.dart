import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Area, perimeter and centroid of a field drawn on the map.
/// Points are projected to metres around the field centre and the shoelace
/// formula is applied (report section 4). Error is well under 1% for farm plots.
class FieldGeometry {
  final double areaM2;
  final double perimeterM;
  final LatLng centroid;
  const FieldGeometry(this.areaM2, this.perimeterM, this.centroid);

  double get acres => areaM2 / 4046.8564224;
  double get perimeterKm => perimeterM / 1000;

  static const _r = 6371008.8; // mean Earth radius (m)

  static FieldGeometry of(List<LatLng> pts) {
    if (pts.length < 3) return FieldGeometry(0, _pathLength(pts), pts.isEmpty ? const LatLng(0, 0) : pts.first);
    final lat0 = pts.map((p) => p.latitude).reduce((a, b) => a + b) / pts.length * math.pi / 180;
    final lng0 = pts.map((p) => p.longitude).reduce((a, b) => a + b) / pts.length * math.pi / 180;
    final xs = <double>[], ys = <double>[];
    for (final p in pts) {
      xs.add(_r * (p.longitude * math.pi / 180 - lng0) * math.cos(lat0));
      ys.add(_r * (p.latitude * math.pi / 180 - lat0));
    }
    double a = 0, cx = 0, cy = 0, per = 0;
    for (var i = 0; i < pts.length; i++) {
      final j = (i + 1) % pts.length;
      final cross = xs[i] * ys[j] - xs[j] * ys[i];
      a += cross;
      cx += (xs[i] + xs[j]) * cross;
      cy += (ys[i] + ys[j]) * cross;
      per += math.sqrt(math.pow(xs[j] - xs[i], 2) + math.pow(ys[j] - ys[i], 2));
    }
    a /= 2;
    if (a.abs() < 1e-9) return FieldGeometry(0, per, pts.first);
    cx /= 6 * a;
    cy /= 6 * a;
    final lat = (lat0 + cy / _r) * 180 / math.pi;
    final lng = (lng0 + cx / (_r * math.cos(lat0))) * 180 / math.pi;
    return FieldGeometry(a.abs(), per, LatLng(lat, lng));
  }

  static double _pathLength(List<LatLng> pts) {
    const d = Distance();
    double s = 0;
    for (var i = 0; i + 1 < pts.length; i++) {
      s += d.as(LengthUnit.Meter, pts[i], pts[i + 1]);
    }
    return s;
  }

  /// True if any two non-neighbouring edges cross (a "bow-tie" shape).
  static bool selfIntersects(List<LatLng> pts) {
    final n = pts.length;
    if (n < 4) return false;
    for (var i = 0; i < n; i++) {
      final a1 = pts[i], a2 = pts[(i + 1) % n];
      for (var j = i + 1; j < n; j++) {
        if ((j - i).abs() <= 1 || (i == 0 && j == n - 1)) continue;
        if (_cross(a1, a2, pts[j], pts[(j + 1) % n])) return true;
      }
    }
    return false;
  }

  static bool _cross(LatLng p1, LatLng p2, LatLng p3, LatLng p4) {
    double o(LatLng a, LatLng b, LatLng c) =>
        (b.longitude - a.longitude) * (c.latitude - a.latitude) - (b.latitude - a.latitude) * (c.longitude - a.longitude);
    final d1 = o(p3, p4, p1), d2 = o(p3, p4, p2), d3 = o(p1, p2, p3), d4 = o(p1, p2, p4);
    return ((d1 > 0) != (d2 > 0)) && ((d3 > 0) != (d4 > 0));
  }

  /// GeoJSON Polygon (closed ring, [lng, lat] order) for the `fields.boundary` column.
  static Map<String, dynamic> toGeoJson(List<LatLng> pts) => {
        'type': 'Polygon',
        'coordinates': [
          [...pts.map((p) => [p.longitude, p.latitude]), [pts.first.longitude, pts.first.latitude]],
        ],
      };

  static List<LatLng> fromGeoJson(dynamic geo) {
    try {
      final ring = (geo['coordinates'] as List).first as List;
      final pts = ring.map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble())).toList();
      if (pts.length > 1 && pts.first == pts.last) pts.removeLast();
      return pts;
    } catch (_) {
      return [];
    }
  }
}
