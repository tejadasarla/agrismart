import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../i18n.dart';
import '../theme.dart';

/// Shown every time the app starts. Moves on after a short pause, or on tap:
/// first launch -> intro pages, signed in -> home, otherwise -> login.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Timer? _timer;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 2200), _continue);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _continue() {
    if (_left || !mounted) return;
    _left = true;
    // Signed in: straight to Home. Signed out (new install or after logout):
    // all three intro screens, starting with Choose language, then login.
    final signedIn = Supabase.instance.client.auth.currentSession != null;
    context.go(signedIn ? '/home' : '/onboarding');
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: lightStatusBar,
      child: Scaffold(
        backgroundColor: AppColors.soil,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _continue,
          child: SafeArea(
            child: SizedBox(
              width: double.infinity,
              child: Column(
                children: [
                  const Spacer(flex: 2),
                  const _Logo(size: 84),
                  const SizedBox(height: 20),
                  const Text(
                    'AgriSmart AI',
                    style: TextStyle(
                      fontFamily: AppFonts.heading,
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 6),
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
                  const Spacer(flex: 2),
                  SizedBox(
                    height: 150,
                    width: 260,
                    child: CustomPaint(painter: FieldSketch(dark: true)),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    L.t('tapToContinue'),
                    style: const TextStyle(
                      color: AppColors.turmeric,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    L.t('splashNote'),
                    style: const TextStyle(color: AppColors.onSoilMuted, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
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
