// POST { field_id } or { lat, lng }, optional refresh → current conditions, next 24 hours, soil moisture
// and a 7-day forecast (cached 15 minutes).
import { adminClient, corsHeaders, errorResponse, HttpError, json, readJson, requireUser } from "../_shared/http.ts";
import { getWeather } from "../_shared/weather.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const { supabase } = await requireUser(req);
    const body = await readJson(req);
    let lat = body.lat as number | undefined, lng = body.lng as number | undefined;
    if (body.field_id) {
      const { data, error } = await supabase.from("fields").select("centroid_lat, centroid_lng").eq("id", String(body.field_id)).single();
      if (error || !data) throw new HttpError(404, "Field not found.");
      lat = data.centroid_lat; lng = data.centroid_lng;
    }
    if (typeof lat !== "number" || typeof lng !== "number") throw new HttpError(400, "Send field_id, or lat and lng.");
    return json(await getWeather(adminClient(), lat, lng, body.refresh === true));
  } catch (e) {
    return errorResponse(e);
  }
});
