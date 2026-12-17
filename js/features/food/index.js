// =========================================================
// js/features/food/index.js
// Comida (prueba): anotar comidas con proteína y calorías y ver
// el total del día. Se abre solo desde un botón en Progreso.
//
// Por ahora los datos viven en este teléfono (localStorage), así
// funciona sin cambios en la base de datos. Si la prueba gusta,
// sql/2026-12-17-comida.sql deja lista una tabla en Supabase para guardarlos
// en la cuenta.
// =========================================================
import { esc, parseNum, todayLocalISO } from '../../core/utils.js';
import { state } from '../../core/state.js';

const KEY_PREFIX = 'gymtrack_food_v1';

// ---------- Datos ----------
function storageKey() {
  const uid = state.session?.user?.id || 'local';
  return `${KEY_PREFIX}:${uid}`;
}

function loadFood() {
  try {
    const raw = JSON.parse(localStorage.getItem(storageKey()) || 'null');
    return {
      entries: Array.isArray(raw?.entries) ? raw.entries : [],
      goals: raw?.goals || { protein_g: null, kcal: null }
    };
  } catch {
    return { entries: [], goals: { protein_g: null, kcal: null } };
  }
}

function saveFood(data) {
  localStorage.setItem(storageKey(), JSON.stringify(data));
}

function newId() {
  return 'f' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
}

// ---------- Fechas ----------
function shiftDate(iso, days) {
  const [y, m, d] = iso.split('-').map(Number);
  const dt = new Date(y, m - 1, d + days);
  const mm = String(dt.getMonth() + 1).padStart(2, '0');
  const dd = String(dt.getDate()).padStart(2, '0');
  return `${dt.getFullYear()}-${mm}-${dd}`;
}

function dateLabel(iso) {
  const today = todayLocalISO();
  if (iso === today) return 'Hoy';
  if (iso === shiftDate(today, -1)) return 'Ayer';
  const [y, m, d] = iso.split('-').map(Number);
  return new Date(y, m - 1, d).toLocaleDateString('es-CR', {
    weekday: 'short', day: 'numeric', month: 'short'
  });
}

function fmtNum(n) {
  const v = Math.round((+n || 0) * 10) / 10;
  return Number.isInteger(v) ? String(v) : v.toFixed(1).replace('.', ',');
}

function fmtTime(ts) {
  if (!ts) return '';
  return new Date(ts).toLocaleTimeString('es-CR', { hour: 'numeric', minute: '2-digit' });
}

// Comidas recientes distintas (para repetir rápido)
function recentFoods(entries, limit = 6) {
  const seen = new Set();
  const out = [];
  [...entries]
    .sort((a, b) => (b.created_at || 0) - (a.created_at || 0))
    .forEach(e => {
      const k = (e.name || '').trim().toLowerCase();
      if (!k || seen.has(k)) return;
      seen.add(k);
      out.push(e);
    });
  return out.slice(0, limit);
}

// ---------- Modal ----------
export function openFoodLog() {
  document.getElementById('foodModal')?.remove();

  let day = todayLocalISO();
  let editingId = null;
  let goalsOpen = false;
  let pendingDel = null; // primer toque en × pide confirmar

  const modal = document.createElement('div');
  modal.className = 'measure-modal food-modal';
  modal.id = 'foodModal';
  modal.innerHTML = `
    <div class="measure-modal-box food-box">
      <div class="panel-head">
        <div>
          <h2>Comida</h2>
          <p class="muted food-sub">Prueba · se guarda en este teléfono</p>
        </div>
        <button class="close" type="button" data-close aria-label="Cerrar">×</button>
      </div>
      <div id="foodContent"></div>
    </div>`;
  document.body.appendChild(modal);

  const close = () => modal.remove();
  modal.querySelector('[data-close]').onclick = close;
  modal.onclick = e => { if (e.target === modal) close(); };

  const content = modal.querySelector('#foodContent');

  function render() {
    const data = loadFood();
    const today = todayLocalISO();
    const dayEntries = data.entries
      .filter(e => e.date === day)
      .sort((a, b) => (a.created_at || 0) - (b.created_at || 0));
    const totP = dayEntries.reduce((s, e) => s + (+e.protein_g || 0), 0);
    const totK = dayEntries.reduce((s, e) => s + (+e.kcal || 0), 0);
    const g = data.goals || {};
    const editing = editingId ? data.entries.find(e => e.id === editingId) : null;
    if (editingId && !editing) editingId = null;

    const bar = (val, goal) => {
      if (!goal) return '';
      const pct = Math.min(100, Math.round((val / goal) * 100));
      return `<div class="food-bar"><span style="width:${pct}%"></span></div>`;
    };

    const recent = recentFoods(data.entries);

    content.innerHTML = `
      <div class="food-daynav">
        <button type="button" class="icon-btn" data-day="-1" aria-label="Día anterior">‹</button>
        <button type="button" class="food-daylabel" data-day="today">${esc(dateLabel(day))}</button>
        <button type="button" class="icon-btn" data-day="1" aria-label="Día siguiente" ${day >= today ? 'disabled' : ''}>›</button>
      </div>

      <div class="food-totals">
        <div class="food-total">
          <span>Proteína</span>
          <b>${fmtNum(totP)}<small> g</small></b>
          ${g.protein_g ? `<small class="muted">de ${fmtNum(g.protein_g)} g</small>` : ''}
          ${bar(totP, g.protein_g)}
        </div>
        <div class="food-total">
          <span>Calorías</span>
          <b>${fmtNum(totK)}<small> kcal</small></b>
          ${g.kcal ? `<small class="muted">de ${fmtNum(g.kcal)} kcal</small>` : ''}
          ${bar(totK, g.kcal)}
        </div>
      </div>

      <button type="button" class="ghost-btn food-goals-toggle" data-act="goals">
        ${g.protein_g || g.kcal ? 'Cambiar metas del día' : 'Poner metas del día (opcional)'}
      </button>
      ${goalsOpen ? `
        <div class="food-form food-goals">
          <label><span class="muted">Meta proteína (g)</span>
            <input id="fgProt" class="input" type="text" inputmode="decimal" data-numeric="decimal" value="${g.protein_g ?? ''}"></label>
          <label><span class="muted">Meta calorías (kcal)</span>
            <input id="fgKcal" class="input" type="text" inputmode="numeric" data-numeric="integer" value="${g.kcal ?? ''}"></label>
          <button type="button" class="primary" data-act="saveGoals">Guardar metas</button>
        </div>` : ''}

      <div class="food-form">
        <h3 class="food-form-title">${editing ? 'Editar comida' : 'Añadir comida'}</h3>
        <input id="ffName" class="input" type="text" placeholder="Ej. Pollo con arroz" maxlength="80" value="${esc(editing?.name || '')}">
        <div class="food-form-row">
          <label><span class="muted">Proteína (g)</span>
            <input id="ffProt" class="input" type="text" inputmode="decimal" data-numeric="decimal" placeholder="0" value="${editing ? esc(editing.protein_g ?? '') : ''}"></label>
          <label><span class="muted">Calorías (kcal)</span>
            <input id="ffKcal" class="input" type="text" inputmode="numeric" data-numeric="integer" placeholder="0" value="${editing ? esc(editing.kcal ?? '') : ''}"></label>
        </div>
        <p class="food-error" id="ffError" hidden></p>
        <div class="food-form-actions">
          ${editing ? '<button type="button" class="secondary" data-act="cancelEdit">Cancelar</button>' : ''}
          <button type="button" class="primary" data-act="save">${editing ? 'Guardar cambios' : 'Añadir'}</button>
        </div>
        ${!editing && recent.length ? `
          <div class="food-recent">
            <span class="muted">Repetir:</span>
            ${recent.map(r => `<button type="button" class="ghost-btn-sm" data-recent="${esc(r.id)}">${esc(r.name)}</button>`).join('')}
          </div>` : ''}
      </div>

      <div class="food-list">
        ${dayEntries.length ? dayEntries.map(e => `
          <div class="food-item${e.id === editingId ? ' editing' : ''}">
            <div class="food-item-info">
              <b>${esc(e.name || 'Comida')}</b>
              <small class="muted">${fmtNum(e.protein_g)} g proteína · ${fmtNum(e.kcal)} kcal${e.created_at ? ' · ' + esc(fmtTime(e.created_at)) : ''}</small>
            </div>
            <div class="food-item-actions">
              <button type="button" class="ghost-btn-sm" data-edit="${esc(e.id)}">Editar</button>
              ${pendingDel === e.id
                ? `<button type="button" class="ghost-btn-sm food-del confirm" data-del="${esc(e.id)}">¿Borrar?</button>`
                : `<button type="button" class="ghost-btn-sm food-del" data-del="${esc(e.id)}" aria-label="Borrar">×</button>`}
            </div>
          </div>`).join('') : `<p class="muted food-empty">No hay comidas anotadas ${day === today ? 'hoy' : 'este día'}.</p>`}
      </div>
    `;
  }

  function showError(msg) {
    const el = content.querySelector('#ffError');
    if (!el) return;
    el.textContent = msg;
    el.hidden = !msg;
  }

  content.onclick = (e) => {
    const btn = e.target.closest('button');
    if (!btn) return;

    // Cualquier otro toque cancela el "¿Borrar?" pendiente
    // (sin volver a pintar, para no borrar lo escrito en el formulario)
    if (pendingDel && btn.dataset.del !== pendingDel) {
      const c = content.querySelector('.food-del.confirm');
      if (c) { c.classList.remove('confirm'); c.textContent = '×'; c.setAttribute('aria-label', 'Borrar'); }
      pendingDel = null;
    }

    if (btn.dataset.day) {
      const today = todayLocalISO();
      if (btn.dataset.day === 'today') day = today;
      else {
        const next = shiftDate(day, +btn.dataset.day);
        day = next > today ? today : next;
      }
      editingId = null;
      render();
      return;
    }

    if (btn.dataset.recent) {
      const r = loadFood().entries.find(x => x.id === btn.dataset.recent);
      if (!r) return;
      content.querySelector('#ffName').value = r.name || '';
      content.querySelector('#ffProt').value = r.protein_g ?? '';
      content.querySelector('#ffKcal').value = r.kcal ?? '';
      return;
    }

    if (btn.dataset.edit) {
      editingId = btn.dataset.edit;
      render();
      content.querySelector('#ffName')?.focus();
      return;
    }

    if (btn.dataset.del) {
      const data = loadFood();
      const item = data.entries.find(x => x.id === btn.dataset.del);
      if (!item) return;
      if (pendingDel !== item.id) { pendingDel = item.id; render(); return; }
      pendingDel = null;
      data.entries = data.entries.filter(x => x.id !== item.id);
      saveFood(data);
      if (editingId === item.id) editingId = null;
      render();
      return;
    }

    const act = btn.dataset.act;
    if (act === 'goals') { goalsOpen = !goalsOpen; render(); return; }
    if (act === 'cancelEdit') { editingId = null; render(); return; }

    if (act === 'saveGoals') {
      const data = loadFood();
      const p = parseNum(content.querySelector('#fgProt').value);
      const k = parseNum(content.querySelector('#fgKcal').value);
      data.goals = { protein_g: p && p > 0 ? p : null, kcal: k && k > 0 ? Math.round(k) : null };
      saveFood(data);
      goalsOpen = false;
      render();
      return;
    }

    if (act === 'save') {
      const name = content.querySelector('#ffName').value.trim();
      const prot = parseNum(content.querySelector('#ffProt').value);
      const kcal = parseNum(content.querySelector('#ffKcal').value);
      if (!name && prot == null && kcal == null) { showError('Escribí qué comiste o sus números.'); return; }
      if ((prot != null && prot < 0) || (kcal != null && kcal < 0)) { showError('Los números no pueden ser negativos.'); return; }

      const data = loadFood();
      if (editingId) {
        const idx = data.entries.findIndex(x => x.id === editingId);
        if (idx >= 0) {
          data.entries[idx] = {
            ...data.entries[idx],
            name: name || 'Comida',
            protein_g: prot ?? 0,
            kcal: kcal != null ? Math.round(kcal) : 0
          };
        }
        editingId = null;
      } else {
        data.entries.push({
          id: newId(),
          date: day,
          name: name || 'Comida',
          protein_g: prot ?? 0,
          kcal: kcal != null ? Math.round(kcal) : 0,
          created_at: Date.now()
        });
      }
      saveFood(data);
      render();
    }
  };

  // Enter en el formulario = Añadir / Guardar
  content.addEventListener('keydown', (e) => {
    if (e.key !== 'Enter') return;
    if (!e.target.closest('.food-form') || e.target.closest('.food-goals')) return;
    e.preventDefault();
    content.querySelector('[data-act="save"]')?.click();
  });

  render();
}
