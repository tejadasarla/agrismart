# AgriSmart AI

Field-level farm advice for small farmers: draw your field on a satellite map, get weather, irrigation, crop and fertilizer advice in English or Hindi, check sick leaves with a photo, and track the government schemes you qualify for.

B.Tech major project, CVR College of Engineering. **Start with [SETUP.md](SETUP.md).**

## Folder layout

```
app/                      Flutter app (Android)
  assets/models/          leaf disease model (TFLite) + labels
  lib/
    main.dart             start-up, Supabase init
    router.dart           all screens and the bottom bar
    config.dart           keys from env.json
    i18n.dart             English / Hindi text
    geo.dart              field area, perimeter, centroid (shoelace formula)
    models.dart           FarmField + dropdown choices
    services/api.dart     every call to Supabase
    services/leaf_model.dart  runs the leaf disease model on the phone
    screens/              onboarding, login, home, fields, draw, field details,
                          weather, advice, schemes, profile, leaf check + result
    widgets/              shared cards, pills, field form
  test/                   unit tests (run: flutter test)
supabase/
  migrations/             tables, row-level security, storage buckets
  seed.sql                schemes, scheme dates, sample fertilizer doses, sample prices
  functions/
    weather/              7-day forecast + 30 days of past rain (Open-Meteo), cached 60 min
    advise/               crop / fertilizer / irrigation: rules + model, explained by Gemini
    diagnose/             leaf photo check: on-phone model result + Gemini vision
    _shared/              agronomy rules, crop model, weather, Gemini, auth helpers
ml/
  crop/                   trained crop model + accuracy figures
  leaf/                   trained leaf disease model (TFLite) + labels
  scripts/                training scripts
```

## How a piece of advice is made

1. The app sends the field id to the `advise` function.
2. The function loads the field, its latest Soil Health Card (if any) and the weather.
3. Rules and the trained crop model compute the numbers (kg of urea, mm of water, crop ranking).
4. Gemini rewrites those numbers as short advice in the farmer's language. It is told never to invent numbers; if it fails, a plain template is used.
5. The result is saved in `advisories` (one per field, type and language per day) so repeat visits are instant and free.

## Stack (all free tiers)

Flutter · Supabase (Postgres, Auth, Storage, Edge Functions) · Open-Meteo · Gemini API · MapTiler satellite tiles · scikit-learn Random Forest (exported to JS) · TensorFlow Lite / LiteRT (leaf model, runs on the phone)
