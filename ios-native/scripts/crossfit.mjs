// Genera, desde la web, lo que usan la base y la app de iPhone:
//   sql/2026-12-31-crossfit.sql                       los ejercicios de CrossFit para el catálogo general
//   Sources/GymTrackCore/Rutinas/RoutineTextData.swift  las mismas tablas para leer un entreno escrito
// Correr después de cambiar crossfit-moves.js o routine-text-data.js:
//   node ios-native/scripts/crossfit.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const load = f => import(pathToFileURL(path.join(repo, 'js/features', f)));
const { CROSSFIT, roleOf, crossfitGuide } = await load('workout/crossfit-moves.js');
const D = await load('routine-text-data.js');

// ---------- SQL ----------
const q = s => `'${String(s).replace(/'/g, "''")}'`;
const list = rows => rows.map(r => `  (${r.join(', ')})`).join(',\n');
const sql = `-- =========================================================
-- GymTrack: ${CROSSFIT.length} ejercicios de CrossFit para el catálogo general (31 dic 2026).
-- Pegar completo en Supabase > SQL Editor y ejecutar una vez.
--
-- Solo AGREGA. No cambia ni borra ejercicios, rutinas ni entrenos. Uno que ya esté en el
-- catálogo con el mismo nombre se salta, así que se puede volver a ejecutar sin problema.
-- Cada uno lleva sus porcentajes por músculo, que suman 100 y son estimaciones.
-- Es una sola instrucción: si algo falla, no se agrega nada.
-- Lo escribe ios-native/scripts/crossfit.mjs desde js/features/workout/crossfit-moves.js.
-- =========================================================
with nuevos(nombre, grupo, radar, tipo, movimiento, equipo, enfoque) as (values
${list(CROSSFIT.map(m => [m.name, m.group, m.radar, m.type, m.pattern, m.equipment, m.focus].map(q)))}
),
musculos(nombre, musculo, zona, rol, porcentaje) as (values
${list(CROSSFIT.flatMap(m => m.anatomy.map(a => [q(m.name), q(a.text), q(a.zone), q(roleOf(m, a)), a.pct])))}
),
agregados as (
  insert into public.exercises (user_id, name, muscle_group, radar_group, type, notes)
  select null, n.nombre, n.grupo, n.radar, n.tipo, ''
  from nuevos n
  where not exists (select 1 from public.exercises e where e.user_id is null and lower(e.name) = lower(n.nombre))
  returning id, name
),
con_musculos as (
  insert into public.exercise_anatomy (exercise_id, muscle_text, zone_id, role, estimate_percent)
  select a.id, m.musculo, m.zona,
         (jsonb_populate_record(null::public.exercise_anatomy, jsonb_build_object('role', m.rol))).role, m.porcentaje
  from agregados a join musculos m on m.nombre = a.name
  returning exercise_id
),
con_ficha as (
  insert into public.exercise_meta (exercise_id, movement_pattern, equipment, focus)
  select a.id, n.movimiento, n.equipo, n.enfoque
  from agregados a join nuevos n on n.nombre = a.name
  returning exercise_id
)
select (select count(*) from agregados) as ejercicios_agregados,
       (select count(distinct exercise_id) from con_musculos) as con_porcentajes,
       (select count(*) from con_ficha) as con_ficha;
`;
fs.writeFileSync(path.join(repo, 'sql/2026-12-31-crossfit.sql'), sql);

// ---------- Swift ----------
// Como texto: así Swift lo compila al instante y las tablas quedan iguales a las de la web.
const raw = (name, lines) => `    static let ${name} = #"""\n${lines.map(l => '    ' + l).join('\n')}\n    """#`;
const swift = `// Generado por ios-native/scripts/crossfit.mjs desde crossfit-moves.js y routine-text-data.js.
// No se edita a mano.
enum RoutineTextData {
    // nombre|tipo|grupo|radar|movimiento|equipo|enfoque|zona:músculo:rol:% ;...|otras formas,...|paso;paso;paso|dibujo|músculos en corto
${raw('moves', CROSSFIT.map(m => [m.name, m.type, m.group, m.radar, m.pattern, m.equipment, m.focus, m.anatomy.map(a => [a.zone, a.text, roleOf(m, a), a.pct].join(':')).join(';'), m.also.join(','), m.how.join(';'), crossfitGuide(m.name).img || '', crossfitGuide(m.name).muscles].join('|')))}
    // clave<tab>expresión
${raw('rules', Object.entries(D.RX).map(([k, v]) => `${k}\t${v}`))}
${raw('numbers', Object.entries(D.NUMBERS).map(([k, v]) => `${k} ${v}`))}
    // palabra<tab>formas de decirla
${raw('same', D.SAME.map(([to, from]) => `${to}\t${from}`))}
${raw('filler', [D.FILLER.join(' ')])}
${raw('also', Object.entries(D.CATALOG_ALSO).map(([k, v]) => `${k}\t${v}`))}
${raw('light', Object.entries(D.LIGHT).map(([k, v]) => `${k}\t${v}`))}
}
`;
fs.writeFileSync(path.join(repo, 'ios-native/Sources/GymTrackCore/Rutinas/RoutineTextData.swift'), swift);
console.log(`${CROSSFIT.length} ejercicios: sql/2026-12-31-crossfit.sql y RoutineTextData.swift`);
