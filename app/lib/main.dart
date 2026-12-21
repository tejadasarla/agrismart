import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'i18n.dart';
import 'router.dart';
import 'services/settings.dart';
import 'services/startup.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(darkStatusBar);
  await L.init();
  await Settings.init();
  if (!Config.isConfigured) {
    runApp(const _MissingConfig());
    return;
  }
  // Splash first, so its animation starts the moment the app opens; Supabase starts
  // meanwhile and the splash waits for it before moving on.
  runApp(AgriSmartApp());
  await Supabase.initialize(
    url: Config.supabaseUrl,
    publishableKey: Config.supabaseAnonKey,
  );
  supabaseReady.complete();
}

class AgriSmartApp extends StatelessWidget {
  AgriSmartApp({super.key});
  final _router = buildRouter();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
        valueListenable: L.lang,
        builder: (context, lang, _) => MaterialApp.router(
          title: 'AgriSmart AI',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          routerConfig: _router,
        ),
      );
}

class _MissingConfig extends StatelessWidget {
  const _MissingConfig();
  @override
  Widget build(BuildContext context) => const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Supabase settings are missing.\n\nRun:\nflutter run --dart-define-from-file=env.json\n\nSee SETUP.md, step 4.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16),
              ),
            ),
          ),
        ),
      );
}
