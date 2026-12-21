// supabase/functions/push-send/index.ts
// Manda a la hora los avisos pendientes de push_queue (fin de descanso,
// fases de apnea). La llama la tarea programada de la base de datos
// (sql/2026-12-21-avisos-push.sql) solo cuando hay algo que mandar.
//
// Instalarla con "Verify JWT" APAGADO: se protege con el secreto propio.
// Secretos en Supabase (Edge Functions → Secrets):
//   VAPID_PRIVATE_KEY  (el mismo de la función "push")
//   PUSH_CRON_SECRET   un texto largo al azar; el mismo que va en el SQL
//   VAPID_CONTACT      (opcional) p. ej. "mailto:tu@correo.com"

import { createClient } from "npm:@supabase/supabase-js@2";
import { buildPushHTTPRequest } from "npm:@pushforge/builder@2.0.5";

const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);

Deno.serve(async (req) => {
  const secret = Deno.env.get("PUSH_CRON_SECRET");
  if (!secret || req.headers.get("x-cron-secret") !== secret) {
    return new Response("No autorizado", { status: 401 });
  }
  const raw = Deno.env.get("VAPID_PRIVATE_KEY");
  if (!raw) return new Response("Falta VAPID_PRIVATE_KEY", { status: 500 });
  const privateJWK = JSON.parse(raw);
  const contact = Deno.env.get("VAPID_CONTACT") || "mailto:gymtrack@example.com";

  // Tomar (y borrar) los avisos que ya tocan. Borrar primero evita que dos
  // llamadas seguidas manden el mismo aviso dos veces.
  const { data: due, error } = await admin.from("push_queue").delete()
    .lte("send_at", new Date(Date.now() + 1000).toISOString())
    .select("user_id, send_at, title, body, tag");
  if (error) return new Response(error.message, { status: 500 });
  if (!due?.length) return new Response("0");

  // Viejos de más de 2 minutos ya no sirven (p. ej. el servidor estuvo caído).
  const fresh = due.filter((d) => Date.now() - Date.parse(d.send_at) < 120_000);
  const users = [...new Set(fresh.map((d) => d.user_id))];
  if (!users.length) return new Response("0");
  const { data: subs } = await admin.from("push_subscriptions")
    .select("endpoint, user_id, p256dh, auth").in("user_id", users);

  let sent = 0;
  const dead = new Set<string>();
  await Promise.all(fresh.flatMap((d) =>
    (subs || []).filter((s) => s.user_id === d.user_id).map(async (s) => {
      try {
        const { endpoint, headers, body } = await buildPushHTTPRequest({
          privateJWK,
          subscription: { endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } },
          message: {
            payload: { title: d.title, body: d.body, tag: d.tag },
            adminContact: contact,
            options: { ttl: 120, urgency: "high" },
          },
        });
        const res = await fetch(endpoint, { method: "POST", headers, body });
        if (res.status === 404 || res.status === 410) dead.add(s.endpoint);
        else if (res.ok) sent++;
        else console.warn("push", res.status, await res.text().catch(() => ""));
      } catch (e) {
        console.warn("push error", e);
      }
    })
  ));
  if (dead.size) await admin.from("push_subscriptions").delete().in("endpoint", [...dead]);
  return new Response(String(sent));
});
