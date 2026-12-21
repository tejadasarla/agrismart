// POST { field_id, type: "crop" | "fertilizer" | "irrigation" | "yield", language?: "en" | "hi" }
// Runs the model or rule, asks Gemini to explain it in the farmer's language, stores and returns the advice.
import { adminClient, corsHeaders, errorResponse, HttpError, json, readJson, requireUser } from "../_shared/http.ts";
import { getWeather } from "../_shared/weather.ts";
import { desDistrict } from "../_shared/districts.ts";
import { gemini, LANGUAGE_NAME, pickLanguage } from "../_shared/gemini.ts";
import {
  COMMODITY, type FertRule, type Field, fertilizerPlan, irrigationAdvice, type LocalYields, recommendCrop, seasonFor,
  type SoilTest, yieldEstimate,
} from "../_shared/agronomy.ts";

const TYPES = ["crop", "fertilizer", "irrigation", "yield"] as const;
// Bump when a rule changes so today's saved advice isn't reused.
const CURRENT_RULES: Partial<Record<AdviceType, string>> & { yield: string } = { yield: "yield-des-v1" };
type AdviceType = typeof TYPES[number];

interface Explanation { title: string; summary: string; reasons: string[]; caution: string }

const SCHEMA = {
  type: "OBJECT",
  properties: {
    title: { type: "STRING", description: "The decision in under 8 words" },
    summary: { type: "STRING", description: "One or two short sentences" },
    reasons: { type: "ARRAY", items: { type: "STRING" }, description: "3 to 5 short reasons" },
    caution: { type: "STRING", description: "One honest limitation, or empty" },
  },
  required: ["title", "summary", "reasons", "caution"],
};

const SYSTEM = `You explain farm advice to small farmers in India.
Rules:
- Use ONLY the numbers and facts in the input JSON. Never invent numbers, doses, prices or percentages.
- Write for a farmer: short sentences, everyday words, no jargon.
- Reply in the language named in "language".
- If "used_soil_card" is false or data is missing, say the advice is less certain and suggest a free Soil Health Card test.
- Never claim certainty. For fertilizer, remind them to confirm doses with the local agriculture officer.`;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const { supabase, user } = await requireUser(req);
    const body = await readJson(req);
    const fieldId = String(body.field_id ?? "");
    const type = String(body.type ?? "") as AdviceType;
    const language = pickLanguage(body.language);
    if (!fieldId) throw new HttpError(400, "field_id is required.");
    if (!TYPES.includes(type)) throw new HttpError(400, `type must be one of ${TYPES.join(", ")}.`);

    // The newest Soil Health Card the farmer confirmed for this field.
    const { data: soilRows } = await supabase.from("soil_tests").select("*")
      .eq("field_id", fieldId).eq("confirmed_by_farmer", true).order("created_at", { ascending: false }).limit(1);
    const soil = (soilRows?.[0] ?? null) as (SoilTest & { created_at?: string }) | null;

    // One advice per field, type and language per day keeps us inside the free Gemini limits.
    const since = new Date(); since.setUTCHours(0, 0, 0, 0);
    const { data: recent } = await supabase.from("advisories").select("*")
      .eq("field_id", fieldId).eq("type", type).eq("language", language)
      .gte("created_at", since.toISOString()).order("created_at", { ascending: false }).limit(1);
    // Reuse today's advice, but not a plain template saved while Gemini was down,
    // and not one written before a new soil card was added.
    const newerSoil = Boolean(soil?.created_at && recent?.length && soil.created_at > recent[0].created_at);
    // Advice made by an older version of the rules (e.g. sample yields) is made again.
    const sameRules = !CURRENT_RULES[type] || recent?.[0]?.model_version === CURRENT_RULES[type];
    if (recent?.length && body.refresh !== true && recent[0].result?.explained_by === "gemini" && !newerSoil && sameRules) {
      return json({ ...recent[0].result, cached: true });
    }

    const { data: saved, error } = await supabase.from("fields").select("*").eq("id", fieldId).single();
    if (error || !saved) throw new HttpError(404, "Field not found.");
    // The season always follows today's date, not the value saved with the field.
    const field = { ...saved, season: seasonFor() };
    const weather = await getWeather(adminClient(), field.centroid_lat, field.centroid_lng);

    let result: Record<string, unknown>;
    let confidence: number | null = null;
    let modelVersion = "rules-v1";
    if (type === "crop") {
      const c = recommendCrop(field as Field, soil, weather);
      result = c; confidence = c.confidence; modelVersion = c.model_version;
    } else if (type === "fertilizer") {
      if (!field.crop) throw new HttpError(400, "Add the crop to this field first.");
      const { data: rules } = await supabase.from("fertilizer_rules").select("*").eq("crop", field.crop.toLowerCase())
        .in("soil_type", [field.soil_type ?? "any", "any"]).limit(2);
      const rule = (rules ?? []).sort((a, b) => (a.soil_type === "any" ? 1 : 0) - (b.soil_type === "any" ? 1 : 0))[0] as FertRule | undefined;
      if (!rule) throw new HttpError(404, `No fertilizer rule yet for ${field.crop}. Ask your admin to add one.`);
      result = fertilizerPlan(field as Field, soil, rule);
    } else if (type === "yield") {
      if (!field.crop) throw new HttpError(400, "Add the crop to this field first.");
      const { data: profile } = await supabase.from("profiles").select("district, state").eq("id", user.id).maybeSingle();
      const district = desDistrict(profile?.district);
      const local = await recordedYields(supabase, field as Field, district);
      const estimate = yieldEstimate(field as Field, soil, weather, local);
      if (!estimate) throw new HttpError(404, `No yield data yet for ${field.crop}.`);
      modelVersion = CURRENT_RULES.yield;
      // Latest mandi price for the crop, to turn quintals into rupees: a market in the
      // farmer's own district if one reported, otherwise the newest price in the state.
      const { data: prices } = await supabase.from("market_prices")
        .select("market, district, modal_price, arrival_date, source")
        .eq("state", profile?.state || "Telangana")
        .ilike("commodity", `${COMMODITY[estimate.crop] ?? estimate.crop}%`)
        .order("arrival_date", { ascending: false }).limit(60);
      const newest = prices?.[0]?.arrival_date;
      const price = prices?.find((p) => p.arrival_date === newest && district && desDistrict(p.district) === district)
        ?? prices?.[0] ?? null;
      result = {
        ...estimate,
        price: price && {
          ...price,
          income_low: Math.round(estimate.low_q_acre * price.modal_price),
          income_high: Math.round(estimate.high_q_acre * price.modal_price),
        },
      };
    } else {
      result = irrigationAdvice(field as Field, weather);
    }

    const context = {
      language: LANGUAGE_NAME[language], advice_type: type,
      field: { name: field.name, crop: field.crop, season: field.season, soil_type: field.soil_type, area_acres: field.area_acres, water_source: field.water_source },
      soil_card: soil ? { tested: soil.test_date, ratings: soil.ratings } : null,
      weather: { today: weather.forecast[0], tomorrow: weather.forecast[1], soil_moisture_3_9cm: weather.soil_moisture_3_9cm },
      result,
    };
    let explanation: Explanation;
    let explainedBy = "gemini";
    try {
      explanation = await gemini<Explanation>(SYSTEM, [{ text: JSON.stringify(context) }], SCHEMA);
    } catch (e) {
      console.error("Gemini failed, using template", e);
      explanation = template(type, result, language);
      explainedBy = "template";
    }

    const response = {
      type, field_id: fieldId, language, result, explanation, confidence,
      sources: { weather: weather.source, weather_time: weather.fetched_at, soil_card: soil?.test_date ?? null },
      model_version: modelVersion, explained_by: explainedBy, created_at: new Date().toISOString(),
    };
    await supabase.from("advisories").insert({
      user_id: user.id, field_id: fieldId, type, language, inputs: context, result: response, confidence, model_version: modelVersion,
    });
    return json(response);
  } catch (e) {
    return errorResponse(e);
  }
});

// The field's crop and season in the farmer's district (DES records); the Telangana
// average when the district doesn't grow it; the other season if the crop has only one.
// deno-lint-ignore no-explicit-any
async function recordedYields(supabase: any, field: Field & { sowing_date?: string | null }, district: string | null): Promise<LocalYields | null> {
  const crop = (field.crop ?? "").toLowerCase();
  const month = new Date(field.sowing_date ?? Date.now()).getMonth() + 1;
  const season = field.season === "kharif" || field.season === "rabi"
    ? field.season
    : (month >= 6 && month <= 10 ? "kharif" : "rabi");
  const { data } = await supabase.from("district_yields")
    .select("district, season, year, yield_q_acre")
    .eq("crop", crop).in("district", district ? [district, "ALL"] : ["ALL"]).order("year");
  const rows = (data ?? []) as { district: string; season: string; year: number; yield_q_acre: number }[];
  const other = season === "kharif" ? "rabi" : "kharif";
  for (const [d, se] of [[district, season], ["ALL", season], [district, other], ["ALL", other]]) {
    const history = rows.filter((r) => r.district === d && r.season === se)
      .map((r) => ({ year: r.year, q_acre: Number(r.yield_q_acre) }));
    if (history.length >= 3) return { district: d as string, season: se as string, history };
  }
  return null;
}

// Plain-text fallback when Gemini is unavailable, so the farmer still gets the rule result.
function template(type: AdviceType, r: Record<string, unknown>, lang: string): Explanation {
  const hi = lang === "hi";
  if (type === "irrigation") {
    const skip = r.decision === "skip";
    return {
      title: skip ? (hi ? "आज सिंचाई न करें" : "Skip watering today") : (hi ? "आज सिंचाई करें" : "Water today"),
      summary: hi ? `फसल को आज लगभग ${r.crop_water_need_mm_day} मिमी पानी चाहिए।` : `Your crop needs about ${r.crop_water_need_mm_day} mm of water today.`,
      reasons: [hi ? `कल बारिश की संभावना ${r.rain_prob_tomorrow}%` : `Rain chance tomorrow: ${r.rain_prob_tomorrow}%`],
      caution: hi ? "AI सलाह अभी उपलब्ध नहीं; यह नियम पर आधारित है।" : "AI explanation unavailable; this is the rule result.",
    };
  }
  if (type === "yield") {
    return {
      title: hi ? "उपज अनुमान" : "Yield estimate",
      summary: hi
        ? `लगभग ${r.low_q_acre}–${r.high_q_acre} क्विंटल प्रति एकड़।`
        : `About ${r.low_q_acre}–${r.high_q_acre} quintals per acre.`,
      reasons: [],
      caution: hi ? "यह अनुमान है, वादा नहीं।" : "An estimate, not a promise.",
    };
  }
  if (type === "fertilizer") {
    // deno-lint-ignore no-explicit-any
    const urea = (r.products as any[])?.[0];
    return {
      title: hi ? "खाद योजना" : "Fertilizer plan",
      summary: hi ? `यूरिया: कुल ${urea?.kg_total} किग्रा।` : `Urea: ${urea?.kg_total} kg in total.`,
      reasons: [hi ? "डोज़ कृषि अधिकारी से पुष्टि करें।" : "Confirm doses with your agriculture officer."],
      caution: hi ? "AI सलाह अभी उपलब्ध नहीं।" : "AI explanation unavailable.",
    };
  }
  return {
    title: String(r.top ?? ""),
    summary: hi ? "मॉडल के अनुसार यह फसल उपयुक्त है।" : "The crop model ranks this crop first.",
    reasons: [],
    caution: hi ? "AI सलाह अभी उपलब्ध नहीं।" : "AI explanation unavailable.",
  };
}
