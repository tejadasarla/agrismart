import 'package:agrismart/ndvi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

NdviGrid grid(int w, int h, double? Function(int x, int y) value) =>
    NdviGrid(w, h, [for (var y = 0; y < h; y++) for (var x = 0; x < w; x++) value(x, y)]);

void main() {
  test('greenness bands', () {
    expect(greennessOf(0.1), Greenness.bare);
    expect(greennessOf(0.3), Greenness.low);
    expect(greennessOf(0.5), Greenness.medium);
    expect(greennessOf(0.75), Greenness.high);
  });

  test('a weak corner is found and placed (row 0 is the north edge)', () {
    // 10 x 10 field at 0.7 with a 3 x 3 block at 0.4 in the top-right corner.
    final s = summarize(grid(10, 10, (x, y) => x >= 7 && y <= 2 ? 0.4 : 0.7));
    expect(s.weakShare, closeTo(0.09, 0.001));
    expect(s.weakSide, 'north_east');
  });

  test('weak spots in every corner are "spread"', () {
    final s = summarize(grid(10, 10, (x, y) => (x == 0 || x == 9) && (y == 0 || y == 9) ? 0.3 : 0.7));
    expect(s.weakShare, closeTo(0.04, 0.001));
    expect(s.weakSide, 'spread');
  });

  test('no patches before the crop is up, or on a tiny field', () {
    expect(summarize(grid(10, 10, (_, __) => 0.15)).noPatchesBecause, WeakReason.cropNotUp);
    expect(summarize(grid(2, 2, (_, __) => 0.7)).noPatchesBecause, WeakReason.tooSmall);
  });

  test('cloud and outside pixels are left out', () {
    final s = summarize(grid(4, 4, (x, _) => x == 0 ? null : 0.6));
    expect(s.clearPixels, 12);
    expect(s.mean, closeTo(0.6, 1e-9));
    expect(s.weakShare, 0);
    expect(s.weakSide, isNull);
  });

  test('trend compares with a pass at least a week earlier', () {
    final t = ndviTrend([
      NdviDay(DateTime(2026, 11, 1), 0.40),
      NdviDay(DateTime(2026, 11, 13), 0.50),
      NdviDay(DateTime(2026, 11, 16), 0.52),
    ])!;
    expect(t.trend, NdviTrend.up);
    expect(t.before.date, DateTime(2026, 11, 1));
  });

  test('small changes are steady, big drops are down', () {
    expect(ndviTrend([NdviDay(DateTime(2026, 10, 1), 0.6), NdviDay(DateTime(2026, 10, 20), 0.62)])!.trend,
        NdviTrend.steady);
    expect(ndviTrend([NdviDay(DateTime(2026, 10, 1), 0.7), NdviDay(DateTime(2026, 10, 20), 0.5)])!.trend,
        NdviTrend.down);
    expect(ndviTrend([NdviDay(DateTime(2026, 10, 1), 0.7)]), isNull);
  });

  test('PNG from the function: red is NDVI, alpha marks clear pixels', () {
    final image = img.Image(width: 2, height: 1, numChannels: 4)
      ..setPixelRgba(0, 0, 230, 230, 230, 255)
      ..setPixelRgba(1, 0, 0, 0, 0, 0);
    final g = NdviGrid.fromPng(img.encodePng(image));
    expect(g.width, 2);
    expect(g.at(0, 0), closeTo(0.804, 0.001));
    expect(g.at(1, 0), isNull);
  });

  test('map picture keeps the grid size', () {
    final g = grid(3, 2, (_, __) => 0.5);
    final back = img.decodePng(overlayPng(g, summarize(g), weakOnly: false))!;
    expect(back.width, 3);
    expect(back.height, 2);
  });

  test('reply from the crop-health function', () {
    final h = CropHealth.fromJson({
      'image_date': '2026-11-17',
      'series': [
        {'date': '2026-11-02', 'mean': 0.41, 'clear': 1},
      ],
      'grid_png': null,
      'bbox': [79.6, 17.98, 79.61, 17.99],
      'cached': true,
    });
    expect(h.imageDate, DateTime(2026, 11, 17));
    expect(h.series.single.mean, 0.41);
    expect(h.grid, isNull);
    expect(h.bbox, hasLength(4));
    expect(h.cached, isTrue);
  });
}
