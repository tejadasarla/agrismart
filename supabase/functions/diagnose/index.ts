// POST { crop, image_paths: ["<user_id>/<scan_id>/1.jpg", ...], field_id?, language?,
//        cnn?: { label, confidence, top3: [{ label, p }] } }   (on-phone TFLite result, if the crop is supported)
// Asks Gemini vision for a second opinion, applies the fusion rule, stores the scan and returns the result card.
import { corsHeaders, errorResponse, HttpError, json, readJson, requireUser } from "../_shared/http.ts";
import { gemini, LANGUAGE_NAME, type Part, toBase64, pickLanguage } from "../_shared/gemini.ts";

const CNN_THRESHOLD = 0.8;

interface Vision {
  likely_disease: string; matches_crop: boolean; image_quality: "good" | "poor";
  agrees_with_cnn: boolean; severity: "none" | "mild" | "moderate" | "severe";
  explanation: string; steps: string[];
}

const SCHEMA = {
  type: "OBJECT",
  properties: {
    likely_disease: { type: "STRING", description: "Common name, or 'Healthy', or 'Unclear'" },
    matches_crop: { type: "BOOLEAN", description: "Do the photos show the crop named in the input?" },
    image_quality: { type: "STRING", enum: ["good", "poor"] },
    agrees_with_cnn: { type: "BOOLEAN", description: "True if the photos fit the on-phone model's top label; false if no label was given" },
    severity: { type: "STRING", enum: ["none", "mild", "moderate", "severe"] },
    explanation: { type: "STRING", description: "Two short sentences in the requested language" },
    steps: { type: "ARRAY", items: { type: "STRING" }, description: "3 to 4 practical steps in the requested language" },
  },
  required: ["likely_disease", "matches_crop", "image_quality", "agrees_with_cnn", "severity", "explanation", "steps"],
};

const SYSTEM = `You help small farmers in India check leaf photos for disease.
Rules:
- Look only at the photos. Do not give a percentage or a confidence number.
- If photos are blurry, dark or not leaves, set image_quality to "poor" and likely_disease to "Unclear".
- Steps must be safe and general: remove badly affected leaves, improve drainage, and "ask your agriculture officer which fungicide and dose to use". Never name a pesticide dose.
- Write explanation and steps in the requested language.`;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const { supabase, user } = await requireUser(req);
    const body = await readJson(req);
    const crop = String(body.crop ?? "").trim();
    const paths = Array.isArray(body.image_paths) ? body.image_paths.map(String) : [];
    const language = pickLanguage(body.language);
    // deno-lint-ignore no-explicit-any
    const cnn = body.cnn as any | undefined;
    if (!crop) throw new HttpError(400, "crop is required.");
    if (paths.length < 1 || paths.length > 5) throw new HttpError(400, "Send 1 to 5 photos.");
    if (paths.some((p: string) => !p.startsWith(`${user.id}/`))) throw new HttpError(403, "Photos must be in your own folder.");

    const parts: Part[] = [];
    for (const p of paths) {
      const { data, error } = await supabase.storage.from("leaf-images").download(p);
      if (error || !data) throw new HttpError(404, `Photo not found: ${p}`);
      parts.push({ inlineData: { mimeType: data.type || "image/jpeg", data: toBase64(new Uint8Array(await data.arrayBuffer())) } });
    }
    parts.push({ text: JSON.stringify({
      crop, language: LANGUAGE_NAME[language],
      on_phone_model: cnn ? { top_label: cnn.label, top3: cnn.top3 } : "not available for this crop",
    }) });

    let vision: Vision | null = null;
    try {
      vision = await gemini<Vision>(SYSTEM, parts, SCHEMA);
    } catch (e) {
      console.error("Gemini vision failed", e);
    }

    // Trust the CNN only when it is confident AND Gemini agrees.
    let status: "ok" | "low_confidence" | "needs_expert";
    let finalLabel: string;
    let confidence: number | null = null;
    let basis: string;
    if (cnn && cnn.confidence >= CNN_THRESHOLD && vision?.agrees_with_cnn) {
      status = "ok"; finalLabel = cnn.label; confidence = cnn.confidence; basis = "phone_model_and_gemini_agree";
    } else if (cnn && vision) {
      status = "needs_expert"; finalLabel = cnn.label; confidence = cnn.confidence; basis = "models_disagree_or_low_confidence";
    } else if (cnn) {
      status = cnn.confidence >= CNN_THRESHOLD ? "ok" : "needs_expert"; finalLabel = cnn.label; confidence = cnn.confidence; basis = "phone_model_only";
    } else if (vision) {
      status = "low_confidence"; finalLabel = vision.likely_disease; basis = "gemini_only_no_confidence_score";
    } else {
      throw new HttpError(503, "Could not check the photos right now. Please try again later.");
    }
    if (vision?.image_quality === "poor" || vision?.matches_crop === false) status = "needs_expert";

    const result = {
      label: finalLabel, confidence, status, basis,
      alternative: vision && cnn && !vision.agrees_with_cnn ? vision.likely_disease : null,
      severity: vision?.severity ?? null,
      explanation: vision?.explanation ?? null,
      steps: vision?.steps ?? [],
      retake_photos: vision?.image_quality === "poor",
      disclaimer: language === "hi" ? "यह AI जांच है, लैब जांच नहीं।" : "An AI check, not a lab diagnosis.",
    };
    const { data: saved, error: saveErr } = await supabase.from("disease_scans").insert({
      user_id: user.id, field_id: body.field_id ?? null, crop, image_paths: paths,
      cnn_result: cnn ?? null, llm_result: vision, final_label: finalLabel, confidence, status,
    }).select("id, created_at").single();
    if (saveErr) console.error(saveErr);
    return json({ ...result, scan_id: saved?.id ?? null, created_at: saved?.created_at ?? null });
  } catch (e) {
    return errorResponse(e);
  }
});
