// Gemini API over REST. Set GEMINI_API_KEY (and optionally GEMINI_MODEL) as Supabase secrets.
// Free-tier prompts may be used by Google to improve its products: never send names, phone numbers or addresses.

export type Part = { text: string } | { inlineData: { mimeType: string; data: string } };

// Google retires older models for new keys (gemini-2.5-flash now returns 404),
// so if the configured model is gone we try these in order.
const FALLBACK_MODELS = ["gemini-3.5-flash-lite", "gemini-3.5-flash"];

export const geminiModel = () => Deno.env.get("GEMINI_MODEL") ?? FALLBACK_MODELS[0];

export async function gemini<T>(system: string, parts: Part[], schema: Record<string, unknown>): Promise<T> {
  const key = Deno.env.get("GEMINI_API_KEY");
  if (!key) throw new Error("GEMINI_API_KEY is not set");
  const first = geminiModel();
  const models = [first, ...FALLBACK_MODELS.filter((m) => m !== first)];

  let lastError: Error | null = null;
  for (const model of models) {
    const res = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": key },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: system }] },
        contents: [{ role: "user", parts }],
        generationConfig: { responseMimeType: "application/json", responseSchema: schema, temperature: 0.2 },
      }),
      signal: AbortSignal.timeout(30_000),
    });
    if (res.status === 404) {
      lastError = new Error(`Gemini model ${model} not available: ${(await res.text()).slice(0, 200)}`);
      continue;
    }
    if (!res.ok) throw new Error(`Gemini ${res.status}: ${(await res.text()).slice(0, 300)}`);
    const data = await res.json();
    // deno-lint-ignore no-explicit-any
    const text = (data?.candidates?.[0]?.content?.parts ?? []).map((p: any) => p.text ?? "").join("");
    return JSON.parse(text) as T;
  }
  throw lastError ?? new Error("No Gemini model available");
}

// Languages the app offers. Gemini writes advice, answers and leaf-check notes in these.
export const LANGUAGE_NAME: Record<string, string> = {
  en: "English", hi: "Hindi", te: "Telugu", ta: "Tamil", kn: "Kannada", ml: "Malayalam",
  mr: "Marathi", gu: "Gujarati", pa: "Punjabi", bn: "Bengali", or: "Odia",
};

/** The request's language code if the app offers it, else English. */
export const pickLanguage = (code: unknown): string =>
  typeof code === "string" && code in LANGUAGE_NAME ? code : "en";

export function toBase64(bytes: Uint8Array): string {
  let s = "";
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(s);
}
