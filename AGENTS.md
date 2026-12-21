# AgriSmart AI - notes for coding agents

Farm advisory app for small farmers in Telangana/AP. B.Tech major project.
Read `README.md` for the overview and `SETUP.md` for setup steps.

## Layout

- `app/` - Flutter app (Android). Entry `lib/main.dart`, routes in `lib/router.dart`.
- `app/lib/services/api.dart` - the only place that talks to Supabase.
- `supabase/migrations/` - database schema and row-level security.
- `supabase/seed.sql` - schemes, scheme dates, sample fertilizer doses, sample prices.
- `supabase/functions/` - Deno edge functions: `weather`, `advise`, `diagnose`;
  shared code in `_shared/`.
- `ml/` - trained models and training scripts. Do not retrain unless asked.

## Commands

Run from `app/` unless noted.

- Run: `flutter run --dart-define-from-file=env.json`
- Tests: `flutter test`
- Analyze: `flutter analyze`
- Format: `dart format lib test`
- Deploy functions (from project root): `npx supabase functions deploy`
- Apply a new migration (from project root): `npx supabase db push`

## Rules

- Never put the Gemini API key (or any secret) in the app. It lives in
  Supabase secrets and is used only inside edge functions.
- `app/env.json` holds the public keys and is git-ignored. Don't commit it.
- Schema changes go in a new file in `supabase/migrations/`
  (`YYYYMMDDHHMMSS_name.sql`). Never edit an applied migration.
- Every new table needs RLS enabled and a policy limiting rows to `auth.uid()`.
- Advice numbers come from rules in `_shared/agronomy.ts` and the crop model.
  Gemini only rewrites them in plain language; it must not invent numbers.
- Keep English and Hindi in sync: add every new key to both maps in `lib/i18n.dart`.
- Use the colours in `lib/theme.dart` (`AppColors`) and the shared widgets in
  `lib/widgets/common.dart` (AppCard, HeroCard, Pill, StatTile, AsyncView).
- Avoid deprecated Flutter APIs. Use `LabeledDropdown` instead of
  `DropdownButtonFormField`, `withValues(alpha:)` instead of `withOpacity`.

## Design

- The design is "black soil + turmeric": colours in `AppColors`, headings in
  Bricolage (`AppFonts.heading`), body text in Hind (covers Hindi).
- Screen titles use `PageTitle('key')`, which adds the other language underneath.
- Main buttons use `L.both('key')`, e.g. "Continue · आगे बढ़ें".
- The app is Flutter only. Do not build screens in React or any web framework.

## Code style

- Plain, readable code. Short names that say what things are.
- Comments only where the reason isn't obvious. No banner comments.
- Small widgets and functions; split a screen into private widgets when it grows.
- Format with `dart format` before finishing.
- Match the existing patterns in nearby files.

## Leaf check

- `lib/services/leaf_model.dart` runs `assets/models/leaf_model.tflite`
  (input 224x224 RGB floats 0-255, centre-cropped; 38 PlantVillage classes).
  Only maize, tomato and potato are covered; other crops go to Gemini only.
- `lib/screens/scan_screen.dart` -> uploads photos to the `leaf-images`
  bucket (`<user id>/<timestamp>/<n>.jpg`) -> `diagnose` function ->
  `scan_result_screen.dart`. Without internet it shows the phone result.
- Each saved check keeps its `field_id`. `field_scans_screen.dart` (route
  `/scans/:fieldId`, opened from Field details) lists one field's checks with
  photos and compares the two newest clear checks (`scanTrend` in `models.dart`).

## Not built (future scope)

- Soil Health Card entry, notifications, market prices screen, expert portal.
