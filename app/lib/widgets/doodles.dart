import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import '../theme.dart';

// Hand-drawn farm doodles for the splash screen. Each shape is path data in a
// 100 x 100 box (absolute M, L, Q, C and Z only), so it is easy to edit or redraw.

const _cream = Color(0xFFF4F1E6);
const _green = Color(0xFF7BC68F);
const _sky = Color(0xFF8EC5E8);

const doodleShapes = <String, List<String>>{
  'sun': [
    'M69,50 C69,60.4937 60.4937,69 50,69 C39.5063,69 31,60.4937 31,50 C31,39.5063 39.5063,31 50,31 C60.4937,31 69,39.5063 69,50',
    'M76.5,55.4 L88.2,57.7',
    'M64.9,72.5 L71.5,82.5',
    'M44.6,76.5 L42.3,88.2',
    'M27.5,64.9 L17.5,71.5',
    'M23.5,44.6 L11.8,42.3',
    'M35.1,27.5 L28.5,17.5',
    'M55.4,23.5 L57.7,11.8',
    'M72.5,35.1 L82.5,28.5',
    'M42,47 L42,48 M58,47 L58,48 M41,56 Q50,64 59,56',
  ],
  'cloud': [
    'M22,60 C9,60 9,42 23,43 C23,28 43,24 49,37 C55,24 77,27 77,43 C91,43 92,60 79,60 Z',
    'M33,70 L29,82',
    'M51,70 L47,86',
    'M69,70 L65,82',
  ],
  'birds': [
    'M8,56 Q19,44 30,56 Q41,44 52,56',
    'M56,34 Q64,25 72,34 Q80,25 88,34',
  ],
  'wheat': [
    'M50,96 C47,70 53,40 50,10',
    'M50,22 Q38,19 35,9 Q46,11 50,22',
    'M50,22 Q62,19 65,9 Q54,11 50,22',
    'M50,35 Q38,32 35,22 Q46,24 50,35',
    'M50,35 Q62,32 65,22 Q54,24 50,35',
    'M50,48 Q38,45 35,35 Q46,37 50,48',
    'M50,48 Q62,45 65,35 Q54,37 50,48',
    'M50,13 Q45,7 50,0 Q55,7 50,13',
    'M50,78 Q70,72 80,56 Q64,64 50,70',
  ],
  'leaf': [
    'M14,86 C19,40 50,15 88,12 C85,50 60,82 14,86 Z',
    'M14,86 Q48,52 82,18',
    'M36,64 L34,50',
    'M36,64 L50,66',
    'M54,45 L52,31',
    'M54,45 L68,47',
  ],
  'sprout': [
    'M8,82 Q50,71 92,82',
    'M50,77 C50,62 50,52 50,40',
    'M50,54 C40,54 28,48 26,35 C38,35 48,41 50,54',
    'M50,45 C58,37 72,33 81,37 C75,47 61,49 50,45',
    'M30,90 L34,86 M66,90 L70,86',
  ],
  'drop': [
    'M50,8 C62,30 78,47 78,64 C78,82 64,92 50,92 C36,92 22,82 22,64 C22,47 38,30 50,8 Z',
    'M35,64 Q35,78 46,82',
  ],
  'tractor': [
    'M16,64 L16,44 L52,44 L60,29 L80,29 L80,64',
    'M62,34 L75,34 L75,44 L57,44',
    'M28,44 L28,31 M25,31 L31,31',
    'M82,72 C82,80.8368 74.8368,88 66,88 C57.1632,88 50,80.8368 50,72 C50,63.1632 57.1632,56 66,56 C74.8368,56 82,63.1632 82,72',
    'M70,72 C70,74.2092 68.2092,76 66,76 C63.7908,76 62,74.2092 62,72 C62,69.7908 63.7908,68 66,68 C68.2092,68 70,69.7908 70,72',
    'M38,75 C38,81.0753 33.0753,86 27,86 C20.9247,86 16,81.0753 16,75 C16,68.9247 20.9247,64 27,64 C33.0753,64 38,68.9247 38,75',
    'M30,75 C30,76.6569 28.6569,78 27,78 C25.3431,78 24,76.6569 24,75 C24,73.3431 25.3431,72 27,72 C28.6569,72 30,73.3431 30,75',
    'M4,92 L96,92',
  ],
  'satellite': [
    'M42,38 L58,38 L58,62 L42,62 Z',
    'M8,42 L36,42 L36,58 L8,58 Z',
    'M17,42 L17,58 M27,42 L27,58',
    'M64,42 L92,42 L92,58 L64,58 Z',
    'M73,42 L73,58 M83,42 L83,58',
    'M36,50 L42,50 M58,50 L64,50',
    'M50,38 L50,27',
    'M41,25 Q50,32 59,25',
    'M66,20 Q74,16 76,7',
    'M68,27 Q83,21 85,7',
  ],
  'phone': [
    'M33,8 Q28,8 28,13 L28,87 Q28,92 33,92 L67,92 Q72,92 72,87 L72,13 Q72,8 67,8 Z',
    'M44,16 L56,16',
    'M53,83 C53,84.6569 51.6569,86 50,86 C48.3431,86 47,84.6569 47,83 C47,81.3431 48.3431,80 50,80 C51.6569,80 53,81.3431 53,83',
    'M37,66 C39,46 51,35 64,33 C62,51 52,63 37,66 Z',
    'M37,66 L60,37',
  ],
  'sparkle': [
    'M50,14 Q53,47 86,50 Q53,53 50,86 Q47,53 14,50 Q47,47 50,14 Z',
  ],
  'swirl': [
    'M50,50 C50,44 58,44 58,50 C58,58 44,58 44,50 C44,38 64,38 64,50 C64,66 36,66 36,50 C36,30 74,30 74,52',
  ],
  'rows': [
    'M8,82 L28,30 L90,30 L96,82 Z',
    'M30,82 L44,30',
    'M52,82 L59,30',
    'M75,82 L75,30',
  ],
};

/// One doodle on the screen: [x] and [y] are its centre as a share of the
/// screen, [size] a share of the screen width, [angle] in radians.
class Doodle {
  final String shape;
  final double x, y, size, angle;
  final Color colour;
  const Doodle(this.shape, this.x, this.y, this.size, this.angle, this.colour);
}

/// Kept away from the middle column, where the logo and text sit.
const splashDoodles = <Doodle>[
  Doodle('cloud', 0.17, 0.085, 0.26, 0.0, _cream),
  Doodle('birds', 0.52, 0.065, 0.16, 0.0, _cream),
  Doodle('sun', 0.83, 0.095, 0.24, 0.0, AppColors.turmeric),
  Doodle('satellite', 0.15, 0.235, 0.19, -0.35, _cream),
  Doodle('sparkle', 0.88, 0.235, 0.07, 0.0, AppColors.turmeric),
  Doodle('sparkle', 0.36, 0.175, 0.045, 0.3, _cream),
  Doodle('wheat', 0.09, 0.47, 0.22, -0.12, AppColors.turmeric),
  Doodle('leaf', 0.88, 0.4, 0.17, 0.25, _green),
  Doodle('drop', 0.91, 0.555, 0.075, 0.0, _sky),
  Doodle('swirl', 0.11, 0.665, 0.15, 0.0, _green),
  Doodle('sparkle', 0.66, 0.665, 0.05, 0.2, AppColors.turmeric),
  Doodle('phone', 0.86, 0.705, 0.13, 0.18, AppColors.turmeric),
  Doodle('tractor', 0.27, 0.775, 0.3, 0.0, _cream),
  Doodle('sprout', 0.66, 0.79, 0.17, 0.0, _green),
];

final _parsed = <String, List<Path>>{};
final _measured = <String, List<List<PathMetric>>>{};

List<Path> _shape(String name) =>
    _parsed.putIfAbsent(name, () => [for (final d in doodleShapes[name]!) parseDoodlePath(d)]);

// Measured once, so drawing a doodle part-way each frame stays cheap.
List<List<PathMetric>> _metrics(String name) =>
    _measured.putIfAbsent(name, () => [for (final p in _shape(name)) p.computeMetrics().toList()]);

Path _partOfMeasured(List<PathMetric> metrics, double t) {
  final out = Path();
  for (final metric in metrics) {
    out.addPath(metric.extractPath(0, metric.length * t), Offset.zero);
  }
  return out;
}

/// Reads the small path language used above.
Path parseDoodlePath(String data) {
  final path = Path();
  final tokens = RegExp(r'[MLQCZ]|-?\d+(?:\.\d+)?').allMatches(data).map((m) => m[0]!).toList();
  var i = 0;
  var command = 'M';
  double next() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    final t = tokens[i];
    if ('MLQCZ'.contains(t)) {
      command = t;
      i++;
      if (command == 'Z') path.close();
      continue;
    }
    switch (command) {
      case 'M':
        path.moveTo(next(), next());
      case 'L':
        path.lineTo(next(), next());
      case 'Q':
        path.quadraticBezierTo(next(), next(), next(), next());
      case 'C':
        path.cubicTo(next(), next(), next(), next(), next(), next());
      default:
        i++; // numbers after Z: skip
    }
  }
  return path;
}

/// Draws [path] up to [t] (0-1) of its length, like a pen moving along it.
Path partOf(Path path, double t) {
  if (t >= 1) return path;
  final out = Path();
  if (t <= 0) return out;
  for (final metric in path.computeMetrics()) {
    out.addPath(metric.extractPath(0, metric.length * t), Offset.zero);
  }
  return out;
}

/// Strokes [path] twice, the second time thin and slightly offset, for a sketched look.
void sketch(Canvas canvas, Path path, Color colour, {double width = 2.2}) {
  final pen = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  canvas.drawPath(
    path.shift(const Offset(1.1, -0.9)),
    pen
      ..color = colour.withValues(alpha: 0.35)
      ..strokeWidth = width * 0.6,
  );
  canvas.drawPath(
    path,
    pen
      ..color = colour.withValues(alpha: 0.9)
      ..strokeWidth = width,
  );
}

/// The doodles drawing themselves in one after another ([progress] 0-1), then
/// floating and swaying ([float] loops 0-1; [motion] 0-1 eases the movement in).
class DoodlePainter extends CustomPainter {
  final List<Doodle> doodles;
  final double progress;
  final double float;
  final double motion;
  DoodlePainter(this.doodles, {required this.progress, required this.float, this.motion = 1});

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < doodles.length; i++) {
      final d = doodles[i];
      final t = Curves.easeOut.transform(((progress - i * 0.04) / 0.45).clamp(0.0, 1.0));
      if (t <= 0) continue;
      // Each doodle on its own rhythm: up and down a few pixels, and a slight sway.
      final bob = math.sin((float + i * 0.137) * 2 * math.pi) * 6 * motion;
      final sway = math.sin((float + i * 0.29) * 2 * math.pi + 1) * 0.08 * motion;
      final scale = d.size * size.width / 100;
      final c = math.cos(d.angle + sway) * scale, s = math.sin(d.angle + sway) * scale;
      final cx = d.x * size.width, cy = d.y * size.height + bob;
      // Scale and turn around the box centre (50, 50), then move to (cx, cy).
      final m = Float64List.fromList([
        c, s, 0, 0, //
        -s, c, 0, 0,
        0, 0, 1, 0,
        cx - 50 * c + 50 * s, cy - 50 * s - 50 * c, 0, 1,
      ]);
      final paths = _shape(d.shape);
      final metrics = t < 1 ? _metrics(d.shape) : null;
      for (var j = 0; j < paths.length; j++) {
        final part = metrics == null ? paths[j] : _partOfMeasured(metrics[j], t);
        sketch(canvas, part.transform(m), d.colour);
      }
    }
  }

  @override
  bool shouldRepaint(DoodlePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.float != float || oldDelegate.motion != motion;
}

/// A hand-drawn circle that slightly overlaps where it started.
class SketchRing extends CustomPainter {
  final double progress;
  SketchRing(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    final r0 = size.shortestSide / 2 - 4;
    final centre = size.center(Offset.zero);
    final ring = Path();
    for (var k = 0; k <= 380; k++) {
      final th = k * math.pi / 180 - 1.2;
      final r = r0 * (1 + 0.025 * math.sin(3 * th + 1) + 0.018 * math.sin(5 * th + 0.4)) - 3 + k / 380 * 3;
      final p = centre + Offset(math.cos(th), math.sin(th)) * r;
      if (k == 0) {
        ring.moveTo(p.dx, p.dy);
      } else {
        ring.lineTo(p.dx, p.dy);
      }
    }
    sketch(canvas, partOf(ring, progress), AppColors.turmeric, width: 2.6);
  }

  @override
  bool shouldRepaint(SketchRing oldDelegate) => oldDelegate.progress != progress;
}

/// Wavy pen line, e.g. under a title.
class SketchWave extends CustomPainter {
  final double progress;
  SketchWave(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    final wave = Path();
    for (var k = 0; k <= 100; k++) {
      final x = size.width * k / 100;
      final y = size.height / 2 + 3 * math.sin(k / 100 * 4 * math.pi);
      if (k == 0) {
        wave.moveTo(x, y);
      } else {
        wave.lineTo(x, y);
      }
    }
    sketch(canvas, partOf(wave, progress), AppColors.turmeric, width: 3);
  }

  @override
  bool shouldRepaint(SketchWave oldDelegate) => oldDelegate.progress != progress;
}
