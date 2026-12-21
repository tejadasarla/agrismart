# AgriSmart AI — setup checklist (Milestone 1)

Everything here is free. Do the parts in order. Total time: about 2–3 hours the first time (most of it is installing Flutter and Android Studio).

When something fails, copy the **full red error text** and send it to Claude. Don't retype it.

---

## Part A — Create 3 free accounts (15 min)

| # | Account | What to copy | Where it goes |
|---|---------|--------------|---------------|
| 1 | **Supabase** — supabase.com → New project. Region: **Mumbai (ap-south-1)**. Save the database password somewhere safe. | Project URL and the **Publishable key** (Project Settings → API Keys). The older "anon" key also works. | `app/env.json` |
| 2 | **Google AI Studio** — aistudio.google.com → Get API key | Gemini API key | Supabase secret (Part C). **Never put it in the app.** |
| 3 | **MapTiler** — maptiler.com → sign up (free plan) | API key (Account → Keys) | `app/env.json` |

## Part B — Install tools (60–90 min)

1. **Flutter SDK** (stable): docs.flutter.dev/get-started/install → Windows → Android. Unzip it to a path **without spaces**, e.g. `C:\src\flutter`, and add `C:\src\flutter\bin` to PATH.
2. **Android Studio**: install it, then in SDK Manager install the Android SDK, Command-line Tools and an emulator (Pixel, recent Android). A real phone with USB debugging also works and is faster.
3. Run `flutter doctor` and fix everything it marks with ✗ for Android (run `flutter doctor --android-licenses` and accept).
4. **Node.js LTS** (nodejs.org). We use it only to run the Supabase CLI with `npx` (no separate install).
5. **VS Code** with the Flutter extension (or use Android Studio).
6. **Git**, then put this folder in a GitHub repo so the team works on one copy.

## Part C — Backend: database + server functions (20 min)

Open a terminal in `D:\major project` (the folder with `app\` and `supabase\` inside). In VS Code: File → Open Folder → `D:\major project`, then Terminal → New Terminal.

```bash
npx supabase login
npx supabase init          # answer N to the VS Code / Deno questions
npx supabase link --project-ref YOUR-PROJECT-REF   # the ref is the part before .supabase.co in your URL; enter the DB password
npx supabase db push       # creates all tables, security rules and storage buckets
```

**Load the starting data:** Supabase dashboard → SQL Editor → New query → paste everything from `supabase/seed.sql` → Run. This adds the 10 government schemes, scheme dates, sample fertilizer doses and sample market prices.

**Add the Gemini key and deploy the 3 server functions:**

```bash
npx supabase secrets set GEMINI_API_KEY=PASTE_KEY_HERE GEMINI_MODEL=gemini-3.5-flash-lite
npx supabase functions deploy --no-verify-jwt
```

`--no-verify-jwt` is needed on new Supabase projects (new API keys). Each function still checks the signed-in user itself.

`gemini-3.5-flash-lite` is on the free tier and reads photos (needed for the leaf check). Older models such as `gemini-2.5-flash` return "not available to new users"; the functions then fall back to `gemini-3.5-flash-lite` automatically. If Gemini ever fails, the app still shows the rule result with a plain-text explanation.

**Turn off email confirmation while developing:** dashboard → Authentication → Sign In / Providers → Email → turn off "Confirm email" → Save. (Turn it back on before a public release.)

**Check:** Table Editor shows `profiles, fields, soil_tests, weather_cache, advisories, disease_scans, fertilizer_rules, market_prices, schemes, scheme_events, farmer_schemes, notifications, device_tokens`. Edge Functions shows `weather`, `advise`, `diagnose`.

## Part D — Run the app (20 min)

```bash
cd app
flutter create . --project-name agrismart --org com.agrismart --platforms android
```

This only adds the `android/` folder and a few config files. It does not touch `lib/`.

**1. Android permissions.** Open `app/android/app/src/main/AndroidManifest.xml`:

Paste these 3 lines just above `<application`:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>
```

Inside the existing `<queries>` block near the bottom, add (lets the scheme "Open official site" button work):

```xml
<intent>
    <action android:name="android.intent.action.VIEW"/>
    <data android:scheme="https"/>
</intent>
```

**2. Your keys.** Copy `env.example.json` to `env.json` (Windows: `copy env.example.json env.json`, Mac/Linux: `cp env.example.json env.json`) and fill in the 3 values from Part A. `env.json` is in `.gitignore`: don't commit it.

**3. Run:**

```bash
flutter pub get
flutter test
flutter run --dart-define-from-file=env.json
```

If `flutter pub get` complains about versions, run `flutter pub upgrade --major-versions` and try again.
If the build says the Android `minSdk` is too low (the leaf model package may need a newer one), open `app/android/app/build.gradle.kts` (or `build.gradle`) and set `minSdk = 26`.

To run with **F5** in VS Code: copy the folder `tools\vscode` to `.vscode` in `D:\major project` (so you get `.vscode\launch.json`). It passes `env.json` for you and formats files when you save.

If the satellite map stays grey: in MapTiler, open the Satellite map → copy its "Raster XYZ tiles" URL, replace your key in it with `{key}`, and add it to `env.json` as `"MAP_TILE_URL"`.

## Part E — Test that Milestone 1 works (15 min)

Tick each one on a real phone or the emulator (set the emulator's location to your village in Extended controls → Location):

- [ ] Pick a language → register → you land on Home
- [ ] Fields → Add field → tap **My location** → tap 4+ corners → acres look right → save with crop **rice**, season **rabi**
- [ ] Home shows weather and today's irrigation decision
- [ ] Crop advice, Fertilizer and Irrigation screens all open and show numbers + an explanation
- [ ] Schemes: central + Telangana schemes listed; set PM-KISAN to "Applied"; it appears under Tracking
- [ ] Me → switch to हिन्दी → menus and advice text change
- [ ] Scan: pick **Tomato**, photograph a tomato leaf (or a leaf photo on another screen) → the result shows the phone model's % and Gemini's opinion, with steps
- [ ] Turn on airplane mode → scan a tomato leaf again → you still get the phone model's result
- [ ] Scan: pick **Rice** → it says "Online check only" and still returns Gemini's opinion
- [ ] Log out → log in again → your field is still there
- [ ] Supabase Table Editor: your row is in `fields`, `advisories` has entries, `disease_scans` has your scans; Storage → `leaf-images` has the photos

## Part F — Satellite crop health (optional, 15 min)

The **Crop health (satellite)** screen (Field details → Crop health) shows Sentinel-2 greenness (NDVI) for the field, weak patches and the season's trend. The pictures come free from the Copernicus Data Space Ecosystem (CDSE): 10 000 requests and 10 000 processing units a month, about 2 units per field refresh, cached for 2 days.

1. Make a free account at https://dataspace.copernicus.eu (Register).
2. Open the Sentinel Hub dashboard: https://shapps.dataspace.copernicus.eu/dashboard → **User settings** → **OAuth clients** → **Create**. Give it a name (e.g. `agrismart`), pick **Never expire**, and click Create. Copy the **client ID** and **client secret** right away: the secret is shown only once.
3. Supabase dashboard → **Edge Functions** → **Secrets** → add `CDSE_CLIENT_ID` and `CDSE_CLIENT_SECRET` with those values. (Don't paste them into chat or commit them.)
4. From `D:\major project`:

```bash
npx supabase db push                                         # adds the crop_health table
npx supabase functions deploy crop-health --no-verify-jwt
```

**Check:** open a field → **Crop health (satellite)**. The first load takes 5–15 seconds.

## What's built vs. what's next

**Built:** login, onboarding, English/Hindi, field drawing on satellite map with acres, field list/details/edit/delete, 7-day weather, irrigation, crop recommendation (trained model), fertilizer plan, scheme list + personal tracker with dates, and the **leaf check** (phone model for maize/tomato/potato, works offline; Gemini second opinion for every crop; history of past checks). Server: database with row-level security, `weather` (cached), `advise` (rules + Gemini explanation), `diagnose` (phone model + Gemini fusion).

**Future scope (for the report):** Soil Health Card entry, scheme deadline notifications, market prices, expert/admin web portal, Telugu, offline cache of advice.

## Known limits (say these honestly in your report)

- Fertilizer doses in `seed.sql` are **samples**. Get each crop's dose checked by PJTSAU or your agriculture officer before showing farmers.
- The leaf model was trained on PlantVillage (lab-style photos). Only maize, tomato and potato are covered; rice, cotton, groundnut and chilli use Gemini only, marked "Not sure". Field photos will score lower than the 94% test accuracy.
- The crop model's dataset has no groundnut or wheat, and its "rainfall" input is approximated with the last 30 days of rain.
- Scheme details were checked on 2 Dec 2026; recheck before your demo.
- Phone-number OTP login needs a paid SMS provider, so this build uses email + password.
- Crop health uses Sentinel-2 at 10 m per pixel, so a 1-acre field is only about 40 squares, and clouds hide fields for weeks in the monsoon. "Weak patches" means weaker than the rest of the same field (NDVI 0.1 below its average); it shows where to look, not why.
