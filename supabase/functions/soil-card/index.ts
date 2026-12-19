// POST { path, language? }   path = "<user_id>/<file>" in the private soil-cards bucket (photo or PDF)
// Reads a Soil Health Card with Gemini and returns the numbers for the farmer to check.
// Nothing is saved here: the app saves only after the farmer confirms each value.
import { corsHeaders, errorResponse, HttpError, json, readJson, requireUser } from "../_shared/http.ts";
import { gemini, type Part, toBase64 } from "../_shared/gemini.ts";

const KEYS = ["n", "p", "k", "ph", "ec", "oc", "s", "zn", "fe", "cu", "mn", "b"] as const;
type Key = typeof KEYS[number];
const MAX_BYTES = 10 * 1024 * 1024;

interface Reading {
  is_soil_card: boolean;
  test_date: string;
  values: { key: Key; value: number; unit: string; rating: string; sure: boolean }[];
}

const SCHEMA = {
  type: "OBJECT",
  properties: {
    is_soil_card: { type: "BOOLEAN", description: "True only if this is a soil test report / Soil Health Card" },
    test_date: { type: "STRING", description: "Sample or test date as YYYY-MM-DD, or empty if not printed" },
    values: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          key: { type: "STRING", enum: [...KEYS] },
          value: { type: "NUMBER" },
          unit: { type: "STRING", description: "Unit exactly as printed, e.g. kg/ha, ppm, %, dS/m, P2O5 kg/ha" },
          rating: { type: "STRING", description: "Rating printed next to the value (Low, Medium, High, Sufficient...), or empty" },
          sure: { type: "BOOLEAN", description: "False if the number is blurry, handwritten, cut off or the unit is unclear" },
        },
        required: ["key", "value", "unit", "rating", "sure"],
      },
    },
  },
  required: ["is_soil_card", "test_date", "values"],
};

const SYSTEM = `You read Indian Soil Health Cards (and lab soil test reports) for farmers.
Keys: n = available nitrogen, p = available phosphorus, k = available potassium, ph = pH,
ec = electrical conductivity, oc = organic carbon, s = sulphur, zn = zinc, fe = iron,
cu = copper, mn = manganese, b = boron.
Rules:
- Copy only numbers that are printed in the test result. Never guess or fill a typical value.
- Leave a nutrient out if the card does not show it.
- Set sure to false when a digit is unclear, handwritten, cut off, or the unit is unclear.
- Do not return names, addresses, phone or ID numbers.`;

// Some cards print P as P2O5 and K as K2O; the app works in elemental P and K.
function normalise(v: Reading["values"][number]): number {
  const unit = v.unit.toLowerCase().replace(/\s/g, "");
  let value = v.value;
  if (v.key === "p" && unit.includes("p2o5")) value = value * 0.436;
  if (v.key === "k" && unit.includes("k2o")) value = value * 0.83;
  if ((v.key === "n" || v.key === "p" || v.key === "k") && unit.includes("kg/acre")) value = value * 2.471;
  return Math.round(value * 100) / 100;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const { supabase, user } = await requireUser(req);
    const body = await readJson(req);
    const path = String(body.path ?? "");
    if (!path.startsWith(`${user.id}/`)) throw new HttpError(403, "The card must be in your own folder.");

    const { data: file, error } = await supabase.storage.from("soil-cards").download(path);
    if (error || !file) throw new HttpError(404, "Card file not found. Please upload it again.");
    if (file.size > MAX_BYTES) throw new HttpError(413, "File is too big. Use a photo or a PDF under 10 MB.");
    const mimeType = path.toLowerCase().endsWith(".pdf") ? "application/pdf" : (file.type || "image/jpeg");

    const parts: Part[] = [
      { inlineData: { mimeType, data: toBase64(new Uint8Array(await file.arrayBuffer())) } },
      { text: "Read the soil test values from this card." },
    ];
    let reading: Reading;
    try {
      reading = await gemini<Reading>(SYSTEM, parts, SCHEMA);
    } catch (e) {
      console.error("Gemini soil card read failed", e);
      throw new HttpError(503, "Could not read the card right now. You can type the values instead.");
    }
    if (!reading.is_soil_card) {
      throw new HttpError(422, "This does not look like a Soil Health Card. Try a clearer photo, or type the values.");
    }

    const values: Record<string, { value: number; sure: boolean; rating: string | null }> = {};
    for (const v of reading.values ?? []) {
      if (!KEYS.includes(v.key) || typeof v.value !== "number" || !Number.isFinite(v.value) || v.value < 0) continue;
      values[v.key] = { value: normalise(v), sure: v.sure !== false, rating: v.rating?.trim() || null };
    }
    const date = /^\d{4}-\d{2}-\d{2}$/.test(reading.test_date ?? "") ? reading.test_date : null;
    return json({ test_date: date, values });
  } catch (e) {
    return errorResponse(e);
  }
});
