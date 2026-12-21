// POST { field_id, refresh? } → Sentinel-2 crop greenness (NDVI) for one field:
//   series:   average NDVI on each mostly cloud-free day of the last 5 months, oldest first
//   grid_png: NDVI picture of the newest clear day, one pixel per 10 m, clipped to the field
//   bbox:     [west, south, east, north] that the picture covers
// Cached per field for two days, and again whenever the field is edited.
import { corsHeaders, errorResponse, HttpError, json, readJson, requireUser } from "../_shared/http.ts";
import { clearDays, ndviGrid, type Ring } from "../_shared/sentinel.ts";

const CACHE_HOURS = 48;
// Sentinel-2 passes about every 5 days, so refreshing more often only spends the free quota.
const MIN_REFRESH_HOURS = 6;
const LOOKBACK_DAYS = 150;

interface Row {
  image_date: string | null;
  series: unknown;
  grid_png: string | null;
  bbox: unknown;
  fetched_at: string;
}

const reply = (row: Row, cached: boolean) => ({
  image_date: row.image_date,
  series: row.series,
  grid_png: row.grid_png,
  bbox: row.bbox,
  fetched_at: row.fetched_at,
  cached,
});

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const { supabase } = await requireUser(req);
    const body = await readJson(req);
    const fieldId = String(body.field_id ?? "");
    if (!fieldId) throw new HttpError(400, "field_id is required.");

    const { data: field, error } = await supabase.from("fields")
      .select("id, boundary, updated_at").eq("id", fieldId).maybeSingle();
    if (error || !field) throw new HttpError(404, "Field not found.");

    const { data: cached } = await supabase.from("crop_health")
      .select("image_date, series, grid_png, bbox, fetched_at").eq("field_id", fieldId).maybeSingle();
    if (cached) {
      const ageHours = (Date.now() - new Date(cached.fetched_at).getTime()) / 3_600_000;
      const fieldEdited = new Date(field.updated_at) > new Date(cached.fetched_at);
      if (!fieldEdited && ageHours < (body.refresh === true ? MIN_REFRESH_HOURS : CACHE_HOURS)) {
        return json(reply(cached as Row, true));
      }
    }

    const ring = (field.boundary as { coordinates?: Ring[] })?.coordinates?.[0];
    if (!Array.isArray(ring) || ring.length < 4) throw new HttpError(400, "This field has no outline.");

    const to = new Date();
    const from = new Date(to.getTime() - LOOKBACK_DAYS * 86_400_000);
    const series = await clearDays(ring, from, to);
    const newest = series.at(-1);
    // Without a picture the history still helps, so a failed picture is not an error.
    const grid = newest ? await ndviGrid(ring, newest.date).catch((e) => (console.error(e), null)) : null;

    const row: Row = {
      image_date: newest?.date ?? null,
      series,
      grid_png: grid?.png ?? null,
      bbox: grid?.bbox ?? null,
      fetched_at: new Date().toISOString(),
    };
    const { error: saveError } = await supabase.from("crop_health")
      .upsert({ field_id: fieldId, ...row }, { onConflict: "field_id" });
    if (saveError) console.error("crop_health save", saveError);
    return json(reply(row, false));
  } catch (e) {
    return errorResponse(e);
  }
});
