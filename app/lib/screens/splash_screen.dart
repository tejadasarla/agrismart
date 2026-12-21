import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../i18n.dart';
import '../services/api.dart';
import '../services/startup.dart';
import '../theme.dart';
import '../widgets/doodles.dart';

/// Shown every time the app starts: hand-drawn farm doodles draw themselves in around
/// the logo. Moves on after a short pause, or on tap:
/// first launch -> intro pages, signed in -> home, otherwise -> login.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  bool _left = false;
  bool _started = false;
  final _drawn = Completer<void>();
  // Doodles draw in, the logo pops, the name and tagline fade up.
  late final _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  // Once drawn, the doodles float and sway until the next screen is ready.
  late final _float = AnimationController(vsync: this, duration: const Duration(seconds: 3));
  late final _motion = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));

  @override
  void initState() {
    super.initState();
    _intro.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      if (!_drawn.isCompleted) _drawn.complete();
      // Start floating once everything is drawn (not on phones with animations turned off).
      if (_float.isAnimating) _motion.forward();
    });
    _waitThenGo();
  }

  // Leave when the doodles are drawn and Home's data has loaded, so Home opens ready.
  // At most 10 s on a slow connection; then Home finishes loading itself.
  Future<void> _waitThenGo() async {
    try {
      await supabaseReady.future;
      await Api.warmUpHome().timeout(const Duration(seconds: 10));
    } catch (_) {
      // Slow or offline: Home shows its own loading and retry.
    }
    // The whole drawing, then a moment of floating doodles.
    await _drawn.future;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    _continue();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Phones set to reduce motion get the finished picture straight away.
    if (MediaQuery.of(context).disableAnimations) {
      _intro.value = 1;
      return;
    }
    // Start only once the first frame is really on screen and the phone has settled,
    // so the drawing isn't already half done when it first appears.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;
      _intro.forward();
      _float.repeat();
    });
  }

  @override
  void dispose() {
    _intro.dispose();
    _float.dispose();
    _motion.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    if (_left) return;
    _left = true;
    await supabaseReady.future; // a tap can come before Supabase is ready
    if (!mounted) return;
    // Signed in: straight to Home. Signed out (new install or after logout):
    // all three intro screens, starting with Choose language, then login.
    final signedIn = Supabase.instance.client.auth.currentSession != null;
    context.go(signedIn ? '/home' : '/onboarding');
  }

  // Share of the intro animation between [from] and [to], eased.
  double _part(double from, double to, [Curve curve = Curves.easeOut]) =>
      curve.transform(((_intro.value - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: lightStatusBar,
      child: Scaffold(
        backgroundColor: AppColors.soil,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _continue,
          child: AnimatedBuilder(
            animation: Listenable.merge([_intro, _float, _motion]),
            builder: (context, _) {
              final text = _part(0.35, 0.85);
              return Stack(children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: DoodlePainter(
                      splashDoodles,
                      progress: _intro.value,
                      float: _float.value,
                      motion: _motion.value,
                    ),
                  ),
                ),
                SafeArea(
                  child: SizedBox(
                    width: double.infinity,
                    child: Column(children: [
                      const Spacer(flex: 6),
                      SizedBox(
                        width: 140,
                        height: 140,
                        child: Stack(alignment: Alignment.center, children: [
                          Positioned.fill(child: CustomPaint(painter: SketchRing(_part(0.15, 0.75)))),
                          Transform.scale(
                            scale: 0.4 + 0.6 * _part(0, 0.55, Curves.elasticOut),
                            child: const _Logo(size: 84),
                          ),
                        ]),
                      ),
                      const SizedBox(height: 16),
                      Opacity(
                        opacity: text,
                        child: Transform.translate(
                          offset: Offset(0, 12 * (1 - text)),
                          child: Column(children: [
                            const Text(
                              'AgriSmart AI',
                              style: TextStyle(
                                fontFamily: AppFonts.heading,
                                fontSize: 34,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            SizedBox(
                              width: 220,
                              height: 12,
                              child: CustomPaint(painter: SketchWave(_part(0.45, 0.95))),
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Advice for your field,\nnot just your district.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 17, color: Color(0xFFF4F1E6), height: 1.3),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'आपके खेत के लिए सलाह',
                              style: TextStyle(fontSize: 15, color: AppColors.turmeric),
                            ),
                          ]),
                        ),
                      ),
                      const Spacer(flex: 8),
                      Opacity(
                        opacity: text,
                        child: Text(
                          L.t('tapToContinue'),
                          style: const TextStyle(
                            color: AppColors.turmeric,
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        L.t('splashNote'),
                        style: const TextStyle(color: AppColors.onSoilMuted, fontSize: 13),
                      ),
                      const SizedBox(height: 16),
                    ]),
                  ),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  final double size;
  const _Logo({required this.size});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: AppColors.turmeric,
          borderRadius: BorderRadius.circular(size * 0.28),
        ),
        child: Icon(Icons.eco, size: size * 0.55, color: AppColors.soil),
      );
}

/// Simple field outline with corner dots, used as an illustration.
class FieldSketch extends CustomPainter {
  final bool dark;
  FieldSketch({required this.dark});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final pts = [
      Offset(w * 0.22, h * 0.25),
      Offset(w * 0.70, h * 0.15),
      Offset(w * 0.80, h * 0.72),
      Offset(w * 0.30, h * 0.82),
    ];
    final path = Path()..addPolygon(pts, true);
    canvas.drawPath(
      path,
      Paint()..color = AppColors.turmeric.withValues(alpha: dark ? 0.12 : 0.28),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.turmeric
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    for (final p in pts) {
      canvas.drawCircle(p, 7, Paint()..color = Colors.white);
      canvas.drawCircle(p, 4, Paint()..color = AppColors.turmeric);
    }
  }

  @override
  bool shouldRepaint(covariant FieldSketch old) => old.dark != dark;
}
