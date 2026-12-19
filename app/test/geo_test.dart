import 'dart:math' as math;

import 'package:agrismart/geo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  // A 100 m x 100 m square near Warangal = 10,000 m² = 2.471 acres.
  const lat = 17.98, lng = 79.60;
  const dLat = 100 / 111195.08; // metres to degrees of latitude (mean Earth radius)
  final dLng = dLat / math.cos(lat * math.pi / 180);
  final square = [
    const LatLng(lat, lng),
    LatLng(lat, lng + dLng),
    LatLng(lat + dLat, lng + dLng),
    LatLng(lat + dLat, lng),
  ];

  test('area of a 100 m square is about 2.471 acres', () {
    final g = FieldGeometry.of(square);
    expect(g.areaM2, closeTo(10000, 20));
    expect(g.acres, closeTo(2.471, 0.01));
    expect(g.perimeterKm, closeTo(0.4, 0.002));
  });

  test('centroid is the middle of the square', () {
    final c = FieldGeometry.of(square).centroid;
    expect(c.latitude, closeTo(lat + dLat / 2, 1e-6));
    expect(c.longitude, closeTo(lng + dLng / 2, 1e-6));
  });

  test('drawing order (clockwise or not) does not change the area', () {
    expect(FieldGeometry.of(square.reversed.toList()).acres, closeTo(FieldGeometry.of(square).acres, 1e-9));
  });

  test('bow-tie shape is detected', () {
    final bowTie = [square[0], square[2], square[1], square[3]];
    expect(FieldGeometry.selfIntersects(bowTie), isTrue);
    expect(FieldGeometry.selfIntersects(square), isFalse);
  });

  test('GeoJSON round trip keeps the points', () {
    final back = FieldGeometry.fromGeoJson(FieldGeometry.toGeoJson(square));
    expect(back.length, square.length);
    expect(back.first.latitude, closeTo(lat, 1e-9));
  });
}
