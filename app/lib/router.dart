import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'i18n.dart';
import 'screens/advice_screen.dart';
import 'screens/alerts_screen.dart';
import 'screens/ask_screen.dart';
import 'screens/auth_screens.dart';
import 'screens/crop_health_screen.dart';
import 'screens/draw_field_screen.dart';
import 'screens/field_details_screen.dart';
import 'screens/field_scans_screen.dart';
import 'screens/fields_screen.dart';
import 'screens/home_screen.dart';
import 'screens/intercrop_screen.dart';
import 'screens/market_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/scan_result_screen.dart';
import 'screens/scan_screen.dart';
import 'screens/scheme_detail_screen.dart';
import 'screens/schemes_screen.dart';
import 'screens/soil_card_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/weather_screen.dart';
import 'screens/yield_screen.dart';
import 'services/api.dart';
import 'services/startup.dart';
import 'theme.dart';

/// Re-runs the router's redirect whenever the user signs in or out.
class _AuthRefresh extends ChangeNotifier {
  StreamSubscription<AuthState>? _sub;
  _AuthRefresh() {
    // Supabase finishes starting while the splash is on screen.
    supabaseReady.future.then((_) {
      _sub = Supabase.instance.client.auth.onAuthStateChange.listen((_) => notifyListeners());
    });
  }
  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

GoRouter buildRouter() => GoRouter(
      // Every cold start shows the splash, which then picks the next screen.
      initialLocation: '/splash',
      refreshListenable: _AuthRefresh(),
      redirect: (context, state) {
        final loc = state.matchedLocation;
        if (loc == '/splash') return null;
        final signedIn = Supabase.instance.client.auth.currentSession != null;
        if (!L.onboarded && loc != '/onboarding') return '/onboarding';
        const open = {'/onboarding', '/login', '/register'};
        if (!signedIn && !open.contains(loc)) return '/login';
        if (signedIn && (loc == '/login' || loc == '/register')) return '/home';
        return null;
      },
      routes: [
        GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),
        GoRoute(path: '/onboarding', builder: (_, __) => const OnboardingScreen()),
        GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
        GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
        GoRoute(path: '/draw', builder: (_, s) => DrawFieldScreen(editId: s.uri.queryParameters['edit'])),
        GoRoute(path: '/ask', builder: (_, __) => const AskScreen()),
        GoRoute(path: '/market', builder: (_, __) => const MarketScreen()),
        GoRoute(
          path: '/scan-result',
          builder: (_, s) => ScanResultScreen(args: s.extra as ScanResultArgs?),
        ),
        GoRoute(path: '/weather/:fieldId', builder: (_, s) => WeatherScreen(fieldId: s.pathParameters['fieldId']!)),
        GoRoute(path: '/soil/:fieldId', builder: (_, s) => SoilCardScreen(fieldId: s.pathParameters['fieldId']!)),
        GoRoute(path: '/yield/:fieldId', builder: (_, s) => YieldScreen(fieldId: s.pathParameters['fieldId']!)),
        GoRoute(path: '/health/:fieldId', builder: (_, s) => CropHealthScreen(fieldId: s.pathParameters['fieldId']!)),
        GoRoute(path: '/intercrop/:fieldId', builder: (_, s) => IntercropScreen(fieldId: s.pathParameters['fieldId']!)),
        GoRoute(path: '/scans', builder: (_, __) => const FieldScansScreen()),
        GoRoute(path: '/scans/:fieldId', builder: (_, s) => FieldScansScreen(fieldId: s.pathParameters['fieldId']!)),
        GoRoute(path: '/alerts', builder: (_, __) => const AlertsScreen()),
        GoRoute(path: '/scheme/:id', builder: (_, s) => SchemeDetailScreen(id: s.pathParameters['id']!)),
        GoRoute(
          path: '/advice/:fieldId/:type',
          builder: (_, s) => AdviceScreen(fieldId: s.pathParameters['fieldId']!, type: s.pathParameters['type']!),
        ),
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => AppShell(shell: shell),
          branches: [
            StatefulShellBranch(routes: [GoRoute(path: '/home', builder: (_, __) => const HomeScreen())]),
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/fields',
                builder: (_, __) => const FieldsScreen(),
                routes: [
                  GoRoute(path: ':id', builder: (_, s) => FieldDetailsScreen(id: s.pathParameters['id']!)),
                ],
              ),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(path: '/scan', builder: (_, s) => ScanScreen(fieldId: s.uri.queryParameters['field'])),
            ]),
            StatefulShellBranch(routes: [GoRoute(path: '/schemes', builder: (_, __) => const SchemesScreen())]),
            StatefulShellBranch(routes: [GoRoute(path: '/me', builder: (_, __) => const ProfileScreen())]),
          ],
        ),
      ],
    );

/// Bottom bar from the design: four tabs plus a raised turmeric Scan button.
class AppShell extends StatelessWidget {
  final StatefulNavigationShell shell;
  const AppShell({super.key, required this.shell});

  void _go(int i) {
    if (i == 0) Api.homeRefresh.value++; // Home always shows fresh data
    shell.goBranch(i, initialLocation: i == shell.currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: L.lang,
      builder: (context, _, __) => Scaffold(
        extendBody: true, // page shows through the glass bar
        body: shell,
        bottomNavigationBar: _BottomBar(index: shell.currentIndex, onTap: _go),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  const _BottomBar({required this.index, required this.onTap});

  // The bar floats over the page (Scaffold.extendBody), so pages scroll behind
  // the frosted glass instead of stopping at a solid band.
  static const _barHeight = 72.0;
  static const _ring = 70.0;
  static const _lift = 32.0; // how far the Scan button rises above the bar

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).padding.bottom;
    return SizedBox(
      height: _barHeight + _lift + inset,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Container(
                  height: _barHeight + inset,
                  padding: EdgeInsets.only(bottom: inset + 6, left: 4, right: 4),
                  decoration: const BoxDecoration(
                    color: Color(0xC7FFFFFF), // white at ~78%, frosted
                    border: Border(top: BorderSide(color: Color(0x99DCDED6))),
                  ),
                  child: Row(children: [
                    _tab(0, Icons.home_outlined, L.t('home')),
                    _tab(1, Icons.grid_view_outlined, L.t('fields')),
                    _scanLabel(),
                    _tab(3, Icons.description_outlined, L.t('schemes')),
                    _tab(4, Icons.person_outline, L.t('me')),
                  ]),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Center(child: _scanButton()),
          ),
        ],
      ),
    );
  }

  /// Turmeric button sitting in a ring of frosted glass.
  Widget _scanButton() => GestureDetector(
        onTap: () => onTap(2),
        child: ClipOval(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Container(
              width: _ring,
              height: _ring,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0x8CFFFFFF),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xD9FFFFFF), width: 1.2),
              ),
              child: Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: AppColors.turmeric,
                  shape: BoxShape.circle,
                  border: index == 2 ? Border.all(color: AppColors.ink, width: 2) : null,
                  boxShadow: const [
                    BoxShadow(color: Color(0x55B8860B), blurRadius: 8, offset: Offset(0, 3)),
                  ],
                ),
                child: const Icon(Icons.center_focus_weak, color: AppColors.ink, size: 28),
              ),
            ),
          ),
        ),
      );

  /// "Scan" text in the middle slot, lined up with the other tab labels.
  Widget _scanLabel() {
    final color = index == 2 ? AppColors.ink : const Color(0xFF5B665F);
    return Expanded(
      child: InkWell(
        onTap: () => onTap(2),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(height: 32), // same height as bar + icon in _tab
            Text(
              L.t('scan'),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tab(int i, IconData icon, String label) {
    final active = index == i;
    final color = active ? AppColors.ink : const Color(0xFF5B665F);
    return Expanded(
      child: InkWell(
        onTap: () => onTap(i),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 20,
              height: 3,
              decoration: BoxDecoration(
                color: active ? AppColors.turmeric : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 3),
            Icon(icon, color: color),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
            ),
          ],
        ),
      ),
    );
  }
}
