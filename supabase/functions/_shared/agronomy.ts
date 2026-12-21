// Rules and model glue for advice. Every threshold here is a starting value to confirm with an agronomist.
import { score } from "./crop_model.js";
import cropLabels from "./crop_labels.ts";
import type { Weather } from "./weather.ts";

export type Rating = "low" | "medium" | "high";

export interface Field {
  id: string; name: string; area_acres: number; crop: string | null; season: string | null;
  soil_type: string | null; water_source: string | null; centroid_lat: number; centroid_lng: number;
}

export interface SoilTest {
  n: number | null; p: number | null; k: number | null; ph: number | null; zn: number | null;
  ratings: Record<string, string>; test_date: string | null;
}

// Common Indian soil-test ratings for available nutrients (kg/ha).
export function rateNPK(soil: SoilTest | null): { n?: Rating; p?: Rating; k?: Rating } {
  if (!soil) return {};
  const pick = (key: string, v: number | null, lo: number, hi: number): Rating | undefined => {
    const printed = soil.ratings?.[key]?.toLowerCase();
    if (printed === "low" || printed === "medium" || printed === "high") return printed;
    if (v == null) return undefined;
    return v < lo ? "low" : v > hi ? "high" : "medium";
  };
  return { n: pick("n", soil.n, 280, 560), p: pick("p", soil.p, 10, 25), k: pick("k", soil.k, 120, 280) };
}

// ---------- Crop recommendation ----------
// The Kaggle dataset's N/P/K scale is undocumented, so ratings are mapped to typical values on that scale.
const NPK_SCALE: Record<"n" | "p" | "k", Record<Rating, number>> = {
  n: { low: 25, medium: 60, high: 110 },
  p: { low: 20, medium: 50, high: 90 },
  k: { low: 20, medium: 45, high: 120 },
};
const DEFAULT_RATINGS: Record<string, { n: Rating; p: Rating; k: Rating; ph: number }> = {
  black: { n: "low", p: "medium", k: "high", ph: 7.8 },
  red: { n: "low", p: "low", k: "medium", ph: 6.5 },
  sandy: { n: "low", p: "low", k: "low", ph: 6.8 },
  alluvial: { n: "medium", p: "medium", k: "medium", ph: 7.2 },
  loamy: { n: "medium", p: "medium", k: "medium", ph: 7.0 },
  clay: { n: "medium", p: "medium", k: "high", ph: 7.5 },
  other: { n: "medium", p: "medium", k: "medium", ph: 7.0 },
};

// The dataset also has orchard crops (mango, apple, coffee...). Recommend only field crops, by season (Telangana calendar).
const FIELD_CROPS = ["rice", "maize", "chickpea", "kidneybeans", "pigeonpeas", "mothbeans", "mungbean", "blackgram", "lentil", "cotton", "watermelon", "muskmelon"];
const SEASON_CROPS: Record<string, string[]> = {
  kharif: ["rice", "maize", "pigeonpeas", "mungbean", "blackgram", "cotton", "mothbeans"],
  rabi: ["rice", "maize", "chickpea", "lentil", "kidneybeans", "mungbean", "blackgram"],
  zaid: ["mungbean", "watermelon", "muskmelon", "maize"],
};

/** Indian crop season for a date, in India time: kharif June-September, rabi October-February,
 *  zaid March-May. The app uses the same rule (seasonFor in models.dart), so a field's season
 *  always follows today's date instead of whatever was saved. */
export function seasonFor(date = new Date()): "kharif" | "rabi" | "zaid" {
  const month = new Date(date.getTime() + 5.5 * 3_600_000).getUTCMonth() + 1;
  if (month >= 6 && month <= 9) return "kharif";
  if (month >= 3 && month <= 5) return "zaid";
  return "rabi";
}

export function recommendCrop(field: Field, soil: SoilTest | null, w: Weather) {
  const def = DEFAULT_RATINGS[field.soil_type ?? "other"] ?? DEFAULT_RATINGS.other;
  const r = rateNPK(soil);
  const usedCard = Boolean(soil && r.n && r.p && r.k);
  const n = NPK_SCALE.n[r.n ?? def.n], p = NPK_SCALE.p[r.p ?? def.p], k = NPK_SCALE.k[r.k ?? def.k];
  const ph = soil?.ph ?? def.ph;
  const temps = w.forecast.map((d) => ((d.tmax ?? 0) + (d.tmin ?? 0)) / 2);
  const temperature = temps.reduce((a, b) => a + b, 0) / Math.max(temps.length, 1);
  const humidity = w.current.humidity;
  const rainfall = w.rain_last_30d_mm;  // placeholder for "season rainfall"; tune against the dataset's meaning
  const inputs = [n, p, k, temperature, humidity, ph, rainfall];
  const probs: number[] = score(inputs);
  // Keep only field crops that fit the season, then rescale so they sum to 1.
  const allowed = SEASON_CROPS[field.season ?? ""] ?? FIELD_CROPS;
  const kept = probs.map((pr, i) => ({ crop: (cropLabels as string[])[i], pr })).filter((x) => allowed.includes(x.crop));
  const total = kept.reduce((s, x) => s + x.pr, 0) || 1;
  const ranked = kept.map((x) => ({ crop: x.crop, probability: Math.round((x.pr / total) * 1000) / 1000, raw: Math.round(x.pr * 1000) / 1000 }))
    .sort((a, b) => b.probability - a.probability).slice(0, 4);
  const top = ranked[0];
  // Confidence level uses the model's raw probability, not the season-rescaled share, so it is not inflated.
  const level = top.raw >= 0.5 && usedCard ? "high" : top.raw >= 0.2 ? "medium" : "low";
  return {
    top: top.crop, confidence: top.probability, model_raw_probability: top.raw, confidence_level: level, alternatives: ranked.slice(1),
    used_soil_card: usedCard,
    inputs: { N: n, P: p, K: k, temperature_c: round1(temperature), humidity_pct: humidity, ph, rainfall_mm: rainfall },
    season_filter: field.season ?? "field crops only",
    note: usedCard ? null : "No Soil Health Card on this field: soil values are typical for its soil type.",
    model_version: "crop-rf-v1 (Kaggle 22 crops; no groundnut or wheat)",
  };
}

// ---------- Fertilizer ----------
const MULT: Record<Rating, number> = { low: 1.25, medium: 1.0, high: 0.75 };

export interface FertRule {
  crop: string; n_kg_acre: number; p2o5_kg_acre: number; k2o_kg_acre: number;
  n_splits: Array<{ stage: string; share: number }>; method: string | null; source: string;
}

export function fertilizerPlan(field: Field, soil: SoilTest | null, rule: FertRule) {
  const r = rateNPK(soil);
  const n = rule.n_kg_acre * MULT[r.n ?? "medium"];
  const p2o5 = rule.p2o5_kg_acre * MULT[r.p ?? "medium"];
  const k2o = rule.k2o_kg_acre * MULT[r.k ?? "medium"];
  const dapAcre = p2o5 / 0.46;                    // DAP 18-46-0
  const ureaAcre = Math.max(0, n - dapAcre * 0.18) / 0.46;  // urea 46% N, after the N already in DAP
  const mopAcre = k2o / 0.60;                     // MOP 60% K2O
  const a = field.area_acres;
  const bags = (kg: number) => Math.round((kg / 45) * 2) / 2;   // 45 kg urea bags, nearest half bag
  const ureaTotal = ureaAcre * a;
  return {
    crop: rule.crop, area_acres: a,
    nutrients_kg_acre: { N: round1(n), P2O5: round1(p2o5), K2O: round1(k2o) },
    adjustments: { N: r.n ?? "no card", P: r.p ?? "no card", K: r.k ?? "no card" },
    products: [
      { name: "Urea (46% N)", kg_per_acre: round0(ureaAcre), kg_total: round0(ureaTotal), bags_45kg: bags(ureaTotal) },
      { name: "DAP (18-46-0)", kg_per_acre: round0(dapAcre), kg_total: round0(dapAcre * a), bags_50kg: Math.round(dapAcre * a / 50 * 2) / 2 },
      { name: "MOP (60% K2O)", kg_per_acre: round0(mopAcre), kg_total: round0(mopAcre * a), bags_50kg: Math.round(mopAcre * a / 50 * 2) / 2 },
    ],
    urea_splits: rule.n_splits.map((s) => ({ stage: s.stage, kg: round0(ureaTotal * s.share) })),
    zinc_low: soil?.ratings?.zn?.toLowerCase() === "low" || (soil?.zn != null && soil.zn < 0.6),
    method: rule.method,
    source: rule.source,
  };
}

// ---------- Irrigation (FAO-56 style water balance, simplified) ----------
const KC: Record<string, number> = { rice: 1.15, maize: 1.05, cotton: 1.0, groundnut: 0.95, chickpea: 0.9, default: 1.0 };
const SOIL_WET = 0.30;   // m³/m³ in the 3–9 cm layer: treat as "still moist" (tune per soil type)
const DEFICIT_MM = 20;   // water again after about this much net loss

export function irrigationAdvice(field: Field, w: Weather) {
  const kc = KC[(field.crop ?? "").toLowerCase()] ?? KC.default;
  const today = w.forecast[0], tomorrow = w.forecast[1];
  const etcToday = round1(kc * (today?.et0_mm ?? 0));
  const rainNext2 = (today?.rain_mm ?? 0) + (tomorrow?.rain_mm ?? 0);
  const rainProbTomorrow = tomorrow?.rain_prob ?? 0;
  const soil = w.soil_moisture_3_9cm;
  const reasons: string[] = [];
  if (rainProbTomorrow >= 60) reasons.push("rain_likely_tomorrow");
  if (rainNext2 >= etcToday * 2) reasons.push("enough_rain_expected");
  if (soil != null && soil >= SOIL_WET) reasons.push("topsoil_moist");
  const skip = field.water_source === "rainfed" || reasons.length > 0;

  let deficit = 0, nextDate: string | null = null;
  for (const d of w.forecast.slice(1)) {
    deficit = Math.max(0, deficit + kc * (d.et0_mm ?? 0) - (d.rain_mm ?? 0));
    if (deficit >= DEFICIT_MM && (d.rain_prob ?? 0) < 50) { nextDate = d.date; break; }
  }
  return {
    decision: skip ? "skip" : "water_today",
    reasons: field.water_source === "rainfed" ? ["rainfed_field", ...reasons] : reasons,
    crop_water_need_mm_day: etcToday, kc, et0_mm: today?.et0_mm ?? null,
    rain_prob_tomorrow: rainProbTomorrow, rain_next_2_days_mm: round1(rainNext2),
    soil_moisture_3_9cm: soil, next_watering: skip ? nextDate : null,
    days: w.forecast.map((d) => ({ date: d.date, rain_mm: d.rain_mm, need_mm: round1(kc * (d.et0_mm ?? 0)) })),
    rule: "FAO-56 crop factor x ET0; thresholds are starting values to tune with an agronomist",
  };
}

// ---------- Yield estimate ----------
// Typical yield in quintals per acre for Telangana conditions. SAMPLE starting values:
// replace with district averages from the data.gov.in crop production statistics.
export const TYPICAL_YIELD_Q_ACRE: Record<string, number> = {
  rice: 20, maize: 26, cotton: 7, groundnut: 8, chickpea: 4.5, pigeonpeas: 3.5, mungbean: 2.8, blackgram: 3,
};
// Agmarknet commodity names, for the income line.
export const COMMODITY: Record<string, string> = {
  rice: "Paddy", maize: "Maize", cotton: "Cotton", groundnut: "Groundnut", chickpea: "Bengal Gram",
  pigeonpeas: "Arhar", mungbean: "Green Gram", blackgram: "Black Gram",
};
// Year-to-year swing of the sample series, used only when DES has no data for the crop.
const SAMPLE_TREND = [0.93, 0.98, 0.9, 1.0, 1.04];

interface YieldFactor { key: string; effect: "up" | "down" | "info"; pct: number }

/** Recorded yields (DES) for the farmer's district, or the state average. */
export interface LocalYields {
  district: string; // DES district name, or "ALL" for the Telangana average
  season: string;
  history: { year: number; q_acre: number }[]; // oldest first
}

export function yieldEstimate(field: Field, soil: SoilTest | null, w: Weather, local: LocalYields | null = null) {
  const crop = (field.crop ?? "").toLowerCase();
  // The district's average over its last five recorded years is the starting point;
  // the field's soil, water and weather then move it up or down.
  const recent = local?.history.slice(-5) ?? [];
  const typical = recent.length
    ? round1(recent.reduce((s, h) => s + h.q_acre, 0) / recent.length)
    : TYPICAL_YIELD_Q_ACRE[crop];
  if (!typical) return null;

  const factors: YieldFactor[] = [];
  let mult = 1;
  const add = (key: string, pct: number) => {
    mult *= 1 + pct / 100;
    factors.push({ key, effect: pct > 0 ? "up" : pct < 0 ? "down" : "info", pct });
  };

  if (soil) {
    add("soil_card_used", 3); // fertilizer matched to the card
    const r = rateNPK(soil);
    if (r.n === "low") add("n_low", -6);
    if (r.p === "low") add("p_low", -4);
    if (r.k === "low") add("k_low", -3);
    if (soil.zn != null && soil.zn < 0.6) add("zn_low", -4); // zinc critical limit 0.6 ppm
    if (soil.ph != null && (soil.ph < 5.5 || soil.ph > 8.5)) add("ph_extreme", -5);
  } else {
    factors.push({ key: "no_soil_card", effect: "info", pct: 0 });
  }
  if (field.water_source === "rainfed") {
    add("rainfed", -12);
    if (w.rain_last_30d_mm != null && w.rain_last_30d_mm < 20) add("dry_spell", -8);
  } else if (field.water_source) {
    factors.push({ key: "irrigated", effect: "info", pct: 0 });
  }
  const hotDays = w.forecast.filter((d) => (d.tmax ?? 0) >= 38).length;
  if (hotDays >= 3) add("heat", -4);

  const likely = round1(typical * mult);
  const common = {
    crop, typical_q_acre: typical,
    likely_q_acre: likely, low_q_acre: round1(likely * 0.87), high_q_acre: round1(likely * 1.13),
    area_acres: field.area_acres, field_total_q: round0(likely * field.area_acres),
    factors,
  };
  if (recent.length && local) {
    return {
      ...common,
      history: recent.map((h) => ({ year: h.year, q_acre: round1(h.q_acre) })),
      basis: local.district === "ALL" ? "des_state" : "des_district",
      district: local.district === "ALL" ? null : local.district,
      season: local.season,
      rule: "Average of the last 5 recorded years (DES, Govt of India) x soil, water and heat factors; range +/-13%.",
    };
  }
  const year = new Date().getFullYear();
  return {
    ...common,
    history: SAMPLE_TREND.map((f, i) => ({ year: year - SAMPLE_TREND.length + i, q_acre: round1(typical * f) })),
    basis: "sample",
    rule: "Typical yield x soil, water and heat factors; range +/-13%. Sample values: DES has no data for this crop.",
  };
}

const round0 = (x: number) => Math.round(x);
const round1 = (x: number) => Math.round(x * 10) / 10;
