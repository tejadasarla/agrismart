// POST { refresh? } → mandi prices for the farmer's state, last 14 days, newest first.
// Pulls today's Agmarknet prices from data.gov.in at most every 3 hours (every 10 minutes
// when the farmer pulls to refresh) and keeps them in market_prices, so the 7-day trend
// builds up day by day. Without the DATA_GOV_IN_KEY secret it just returns what is stored.
import { adminClient, corsHeaders, errorResponse, json, readJson, requireUser } from "../_shared/http.ts";

const RESOURCE = "9ef84268-d588-465a-a308-a864a43d0070"; // Current Daily Price of Various Commodities (Mandi)
const STALE_MINUTES = 180;
const REFRESH_MINUTES = 10;
const PAGE = 1000;

// Field crops the app gives advice for, matched by the start of Agmarknet's commodity name.
// Vegetables and fruit are left out so the list stays short.
const CROP_PREFIXES = [
  "paddy", "maize", "cotton", "groundnut", "arhar", "green gram", "black gram", "bengal gram",
  "dry chillies", "turmeric", "jowar", "soyabean", "sunflower", "castor", "mustard",
];

const isCrop = (commodity: string) => CROP_PREFIXES.some((p) => commodity.toLowerCase().startsWith(p));

// Agmarknet sends dates as 17/12/2026.
function isoDate(value: unknown): string | null {
  const s = String(value ?? "").trim();
  const m = s.match(/^(\d{1,2})\/(\d{1,2})\/(\d{4})$/);
  if (m) return `${m[3]}-${m[2].padStart(2, "0")}-${m[1].padStart(2, "0")}`;
  return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(0, 10) : null;
}

function price(value: unknown): number | null {
  const n = Number(value);
  return Number.isFinite(n) && n > 0 ? n : null;
}

interface PriceRow {
  state: string; district: string | null; market: string; commodity: string; variety: string;
  min_price: number | null; max_price: number | null; modal_price: number; arrival_date: string; source: string;
}

async function fetchState(key: string, state: string): Promise<PriceRow[]> {
  // One row per market, commodity, variety and day (the table's unique key); several grades can share it.
  const rows = new Map<string, PriceRow>();
  for (let offset = 0; offset < 5 * PAGE; offset += PAGE) {
    const url = new URL(`https://api.data.gov.in/resource/${RESOURCE}`);
    url.searchParams.set("api-key", key);
    url.searchParams.set("format", "json");
    url.searchParams.set("limit", String(PAGE));
    url.searchParams.set("offset", String(offset));
    url.searchParams.set("filters[state.keyword]", state);

    const res = await fetch(url, { signal: AbortSignal.timeout(20000) });
    if (!res.ok) throw new Error(`data.gov.in answered ${res.status}`);
    const body = await res.json();
    const records: Record<string, unknown>[] = Array.isArray(body.records) ? body.records : [];

    for (const r of records) {
      const commodity = String(r.commodity ?? "").trim();
      const market = String(r.market ?? "").trim();
      const date = isoDate(r.arrival_date);
      const modal = price(r.modal_price);
      if (!commodity || !market || !date || !modal || !isCrop(commodity)) continue;
      const variety = String(r.variety ?? "").trim();
      rows.set(`${market}|${commodity}|${variety}|${date}`, {
        state: String(r.state ?? state).trim(),
        district: r.district ? String(r.district).trim() : null,
        market, commodity, variety,
        min_price: price(r.min_price), max_price: price(r.max_price), modal_price: modal,
        arrival_date: date, source: "Agmarknet",
      });
    }
    if (records.length < PAGE) break;
  }
  return [...rows.values()];
}

const minutesSince = (iso: string | null | undefined) =>
  iso ? (Date.now() - new Date(iso).getTime()) / 60000 : Infinity;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const { supabase, user } = await requireUser(req);
    const body = await readJson(req);
    const admin = adminClient();

    const { data: profile } = await supabase.from("profiles").select("state, district").eq("id", user.id).maybeSingle();
    const state = (profile?.state as string | null)?.trim() || "Telangana";

    const { data: last } = await admin.from("price_imports").select("checked_at, ok_at, rows").eq("state", state).maybeSingle();
    const key = Deno.env.get("DATA_GOV_IN_KEY");
    const wait = body.refresh === true ? REFRESH_MINUTES : STALE_MINUTES;
    let note: string | null = key ? null : "no_key";

    if (key && minutesSince(last?.checked_at) > wait) {
      const now = new Date().toISOString();
      try {
        const rows = await fetchState(key, state);
        if (rows.length) {
          const { error } = await admin.from("market_prices").upsert(rows, { onConflict: "market,commodity,variety,arrival_date" });
          if (error) throw error;
          // Real prices are in: the sample rows would only confuse the trend.
          await admin.from("market_prices").delete().eq("source", "SAMPLE");
        }
        await admin.from("price_imports").upsert({ state, checked_at: now, ok_at: now, rows: rows.length, error: null });
      } catch (e) {
        console.error("Agmarknet import failed:", e);
        note = "import_failed";
        await admin.from("price_imports").upsert({ state, checked_at: now, ok_at: last?.ok_at ?? null, rows: last?.rows ?? 0, error: String(e).slice(0, 300) });
      }
    }

    const since = new Date(Date.now() - 14 * 86400000).toISOString().slice(0, 10);
    let { data: rows } = await supabase.from("market_prices")
      .select("district, market, commodity, variety, min_price, max_price, modal_price, arrival_date, source")
      .eq("state", state).gte("arrival_date", since)
      .order("arrival_date", { ascending: false }).limit(1000);
    if (!rows?.length) {
      // Nothing recent (e.g. no key yet): show the newest stored prices instead.
      ({ data: rows } = await supabase.from("market_prices")
        .select("district, market, commodity, variety, min_price, max_price, modal_price, arrival_date, source")
        .eq("state", state).order("arrival_date", { ascending: false }).limit(300));
    }

    const { data: imported } = await admin.from("price_imports").select("ok_at").eq("state", state).maybeSingle();
    return json({ state, district: profile?.district ?? null, updated_at: imported?.ok_at ?? null, note, rows: rows ?? [] });
  } catch (e) {
    return errorResponse(e);
  }
});
