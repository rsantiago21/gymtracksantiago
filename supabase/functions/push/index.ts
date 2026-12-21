// supabase/functions/push/index.ts
// Avisos con la pantalla bloqueada de GymTrack (la app llama acá).
// Pide sesión iniciada (deja "Verify JWT" encendido).
//
// Acciones (POST JSON):
//   { action: "key" }                            → { key } clave pública VAPID
//   { action: "subscribe", subscription }        guarda el iPhone del usuario
//   { action: "unsubscribe", endpoint }
//   { action: "schedule", group, items: [{ at, title, body, tag }] }
//        reemplaza los avisos pendientes de ese grupo ("rest" o "apnea")
//   { action: "cancel", group }
// Quien los manda a la hora es la función "push-send".
//
// Secreto en Supabase (Edge Functions → Secrets):
//   VAPID_PRIVATE_KEY  la clave privada en formato JWK (texto JSON) que da
//                      `npx @pushforge/builder vapid`
// SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY ya vienen puestos por Supabase.

import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });
}

const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);

// Clave pública = punto sin comprimir (0x04 || x || y) en base64url.
function publicKeyFromJwk(jwk: { x?: string; y?: string }): string {
  const dec = (s: string) => {
    const b = atob(s.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - (s.length % 4)) % 4));
    return Uint8Array.from(b, (c) => c.charCodeAt(0));
  };
  const x = dec(jwk.x || ""), y = dec(jwk.y || "");
  const out = new Uint8Array(1 + x.length + y.length);
  out[0] = 4; out.set(x, 1); out.set(y, 1 + x.length);
  let bin = "";
  out.forEach((v) => (bin += String.fromCharCode(v)));
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

const GROUPS = new Set(["rest", "apnea"]);
const clip = (v: unknown, n: number) => String(v ?? "").slice(0, n);

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "Método no permitido" }, 405);

  const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  const { data: auth, error: authErr } = await admin.auth.getUser(jwt);
  const user = auth?.user;
  if (authErr || !user) return json({ error: "Sin sesión" }, 401);

  let body: Record<string, any>;
  try { body = await req.json(); } catch { return json({ error: "Pedido inválido" }, 400); }

  switch (body.action) {
    case "key": {
      const raw = Deno.env.get("VAPID_PRIVATE_KEY");
      if (!raw) return json({ error: "Falta el secreto VAPID_PRIVATE_KEY" }, 500);
      try { return json({ key: publicKeyFromJwk(JSON.parse(raw)) }); }
      catch { return json({ error: "VAPID_PRIVATE_KEY no es un JWK válido" }, 500); }
    }

    case "subscribe": {
      const s = body.subscription || {};
      const endpoint = clip(s.endpoint, 1000);
      const p256dh = clip(s.keys?.p256dh, 200);
      const authKey = clip(s.keys?.auth, 100);
      if (!endpoint.startsWith("https://") || !p256dh || !authKey) {
        return json({ error: "Suscripción inválida" }, 400);
      }
      const { error } = await admin.from("push_subscriptions").upsert({
        endpoint, user_id: user.id, p256dh, auth: authKey,
        updated_at: new Date().toISOString(),
      }, { onConflict: "endpoint" });
      if (error) return json({ error: error.message }, 500);
      return json({ ok: true });
    }

    case "unsubscribe": {
      await admin.from("push_subscriptions").delete()
        .eq("user_id", user.id).eq("endpoint", clip(body.endpoint, 1000));
      return json({ ok: true });
    }

    case "schedule":
    case "cancel": {
      const group = clip(body.group, 20);
      if (!GROUPS.has(group)) return json({ error: "Grupo inválido" }, 400);
      const del = await admin.from("push_queue").delete()
        .eq("user_id", user.id).eq("grp", group);
      if (del.error) return json({ error: del.error.message }, 500);
      if (body.action === "cancel") return json({ ok: true });

      const now = Date.now();
      const rows = (Array.isArray(body.items) ? body.items : [])
        .slice(0, 120)
        .map((i: any) => ({ t: Date.parse(i?.at), i }))
        .filter(({ t }) => Number.isFinite(t) && t > now - 60_000 && t < now + 4 * 3600_000)
        .map(({ t, i }) => ({
          user_id: user.id,
          grp: group,
          send_at: new Date(t).toISOString(),
          title: clip(i.title, 80) || "GymTrack",
          body: clip(i.body, 200),
          tag: clip(i.tag, 40),
        }));
      if (rows.length) {
        const ins = await admin.from("push_queue").insert(rows);
        if (ins.error) return json({ error: ins.error.message }, 500);
      }
      return json({ ok: true, scheduled: rows.length });
    }

    default:
      return json({ error: "Acción desconocida" }, 400);
  }
});
