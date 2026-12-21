// Sentinel-2 greenness (NDVI) for a field from the Copernicus Data Space Ecosystem (CDSE),
// through its Sentinel Hub Statistical and Process APIs. The free tier gives 10 000 requests
// and 10 000 processing units a month; one field costs about 2 units per refresh.
// Secrets: CDSE_CLIENT_ID and CDSE_CLIENT_SECRET (an OAuth client from the Sentinel Hub dashboard).
import { HttpError } from "./http.ts";
import { toBase64 } from "./gemini.ts";

const TOKEN_URL = "https://identity.dataspace.copernicus.eu/auth/realms/CDSE/protocol/openid-connect/token";
const SH = "https://sh.dataspace.copernicus.eu";
const CRS84 = "http://www.opengis.net/def/crs/OGC/1.3/CRS84";

/** Field outline as GeoJSON stores it: [lng, lat] pairs, first point repeated at the end. */
export type Ring = number[][];

export interface NdviDay {
  date: string;  // YYYY-MM-DD
  mean: number;  // average NDVI of the clear pixels
  clear: number; // share of the field not hidden by cloud (0-1)
}

export interface NdviGrid {
  png: string;                              // base64
  bbox: [number, number, number, number];   // west, south, east, north
}

// A day counts when at least this share of the field is free of cloud.
const MIN_CLEAR = 0.7;

// Scene classification (SCL) classes that hide the ground: no data, saturated, cloud shadow,
// cloud (medium and high), thin cirrus, snow. Shared by both evalscripts below.
const CLEAR_TEST = `
function isClear(s) {
  return s.dataMask === 1 && s.B08 + s.B04 > 0 && [0, 1, 3, 8, 9, 10, 11].indexOf(s.SCL) === -1;
}`;

const STATS_SCRIPT = `//VERSION=3
function setup() {
  return {
    input: [{ bands: ["B04", "B08", "SCL", "dataMask"] }],
    output: [{ id: "ndvi", bands: 1, sampleType: "FLOAT32" }, { id: "dataMask", bands: 1 }],
  };
}
${CLEAR_TEST}
function evaluatePixel(s) {
  const clear = isClear(s);
  return { ndvi: [clear ? (s.B08 - s.B04) / (s.B08 + s.B04) : 0], dataMask: [clear ? 1 : 0] };
}`;

// One RGBA pixel per 10 m: NDVI scaled to 0-255 in red (green and blue copy it), alpha 255 when clear.
const GRID_SCRIPT = `//VERSION=3
function setup() {
  return {
    input: [{ bands: ["B04", "B08", "SCL", "dataMask"] }],
    output: { bands: 4, sampleType: "UINT8" },
  };
}
${CLEAR_TEST}
function evaluatePixel(s) {
  if (!isClear(s)) return [0, 0, 0, 0];
  const ndvi = Math.max(-1, Math.min(1, (s.B08 - s.B04) / (s.B08 + s.B04)));
  const v = Math.round((ndvi + 1) * 127.5);
  return [v, v, v, 255];
}`;

let token: { value: string; expires: number } | null = null;

// Tokens are reused until they expire: token requests are rate limited.
async function accessToken(): Promise<string> {
  if (token && Date.now() < token.expires - 60_000) return token.value;
  const id = Deno.env.get("CDSE_CLIENT_ID");
  const secret = Deno.env.get("CDSE_CLIENT_SECRET");
  if (!id || !secret) throw new HttpError(503, "Satellite data is not set up yet (CDSE keys missing).");
  const res = await fetch(TOKEN_URL, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "client_credentials", client_id: id, client_secret: secret }),
  });
  if (!res.ok) {
    console.error("CDSE token", res.status, await res.text());
    throw new HttpError(502, "Could not sign in to the satellite service. Check the CDSE keys.");
  }
  const data = await res.json();
  token = { value: String(data.access_token), expires: Date.now() + Number(data.expires_in ?? 600) * 1000 };
  return token.value;
}

async function sentinelHub(path: string, body: unknown, accept: string): Promise<Response> {
  const res = await fetch(`${SH}${path}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${await accessToken()}`, "Content-Type": "application/json", Accept: accept },
    body: JSON.stringify(body),
  });
  if (res.status === 429) throw new HttpError(429, "The free satellite service is busy. Please try again in a minute.");
  if (!res.ok) {
    console.error("Sentinel Hub", path, res.status, await res.text());
    throw new HttpError(502, "Could not get satellite data right now. Please try again later.");
  }
  return res;
}

function bounds(ring: Ring) {
  return { geometry: { type: "Polygon", coordinates: [ring] }, properties: { crs: CRS84 } };
}

/** [west, south, east, north] */
export function bboxOf(ring: Ring): [number, number, number, number] {
  const lngs = ring.map((p) => p[0]);
  const lats = ring.map((p) => p[1]);
  return [Math.min(...lngs), Math.min(...lats), Math.max(...lngs), Math.max(...lats)];
}

// Degrees for 10 m on the ground at this latitude (Sentinel-2's red and near-infrared bands).
function tenMetres(lat: number) {
  return { x: 10 / (111_320 * Math.cos((lat * Math.PI) / 180)), y: 10 / 110_574 };
}

const day = (d: Date) => d.toISOString().slice(0, 10);

/** Average NDVI for every mostly cloud-free day between [from] and [to], oldest first. */
export async function clearDays(ring: Ring, from: Date, to: Date): Promise<NdviDay[]> {
  const [, south, , north] = bboxOf(ring);
  const res = tenMetres((south + north) / 2);
  const reply = await sentinelHub("/statistics/v1", {
    input: { bounds: bounds(ring), data: [{ type: "sentinel-2-l2a" }] },
    aggregation: {
      // Whole UTC days, so the last interval isn't a partial day that gets skipped.
      timeRange: { from: `${day(from)}T00:00:00Z`, to: `${day(new Date(to.getTime() + 86_400_000))}T00:00:00Z` },
      aggregationInterval: { of: "P1D" },
      evalscript: STATS_SCRIPT,
      resx: res.x,
      resy: res.y,
    },
  }, "application/json");

  // deno-lint-ignore no-explicit-any
  const intervals: any[] = (await reply.json()).data ?? [];
  const days = intervals.map((d) => {
    const s = d?.outputs?.ndvi?.bands?.B0?.stats ?? {};
    return {
      date: String(d?.interval?.from ?? "").slice(0, 10),
      mean: Number(s.mean),
      valid: Number(s.sampleCount ?? 0) - Number(s.noDataCount ?? 0),
    };
  }).filter((d) => d.date && d.valid > 0 && Number.isFinite(d.mean));

  // Whether pixels outside the outline count as "no data" isn't documented, so the clearest
  // day stands for the whole field and the others are measured against it.
  const full = Math.max(0, ...days.map((d) => d.valid));
  return days
    .map((d) => ({ date: d.date, mean: Math.round(d.mean * 1000) / 1000, clear: Math.round((d.valid / full) * 100) / 100 }))
    .filter((d) => d.clear >= MIN_CLEAR)
    .sort((a, b) => a.date.localeCompare(b.date));
}

/** NDVI picture of the field on one day, 10 m pixels, clipped to the outline. */
export async function ndviGrid(ring: Ring, date: string): Promise<NdviGrid> {
  const bbox = bboxOf(ring);
  const [west, south, east, north] = bbox;
  const res = tenMetres((south + north) / 2);
  const width = Math.min(200, Math.max(2, Math.ceil((east - west) / res.x)));
  const height = Math.min(200, Math.max(2, Math.ceil((north - south) / res.y)));
  const reply = await sentinelHub("/process/v1", {
    input: {
      bounds: bounds(ring),
      data: [{
        type: "sentinel-2-l2a",
        dataFilter: { timeRange: { from: `${date}T00:00:00Z`, to: `${date}T23:59:59Z` }, mosaickingOrder: "mostRecent" },
      }],
    },
    output: { width, height, responses: [{ identifier: "default", format: { type: "image/png" } }] },
    evalscript: GRID_SCRIPT,
  }, "image/png");
  return { png: toBase64(new Uint8Array(await reply.arrayBuffer())), bbox };
}
