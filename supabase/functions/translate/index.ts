// POST { language: "te", strings: { key: "English text", ... } }  (at most 80 strings a call)
// Translates the app's screen text with Gemini so the farmer can use their own language.
// The phone keeps the result, so each language is translated once per phone.
// Open before login too: the language is picked on the first intro screen.
import { corsHeaders, errorResponse, HttpError, json, readJson } from "../_shared/http.ts";
import { gemini, LANGUAGE_NAME } from "../_shared/gemini.ts";

const MAX_STRINGS = 80;
const MAX_LENGTH = 600; // longest screen text is about 450 characters

const SCHEMA = {
  type: "OBJECT",
  properties: {
    items: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: { key: { type: "STRING" }, text: { type: "STRING" } },
        required: ["key", "text"],
      },
    },
  },
  required: ["items"],
};

const system = (language: string) => `You translate the screen text of AgriSmart AI, a farming app for Indian farmers, from English into ${language}.
Rules:
- Use simple, everyday ${language} that a farmer in a village understands. Short words, no formal or literary style.
- Keep every {placeholder} exactly as written, for example {n}, {crop}, {date}.
- Keep names, codes and units as they are: AgriSmart, Gemini, PMFBY, PM-KISAN, KCC, e-NAM, Open-Meteo, MapTiler, OpenStreetMap, Kaggle, PlantVillage, Agmarknet, data.gov.in, ET₀, pH, EC, N, P, K, kg/ha, ppm, mm, km/h, °C, %, ₹.
- Keep symbols such as ·, ✓, –, … and line breaks.
- Text that is already in an Indian script (like "हिन्दी" or "Language · भाषा") stays as it is, except English words in it.
- Return every key you were given, with the same key.`;

const placeholders = (s: string) => (s.match(/\{\w+\}/g) ?? []).sort().join(",");

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const body = await readJson(req);
    const code = String(body.language ?? "");
    const language = LANGUAGE_NAME[code];
    if (!language || code === "en") throw new HttpError(400, "Unknown language.");
    const strings = (body.strings ?? {}) as Record<string, unknown>;
    const entries = Object.entries(strings)
      .filter(([, v]) => typeof v === "string" && v.length <= MAX_LENGTH) as [string, string][];
    if (entries.length === 0) return json({ strings: {} });
    if (entries.length > MAX_STRINGS) throw new HttpError(413, `Send at most ${MAX_STRINGS} strings at a time.`);

    let out: { items: { key: string; text: string }[] };
    try {
      out = await gemini(system(language), [{ text: JSON.stringify(Object.fromEntries(entries)) }], SCHEMA);
    } catch (e) {
      console.error("Gemini translate failed", e);
      throw new HttpError(503, "Translation is busy right now. Please try again in a minute.");
    }

    // Keep only answers for keys we sent whose {placeholders} survived; the app uses English for the rest.
    const source = new Map(entries);
    const result: Record<string, string> = {};
    for (const item of out.items ?? []) {
      const english = source.get(item.key);
      const text = item.text?.trim();
      if (english === undefined || !text) continue;
      if (placeholders(english) !== placeholders(text)) continue;
      result[item.key] = text;
    }
    return json({ strings: result });
  } catch (e) {
    return errorResponse(e);
  }
});
