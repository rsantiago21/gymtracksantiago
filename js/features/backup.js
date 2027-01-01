// =========================================================
// js/features/backup.js
// Copia de seguridad de lo que vive SOLO en este teléfono: las fotos de
// progreso y la comida (con sus metas y escaneos). Los entrenos, las rutinas
// y las medidas ya están en la cuenta.
//
// Es un .zip con datos.json y fotos/AAAA-MM-DD-pose.jpg. La app nativa arma
// y lee el mismo archivo (GymTrackCore/Datos/Backup.swift), así que también
// sirve para pasar las fotos y la comida de una a la otra.
//
// Recuperar solo agrega lo que falta: nunca borra ni reemplaza nada.
// =========================================================
import { $, todayLocalISO } from '../core/utils.js';
import { zipParts, readZip } from '../core/zip.js';
import { shareFile } from '../core/share-file.js';
import { loadFood, saveFood, notifyFood } from './food/data.js';
import { loadPlan, savePlan } from './food/plan.js';
import { loadScans, loadTargetSettings, restoreTargets } from './food/targets.js';
import { allPhotos, addPhoto, POSES, renderPhotosCard } from './progress/photos.js';

const PHOTO = /^fotos\/(\d{4}-\d{2}-\d{2})-([a-z]+)\.jpg$/;
const count = (n, one, many) => `${n} ${n === 1 ? one : many}`;

// Lo que falta de una lista, por id.
export function missing(mine, theirs) {
  const have = new Set((mine || []).map(x => String(x.id)));
  return (Array.isArray(theirs) ? theirs : []).filter(x => x && x.id != null && !have.has(String(x.id)));
}

export async function makeBackup() {
  const food = loadFood(), photos = await allPhotos();
  const data = {
    app: 'GymTrack', version: 1, created: new Date().toISOString(),
    food: { entries: food.entries, goals: food.goals, saved: food.saved, foods: food.foods, targets: loadTargetSettings(), scans: loadScans(), plan: loadPlan() }
  };
  const files = [{ name: 'datos.json', bytes: new TextEncoder().encode(JSON.stringify(data)) }];
  for (const p of photos) files.push({ name: `fotos/${p.date}-${p.pose}.jpg`, bytes: new Uint8Array(await p.blob.arrayBuffer()) });
  return {
    file: new File(zipParts(files), `GymTrack copia ${todayLocalISO()}.zip`, { type: 'application/zip' }),
    photos: photos.length, foods: food.entries.length
  };
}

export async function restoreBackup(file) {
  const zip = readZip(new Uint8Array(await file.arrayBuffer()));
  // El Finder mete todo en una carpeta si se vuelve a comprimir a mano.
  const names = [...zip.keys()].filter(n => !n.startsWith('__MACOSX')), root = names.find(n => /(^|\/)datos\.json$/.test(n))?.replace(/datos\.json$/, '');
  if (root == null) throw new Error('Este archivo no es una copia de GymTrack.');
  let data;
  try { data = JSON.parse(new TextDecoder().decode(await zip.get(root + 'datos.json')())); } catch { throw new Error('La copia está dañada.'); }
  if (data?.app !== 'GymTrack' || !data.food) throw new Error('Este archivo no es una copia de GymTrack.');
  if (data.version > 1) throw new Error('Esta copia es de una versión más nueva de la app. Actualizá GymTrack y probá de nuevo.');

  const mine = loadFood(), entries = missing(mine.entries, data.food.entries), saved = missing(mine.saved, data.food.saved), foods = missing(mine.foods, data.food.foods);
  const hasGoals = mine.goals && (mine.goals.protein_g || mine.goals.kcal || mine.goals.auto != null);
  saveFood({ ...mine, entries: [...mine.entries, ...entries], saved: [...mine.saved, ...saved], foods: [...mine.foods, ...foods], goals: hasGoals ? mine.goals : (data.food.goals || mine.goals) });
  const scans = missing(loadScans(), data.food.scans);
  restoreTargets(data.food.targets, scans);
  if (!loadPlan() && ['auto', 'text'].includes(data.food.plan?.kind)) savePlan(data.food.plan);

  const have = new Set((await allPhotos()).map(p => `${p.date}|${p.pose}`));
  let photos = 0, failed = 0;
  for (const n of names) {
    const m = n.startsWith(root) && n.slice(root.length).match(PHOTO);
    if (!m || !POSES.some(p => p.id === m[2]) || have.has(`${m[1]}|${m[2]}`)) continue;
    try { await addPhoto(m[1], m[2], new Blob([await zip.get(n)()], { type: 'image/jpeg' })); photos++; } catch { failed++; }
  }
  notifyFood();
  try { renderPhotosCard(); } catch {}
  return { photos, failed, foods: entries.length, others: saved.length + foods.length + scans.length };
}

export function restoredText(r) {
  const bits = [r.photos && count(r.photos, 'foto', 'fotos'), r.foods && count(r.foods, 'alimento anotado', 'alimentos anotados'),
    r.others && count(r.others, 'comida guardada, producto o escaneo', 'comidas guardadas, productos y escaneos')].filter(Boolean);
  const text = bits.length ? `Listo, se recuperó: ${bits.join(', ')}. Lo que ya tenías quedó igual.` : 'Ya tenías todo lo de esta copia.';
  return r.failed ? `${text} No se pudieron guardar ${count(r.failed, 'foto', 'fotos')}: puede faltar espacio.` : text;
}

// ---------- Ajustes ----------
export const backupSectionHtml = () => `
  <div class="settings-section">
    <h3>Copia de seguridad</h3>
    <p class="muted backup-note">Tus fotos de progreso y tu comida están solo en este teléfono. Guardá una copia en Archivos o iCloud. La misma copia sirve en la app de iPhone y en la web.</p>
    <div class="backup-btns">
      <button type="button" class="secondary" id="backupSave">Guardar copia</button>
      <button type="button" class="secondary" id="backupLoad">Recuperar copia</button>
    </div>
    <input type="file" id="backupFile" accept=".zip,application/zip" hidden>
    <p class="backup-msg hidden" id="backupMsg" role="status"></p>
  </div>`;

export function bindBackup() {
  const save = $('#backupSave'), load = $('#backupLoad'), file = $('#backupFile'), msg = $('#backupMsg');
  if (!save) return;
  const label = save.innerHTML;
  const say = (t, bad = false) => { msg.textContent = t; msg.classList.toggle('hidden', !t); msg.classList.toggle('is-bad', bad); };
  let ready = null;
  save.onclick = async () => {
    if (save.disabled) return;
    save.disabled = true; say('');
    try {
      ready ||= await makeBackup();
      const how = await shareFile(ready.file);
      // El iPhone pide un toque nuevo si armar la copia tardó: ya está lista.
      if (how === 'retry') { save.innerHTML = 'Copia lista: tocá para guardarla'; return; }
      if (how !== 'cancel') say(`Copia con ${count(ready.photos, 'foto', 'fotos')} y ${count(ready.foods, 'alimento anotado', 'alimentos anotados')}.`);
      save.innerHTML = label; ready = null;
    } catch (e) { say('No se pudo armar la copia: ' + (e.message || e), true); save.innerHTML = label; ready = null; }
    finally { save.disabled = false; }
  };
  load.onclick = () => file.click();
  file.onchange = async () => {
    const f = file.files[0]; file.value = '';
    if (!f) return;
    load.disabled = true; say('Recuperando…');
    try { say(restoredText(await restoreBackup(f))); } catch (e) { say(e.message || String(e), true); }
    load.disabled = false;
  };
}
