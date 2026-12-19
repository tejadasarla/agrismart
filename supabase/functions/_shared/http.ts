import { createClient, type SupabaseClient, type User } from "npm:@supabase/supabase-js@2";

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export class HttpError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

export function errorResponse(e: unknown): Response {
  if (e instanceof HttpError) return json({ error: e.message }, e.status);
  console.error(e);
  return json({ error: "Something went wrong. Please try again." }, 500);
}

const url = () => Deno.env.get("SUPABASE_URL")!;

// New projects get SUPABASE_PUBLISHABLE_KEYS / SUPABASE_SECRET_KEYS as JSON
// dictionaries; older ones only have the legacy anon / service-role keys.
function firstKey(name: string): string | undefined {
  const raw = Deno.env.get(name);
  if (!raw) return undefined;
  try {
    const value = Object.values(JSON.parse(raw))[0];
    return typeof value === "string" ? value : undefined;
  } catch {
    return undefined;
  }
}

const anonKey = () => firstKey("SUPABASE_PUBLISHABLE_KEYS") ?? Deno.env.get("SUPABASE_ANON_KEY")!;
const serviceKey = () => firstKey("SUPABASE_SECRET_KEYS") ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

/** Client that acts as the signed-in farmer, so row-level security applies. */
export function userClient(req: Request): SupabaseClient {
  return createClient(url(), anonKey(), {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
    auth: { persistSession: false },
  });
}

/** Server-only client (bypasses row-level security). Use only for the weather cache. */
export function adminClient(): SupabaseClient {
  return createClient(url(), serviceKey(), { auth: { persistSession: false } });
}

export async function requireUser(req: Request): Promise<{ supabase: SupabaseClient; user: User }> {
  const supabase = userClient(req);
  const { data, error } = await supabase.auth.getUser();
  if (error || !data.user) throw new HttpError(401, "Please sign in again.");
  return { supabase, user: data.user };
}

export async function readJson(req: Request): Promise<Record<string, unknown>> {
  try {
    const body = await req.json();
    return body && typeof body === "object" ? body as Record<string, unknown> : {};
  } catch {
    throw new HttpError(400, "Request body must be JSON.");
  }
}
