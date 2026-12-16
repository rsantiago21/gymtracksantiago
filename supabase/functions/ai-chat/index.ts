// supabase/functions/ai-chat/index.ts
// Coach IA de GymTrack: recibe { messages: [{ role: "user"|"assistant", text }], context }
// y responde { reply }. Si algo falla responde { error, detail } con el motivo real,
// que la app muestra en el chat.
//
// Secretos en Supabase (Edge Functions → Secrets):
//   GEMINI_API_KEY  (obligatorio) clave de Google AI Studio
//   GEMINI_MODEL    (opcional)    por defecto "gemini-flash-latest"

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SYSTEM = `Sos el coach de entrenamiento de GymTrack. Respondé en español, corto y claro,
con consejos prácticos y seguros sobre fuerza, hipertrofia, técnica, descanso y progresión.
Usá los datos del usuario que vienen abajo cuando ayuden. No des diagnósticos médicos:
si hay dolor o lesión, recomendá ver a un profesional.`;

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "Método no permitido" }, 405);

  const key = Deno.env.get("GEMINI_API_KEY");
  if (!key) return json({ error: "Falta el secreto GEMINI_API_KEY en Supabase" }, 500);
  const model = Deno.env.get("GEMINI_MODEL") || "gemini-flash-latest";

  let body: { messages?: { role: string; text: string }[]; context?: string };
  try { body = await req.json(); } catch { return json({ error: "Pedido inválido" }, 400); }

  const contents = (body.messages || [])
    .filter((m) => m && typeof m.text === "string" && m.text.trim())
    .slice(-20)
    .map((m) => ({ role: m.role === "assistant" ? "model" : "user", parts: [{ text: m.text }] }));
  // Gemini pide que la conversación empiece con el usuario.
  while (contents.length && contents[0].role !== "user") contents.shift();
  if (!contents.length) return json({ error: "No hay mensaje para responder" }, 400);

  const system = body.context ? `${SYSTEM}\n\nDatos del usuario:\n${body.context}` : SYSTEM;

  let res: Response;
  try {
    res = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json", "x-goog-api-key": key },
        body: JSON.stringify({
          systemInstruction: { parts: [{ text: system }] },
          contents,
          generationConfig: { temperature: 0.7, maxOutputTokens: 1024 },
        }),
      },
    );
  } catch (e) {
    return json({ error: "No se pudo llamar al modelo", detail: String(e) }, 502);
  }

  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    // Pasa a la app lo que dijo Gemini (modelo retirado, clave inválida, cuota...).
    return json({
      error: "Error del modelo",
      detail: `${model}: ${data?.error?.status || res.status} ${data?.error?.message || ""}`.trim(),
    }, 502);
  }

  const reply = (data?.candidates?.[0]?.content?.parts || [])
    .map((p: { text?: string }) => p.text || "")
    .join("")
    .trim();
  if (!reply) {
    const why = data?.promptFeedback?.blockReason || data?.candidates?.[0]?.finishReason || "sin texto";
    return json({ error: "El modelo no devolvió respuesta", detail: why }, 502);
  }
  return json({ reply });
});
