import type { SupabaseClient } from "npm:@supabase/supabase-js@2";

export interface DayForecast {
  date: string;          // YYYY-MM-DD (Asia/Kolkata)
  tmax: number | null;
  tmin: number | null;
  rain_mm: number | null;
  rain_prob: number | null;
  et0_mm: number | null;
  wind_max_kmh: number | null;
  code: number | null;   // WMO weather code
}

export interface HourForecast {
  time: string;          // "14:00" local time
  temp: number | null;
  rain_prob: number | null;
  code: number | null;
}

export interface Weather {
  source: string;
  fetched_at: string;
  lat: number;
  lng: number;
  current: { temp_c: number; feels_c: number | null; humidity: number; wind_kmh: number; code: number; rain_mm: number; is_day: boolean };
  hourly: HourForecast[];              // next 24 hours
  soil_moisture_3_9cm: number | null;  // m³/m³
  rain_last_30d_mm: number;
  forecast: DayForecast[];             // today + next 6 days
  cached?: boolean;
  stale?: boolean;
}

// Short cache so the app feels live; a forced refresh still waits at least 5 minutes
// between Open-Meteo calls for the same ~1 km cell (free-tier friendly).
const CACHE_MINUTES = 15;
const MIN_REFRESH_MINUTES = 5;

/** Forecast for a field centre, cached per ~1 km grid cell for 15 minutes. */
export async function getWeather(admin: SupabaseClient, lat: number, lng: number, fresh = false): Promise<Weather> {
  const latR = Math.round(lat * 100) / 100;
  const lngR = Math.round(lng * 100) / 100;
  const { data: cached } = await admin.from("weather_cache")
    .select("payload, fetched_at").eq("lat_round", latR).eq("lng_round", lngR).maybeSingle();
  const ageMin = cached ? (Date.now() - new Date(cached.fetched_at).getTime()) / 60_000 : Infinity;
  const hasHourly = Array.isArray((cached?.payload as Weather | undefined)?.hourly);
  if (cached && hasHourly && ageMin < (fresh ? MIN_REFRESH_MINUTES : CACHE_MINUTES)) {
    return { ...(cached.payload as Weather), cached: true };
  }

  const u = new URL("https://api.open-meteo.com/v1/forecast");
  u.searchParams.set("latitude", String(latR));
  u.searchParams.set("longitude", String(lngR));
  u.searchParams.set("current", "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,precipitation,is_day");
  u.searchParams.set("hourly", "soil_moisture_3_to_9cm,temperature_2m,precipitation_probability,weather_code");
  u.searchParams.set("daily", [
    "temperature_2m_max", "temperature_2m_min", "precipitation_sum", "precipitation_probability_max",
    "et0_fao_evapotranspiration", "wind_speed_10m_max", "weather_code",
  ].join(","));
  u.searchParams.set("timezone", "Asia/Kolkata");
  u.searchParams.set("past_days", "30");
  u.searchParams.set("forecast_days", "7");

  try {
    const res = await fetch(u, { signal: AbortSignal.timeout(10_000) });
    if (!res.ok) throw new Error(`Open-Meteo returned ${res.status}`);
    const payload = shape(await res.json(), latR, lngR);
    await admin.from("weather_cache").upsert({ lat_round: latR, lng_round: lngR, payload, fetched_at: payload.fetched_at });
    return { ...payload, cached: false };
  } catch (e) {
    if (cached) return { ...(cached.payload as Weather), cached: true, stale: true };  // show old data with its time
    throw e;
  }
}

// deno-lint-ignore no-explicit-any
function shape(raw: any, lat: number, lng: number): Weather {
  const d = raw.daily;
  const days: DayForecast[] = d.time.map((t: string, i: number) => ({
    date: t,
    tmax: d.temperature_2m_max[i], tmin: d.temperature_2m_min[i],
    rain_mm: d.precipitation_sum[i], rain_prob: d.precipitation_probability_max[i],
    et0_mm: d.et0_fao_evapotranspiration[i], wind_max_kmh: d.wind_speed_10m_max[i], code: d.weather_code[i],
  }));
  const today = String(raw.current.time).slice(0, 10);
  const past = days.filter((x) => x.date < today);
  const next = days.filter((x) => x.date >= today);
  const h = raw.hourly;
  const hourIdx = h.time.findIndex((t: string) => t >= raw.current.time);
  const start = hourIdx >= 0 ? hourIdx : h.time.length - 1;
  const soil = h.soil_moisture_3_to_9cm[start] ?? null;
  const hourly: HourForecast[] = [];
  for (let i = start; i < Math.min(start + 24, h.time.length); i++) {
    hourly.push({
      time: String(h.time[i]).slice(11, 16),
      temp: h.temperature_2m?.[i] ?? null,
      rain_prob: h.precipitation_probability?.[i] ?? null,
      code: h.weather_code?.[i] ?? null,
    });
  }
  return {
    source: "Open-Meteo (CC BY 4.0)",
    fetched_at: new Date().toISOString(),
    lat, lng,
    current: {
      temp_c: raw.current.temperature_2m, feels_c: raw.current.apparent_temperature ?? null,
      humidity: raw.current.relative_humidity_2m, wind_kmh: raw.current.wind_speed_10m,
      code: raw.current.weather_code, rain_mm: raw.current.precipitation, is_day: raw.current.is_day === 1,
    },
    hourly,
    soil_moisture_3_9cm: soil,
    rain_last_30d_mm: Math.round(past.reduce((s, x) => s + (x.rain_mm ?? 0), 0) * 10) / 10,
    forecast: next,
  };
}
