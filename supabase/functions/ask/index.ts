// POST { question, field_id?, language?, history?: [{ role: "farmer" | "agrismart", text }] }
// Answers a farmer's free question with Gemini, using their field, soil card and this week's weather.
import { adminClient, corsHeaders, errorResponse, HttpError, json, readJson, requireUser } from "../_shared/http.ts";
import { getWeather } from "../_shared/weather.ts";
import { gemini, geminiModel, LANGUAGE_NAME, pickLanguage } from "../_shared/gemini.ts";
import { type Field, irrigationAdvice, seasonFor } from "../_shared/agronomy.ts";

interface Answer { answer: string; follow_ups: string[] }

const SCHEMA = {
  type: "OBJECT",
  properties: {
    answer: { type: "STRING", description: "Short, practical answer in the requested language (max ~120 words)" },
    follow_ups: { type: "ARRAY", items: { type: "STRING" }, description: "2 or 3 short follow-up questions the farmer might ask next" },
  },
  required: ["answer", "follow_ups"],
};

const SYSTEM = `You are AgriSmart, a farm advisor for small farmers in Telangana and Andhra Pradesh, India.
Rules:
- Answer in the language named in "language". Use short sentences and everyday words.
- Use the field, soil and weather facts in the input when they are relevant. Do not invent numbers that are not in the input.
- Never give pesticide or fungicide names with doses. Say "ask your agriculture officer (AEO) which product and dose to use".
- If the question needs a lab test, a field visit or local rules you do not know, say so plainly.
- If the question is not about farming, politely say you can only help with farming.
- Keep it under about 120 words.`;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const { supabase, user } = await requireUser(req);
    const body = await readJson(req);
    const question = String(body.question ?? "").trim().slice(0, 500);
    const language = pickLanguage(body.language);
    if (!question) throw new HttpError(400, "Please type a question.");

    // Field context, if the farmer has one
    let context: Record<string, unknown> = { field: "no field saved yet" };
    let fieldId: string | null = null;
    if (body.field_id) {
      const { data: saved } = await supabase.from("fields").select("*").eq("id", String(body.field_id)).single();
      // The season always follows today's date, not the value saved with the field.
      const field = saved ? { ...saved, season: seasonFor() } : null;
      if (field) {
        fieldId = field.id;
        const { data: soilRows } = await supabase.from("soil_tests").select("*")
          .eq("field_id", field.id).eq("confirmed_by_farmer", true).order("created_at", { ascending: false }).limit(1);
        let weather = null;
        let irrigation = null;
        try {
          const w = await getWeather(adminClient(), field.centroid_lat, field.centroid_lng);
          weather = {
            now: w.current,
            next_7_days: w.forecast.map((d) => ({ date: d.date, tmax: d.tmax, tmin: d.tmin, rain_mm: d.rain_mm, rain_prob: d.rain_prob })),
            rain_last_30d_mm: w.rain_last_30d_mm,
          };
          const adv = irrigationAdvice(field as Field, w);
          irrigation = { decision: adv.decision, next_watering: adv.next_watering, crop_water_need_mm_day: adv.crop_water_need_mm_day };
        } catch (e) {
          console.error("weather for ask failed", e);
        }
        const soil = soilRows?.[0];
        context = {
          field: {
            area_acres: field.area_acres, crop: field.crop, season: field.season,
            soil_type: field.soil_type, water_source: field.water_source, sowing_date: field.sowing_date,
          },
          soil_card: soil ? { tested: soil.test_date, n: soil.n, p: soil.p, k: soil.k, ph: soil.ph, ratings: soil.ratings } : "none",
          weather,
          irrigation_rule_today: irrigation,
        };
      }
    }

    const history = Array.isArray(body.history)
      ? body.history.slice(-6).map((h: { role?: string; text?: string }) => ({ role: String(h.role ?? ""), text: String(h.text ?? "").slice(0, 600) }))
      : [];

    let reply: Answer;
    try {
      reply = await gemini<Answer>(SYSTEM, [{
        text: JSON.stringify({ language: LANGUAGE_NAME[language], today: new Date().toISOString().slice(0, 10), context, history, question }),
      }], SCHEMA);
    } catch (e) {
      console.error("Gemini ask failed", e);
      throw new HttpError(503, language === "hi"
        ? "अभी जवाब नहीं मिल पाया। थोड़ी देर बाद फिर कोशिश करें।"
        : "Could not get an answer right now. Please try again in a minute.");
    }

    // Keep a record of the conversation for the farmer (and for the project evaluation).
    const { error: saveErr } = await supabase.from("advisories").insert({
      user_id: user.id, field_id: fieldId, type: "chat", language,
      inputs: { question }, result: reply, model_version: geminiModel(),
    });
    if (saveErr) console.error(saveErr);

    return json(reply);
  } catch (e) {
    return errorResponse(e);
  }
});
