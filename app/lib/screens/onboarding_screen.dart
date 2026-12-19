import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../i18n.dart';
import '../theme.dart';
import '../widgets/language_picker.dart';
import 'splash_screen.dart' show FieldSketch;

/// Three intro pages shown after the splash on every cold start: language, draw your
/// field, what you get. No skipping; the phone's back button steps back a page.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _step = 1;

  Future<void> _finish(String route) async {
    await L.setOnboarded();
    if (mounted) context.go(route);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: L.lang,
      builder: (context, lang, _) {
        final signedIn = Supabase.instance.client.auth.currentSession != null;
        return PopScope(
          canPop: _step == 1,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _step > 1) setState(() => _step--);
          },
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: darkStatusBar,
            child: Scaffold(
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        for (var i = 1; i <= 3; i++)
                          Container(
                            width: 26,
                            height: 4,
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: i <= _step ? AppColors.turmeric : AppColors.line,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        const Spacer(),
                        // Same height as before, so the pages don't shift.
                        SizedBox(
                          height: 48,
                          child: _step > 1
                              ? IconButton(
                                  tooltip: 'Back',
                                  onPressed: () => setState(() => _step--),
                                  icon: const Icon(Icons.arrow_back, color: AppColors.muted),
                                )
                              : null,
                        ),
                      ]),
                      const SizedBox(height: 8),
                      Expanded(
                        child: switch (_step) {
                          1 => _LanguagePage(lang: lang),
                          2 => const _DrawPage(),
                          _ => const _AdvicePage(),
                        },
                      ),
                      const SizedBox(height: 12),
                      if (_step < 3)
                        FilledButton(
                          onPressed: () => setState(() => _step++),
                          child: Text(L.both(_step == 1 ? 'continue' : 'next')),
                        )
                      else if (signedIn)
                        FilledButton(
                          onPressed: () => _finish('/home'),
                          child: Text(L.both('continue')),
                        )
                      else ...[
                        FilledButton(
                          onPressed: () => _finish('/register'),
                          child: Text(L.t('createMyAccount')),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: () => _finish('/login'),
                          child: Text(L.t('iHaveAccount')),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Heading extends StatelessWidget {
  final String textKey;
  const _Heading(this.textKey);

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L.t(textKey),
            style: const TextStyle(
              fontFamily: AppFonts.heading,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
          if (L.alt(textKey).isNotEmpty)
            Text(
              L.alt(textKey),
              style: const TextStyle(fontSize: 15, color: AppColors.muted),
            ),
        ],
      );
}

class _LanguagePage extends StatelessWidget {
  final String lang;
  const _LanguagePage({required this.lang});

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        Container(
          width: 52,
          height: 52,
          alignment: Alignment.centerLeft,
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: AppColors.turmericSoft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.translate, color: AppColors.ink),
          ),
        ),
        const SizedBox(height: 16),
        const _Heading('chooseLanguage'),
        const SizedBox(height: 6),
        Text(L.t('langNote'), style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: 18),
        _LangOption(
          code: 'en',
          badge: 'Aa',
          title: 'English',
          sample: 'Hello, farmer',
          selected: lang == 'en',
        ),
        const SizedBox(height: 10),
        _LangOption(
          code: 'te',
          badge: 'అ',
          title: 'తెలుగు',
          sample: 'నమస్కారం, రైతన్నా',
          selected: lang == 'te',
        ),
        const SizedBox(height: 10),
        _LangOption(
          code: 'hi',
          badge: 'अ',
          title: 'हिन्दी',
          sample: 'नमस्ते, किसान भाई',
          selected: lang == 'hi',
        ),
        const SizedBox(height: 18),
        Text(
          '${L.t('moreLanguages')} · ${L.t('aiTranslated')}',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.muted),
        ),
        const SizedBox(height: 8),
        LanguageGrid(selected: lang, languages: L.languages.skip(3).toList()),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _LangOption extends StatelessWidget {
  final String code, badge, title, sample;
  final bool selected;

  const _LangOption({
    required this.code,
    required this.badge,
    required this.title,
    required this.sample,
    required this.selected,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => switchLanguage(context, code),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? AppColors.turmeric : AppColors.line,
            width: selected ? 3 : 1.5,
          ),
        ),
        child: Row(children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFEEF0EA),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              badge,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                Text(sample, style: const TextStyle(fontSize: 14, color: AppColors.muted)),
              ],
            ),
          ),
          if (selected) const Icon(Icons.check_circle, color: AppColors.ink),
        ]),
      ),
    );
  }
}

class _DrawPage extends StatelessWidget {
  const _DrawPage();

  @override
  Widget build(BuildContext context) {
    Widget chip(String key) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.line),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.check, size: 16, color: AppColors.good),
            const SizedBox(width: 4),
            Text(L.t(key), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
          ]),
        );

    return ListView(
      children: [
        Container(
          height: 240,
          decoration: BoxDecoration(
            color: const Color(0xFF3D5A3A),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Stack(children: [
            Positioned.fill(child: CustomPaint(painter: FieldSketch(dark: false))),
            Positioned(
              right: 16,
              bottom: 16,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.turmeric,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '2.75 acres',
                      style: TextStyle(
                        fontFamily: AppFonts.heading,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text('measured for you', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 20),
        const _Heading('drawOnce'),
        const SizedBox(height: 8),
        Text(
          L.t('drawOnceBody'),
          style: const TextStyle(fontSize: 15.5, height: 1.4, color: Color(0xFF3D4A42)),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [chip('areaInAcres'), chip('plotWeather')]),
      ],
    );
  }
}

class _AdvicePage extends StatelessWidget {
  const _AdvicePage();

  @override
  Widget build(BuildContext context) {
    Widget item(IconData icon, Color bg, String title, String sub) => Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.line),
          ),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
              child: Icon(icon, color: AppColors.ink),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(L.t(title), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  Text(L.t(sub), style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                ],
              ),
            ),
          ]),
        );

    return ListView(
      children: [
        const _Heading('adviceKnows'),
        const SizedBox(height: 18),
        item(Icons.water_drop_outlined, AppColors.goodSoft, 'obWater', 'obWaterSub'),
        item(Icons.center_focus_weak, AppColors.turmericSoft, 'obScan', 'obScanSub'),
        item(Icons.event_outlined, AppColors.warnSoft, 'obSchemes', 'obSchemesSub'),
        const SizedBox(height: 6),
        Text(L.t('obNote'), style: const TextStyle(fontSize: 13, color: AppColors.muted)),
      ],
    );
  }
}
