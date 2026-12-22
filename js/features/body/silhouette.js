// =========================================================
// js/features/body/silhouette.js
// Componente reutilizable de la silueta.
// Modos: 'heat' (dashboard), 'picker' (log), 'measure' (medidas).
// =========================================================
import { SILHOUETTE_SVG } from './silhouette-paths.js';
import { femaleSilhouetteSvg } from './silhouette-female.js';
import { state } from '../../core/state.js';
import {
  ZONES, ZONE_TO_PIECES, PIECE_TO_ZONE,
} from './muscle-map.js';
import { recoveryColor } from './recovery.js';

// ---------------------------------------------------------
// Construye un mapa pieza → elemento SVG, cacheado por root
// ---------------------------------------------------------
function collectPieces(root) {
  const map = {};
  root.querySelectorAll('.sil-piece[data-zone]').forEach(el => {
    map[el.id] = el;
  });
  return map;
}

// ---------------------------------------------------------
// Aplica un color (o clase) a todas las piezas de una zona
// ---------------------------------------------------------
function setZoneClass(pieceMap, zoneId, className, on) {
  const pieces = ZONE_TO_PIECES[zoneId] || [];
  pieces.forEach(pid => {
    const el = pieceMap[pid];
    if (!el) return;
    el.classList.toggle(className, on);
  });
}

// ---------------------------------------------------------
// Limpia el estado de todas las piezas
// ---------------------------------------------------------
function clearAllStates(pieceMap) {
  Object.values(pieceMap).forEach(el => {
    el.classList.remove('is-active', 'is-heat', 'is-dim', 'is-rec');
    el.style.removeProperty('--heat');
    el.style.removeProperty('--rec');
    el.style.removeProperty('--rec-color');
    el.style.removeProperty('fill');
  });
}

// ---------------------------------------------------------
// Pinta el heatmap. Varias zonas pueden compartir piezas del dibujo
// (p. ej. deltoides frontal y lateral usan el mismo hombro): cada pieza
// toma el valor más alto de sus zonas, en vez del último que se pintó.
// ---------------------------------------------------------
function applyHeat(pieceMap, heat) {
  const byPiece = {};
  Object.entries(heat || {}).forEach(([zoneId, value]) => {
    const intensity = Math.max(0, Math.min(1, +value || 0));
    if (intensity <= 0) return;
    (ZONE_TO_PIECES[zoneId] || []).forEach(pid => {
      byPiece[pid] = Math.max(byPiece[pid] || 0, intensity);
    });
  });
  Object.entries(byPiece).forEach(([pid, intensity]) => {
    const el = pieceMap[pid];
    if (!el) return;
    el.classList.add('is-heat');
    el.style.setProperty('--heat', String(intensity));
  });
}

// ---------------------------------------------------------
// Pinta la recuperación: { zona: 0..1 } (0 recién entrenado, 1 listo).
// Si varias zonas comparten una pieza, manda la menos recuperada.
// ---------------------------------------------------------
function applyRecovery(pieceMap, rec) {
  const byPiece = {};
  Object.entries(rec || {}).forEach(([zoneId, value]) => {
    const pct = Math.max(0, Math.min(1, +value || 0));
    (ZONE_TO_PIECES[zoneId] || []).forEach(pid => {
      byPiece[pid] = pid in byPiece ? Math.min(byPiece[pid], pct) : pct;
    });
  });
  Object.entries(byPiece).forEach(([pid, pct]) => {
    const el = pieceMap[pid];
    if (!el) return;
    el.classList.add('is-rec');
    el.style.setProperty('--rec', pct.toFixed(3));
    el.style.setProperty('--rec-color', recoveryColor(pct));
  });
}

// El pecho es una sola pieza con un solo color (el de la parte más
// trabajada), sin líneas encima. Los dos lados quedan separados como
// los demás músculos. Alto, medio y bajo se ven al tocarlo,
// en la ficha del músculo.

// ---------------------------------------------------------
// Cuerpo elegido en Perfil ('male' | 'female'). Si nunca se eligió,
// sigue el sexo del perfil.
// ---------------------------------------------------------
export function silhouetteBody() {
  // El sexo del perfil manda; el ajuste guardado queda solo si no hay sexo
  const sex = state.db?.userProfile?.sex;
  if (sex === 'f') return 'female';
  if (sex === 'm') return 'male';
  const pick = state.settings?.silhouette;
  return pick === 'female' ? 'female' : 'male';
}

// ---------------------------------------------------------
// RENDER PRINCIPAL
// ---------------------------------------------------------
export function renderSilhouette(container, options = {}) {
  const {
    view = 'front',             // 'front' | 'back'
    mode = 'heat',              // 'heat' | 'recovery' | 'picker' | 'measure'
    activeZones = [],           // zonas resaltadas (picker)
    heat = {},                  // { zoneId: 0..1 } (heat)
    recovery = {},              // { zoneId: 0..1 } (recovery: 0 cansado, 1 listo)
    selectedMeasure = null,     // no usado por ahora (measure)
    onZoneTap = null,           // (zoneId) => {}
    onViewChange = null,        // (view) => {}
    showToggle = true,
    body = silhouetteBody()     // 'male' | 'female'
  } = options;

  // Inyecta el SVG si no está
  // Siempre limpia y vuelve a inyectar (evita estados residuales)
container.innerHTML = body === 'female' ? femaleSilhouetteSvg() : SILHOUETTE_SVG;
const svg = container.querySelector('#gymtrack-silhouette');
  const frontG = svg.querySelector('[data-view="front"]');
  const backG  = svg.querySelector('[data-view="back"]');

  // Alterna la vista visible
  frontG.classList.toggle('hidden', view !== 'front');
  backG.classList.toggle('hidden', view !== 'back');

  // Cachea las piezas
  const pieceMap = collectPieces(svg);
  clearAllStates(pieceMap);

  // Aplica estado según modo
  if (mode === 'heat') {
    applyHeat(pieceMap, heat);
  } else if (mode === 'recovery') {
    applyRecovery(pieceMap, recovery);
  } else if (mode === 'picker') {
    activeZones.forEach(z => setZoneClass(pieceMap, z, 'is-active', true));
  } else if (mode === 'measure') {
    // En modo medida no coloreamos zonas; los hotspots son otra capa
  }

  // Click en zonas (solo en picker)
 if (onZoneTap) {
  svg.querySelectorAll('.sil-piece[data-zone]').forEach(el => {
    el.style.pointerEvents = 'auto';
    el.onclick = (ev) => {
      ev.stopPropagation();
      onZoneTap(el.dataset.zone, el.dataset.label || null, el.dataset.subzone || null);
    };
  });
} else {
  svg.querySelectorAll('.sil-piece').forEach(el => {
    el.style.pointerEvents = 'none';
  });
}

  // Botón de girar
  let toggleBtn = container.querySelector('.sil-toggle');
  if (showToggle) {
    if (!toggleBtn) {
      toggleBtn = document.createElement('button');
      toggleBtn.className = 'sil-toggle';
      toggleBtn.type = 'button';
      toggleBtn.setAttribute('aria-label', 'Girar silueta');
      toggleBtn.innerHTML = `
        <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
          <path d="M21 12a9 9 0 1 1-3-6.7"/>
          <polyline points="21 3 21 9 15 9"/>
        </svg>`;
      container.appendChild(toggleBtn);
    }
    toggleBtn.onclick = () => {
      const next = view === 'front' ? 'back' : 'front';
      if (onViewChange) onViewChange(next);
      else {
        // Si no hay callback, alterna localmente
        frontG.classList.toggle('hidden', next !== 'front');
        backG.classList.toggle('hidden', next !== 'back');
      }
    };
  } else if (toggleBtn) {
    toggleBtn.remove();
  }

  // Devuelve handle para actualizaciones parciales
  return {
    svg,
    pieceMap,
    setHeat(newHeat) {
      // Limpia solo heat
      Object.values(pieceMap).forEach(el => {
        if (el.classList.contains('is-heat')) {
          el.classList.remove('is-heat');
          el.style.removeProperty('--heat');
          el.style.removeProperty('fill');
        }
      });
      applyHeat(pieceMap, newHeat);
    },
    setActive(newActive) {
      Object.values(pieceMap).forEach(el => el.classList.remove('is-active'));
      newActive.forEach(z => setZoneClass(pieceMap, z, 'is-active', true));
    },
    switchView(next) {
      frontG.classList.toggle('hidden', next !== 'front');
      backG.classList.toggle('hidden', next !== 'back');
    },
    destroy() {
      container.innerHTML = '';
    }
  };
}
