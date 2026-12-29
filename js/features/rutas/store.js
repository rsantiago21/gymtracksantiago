// =========================================================
// js/features/rutas/store.js
// Rutas guardadas en el teléfono (IndexedDB: aguanta rutas largas,
// localStorage se llena rápido). Más adelante se copian a Supabase.
// =========================================================

const DB_NAME = 'gymtrack-rutas';
const STORE = 'routes';
const DRAFT_KEY = '__recording__';
let _db = null;

function open() {
  if (_db) return Promise.resolve(_db);
  return new Promise((resolve, reject) => {
    const req = indexedDB.open(DB_NAME, 1);
    req.onupgradeneeded = () => {
      const db = req.result;
      if (!db.objectStoreNames.contains(STORE)) db.createObjectStore(STORE, { keyPath: 'id' });
      if (!db.objectStoreNames.contains('meta')) db.createObjectStore('meta');
    };
    req.onsuccess = () => { _db = req.result; resolve(_db); };
    req.onerror = () => reject(req.error);
  });
}

function tx(store, mode, fn) {
  return open().then(db => new Promise((resolve, reject) => {
    const t = db.transaction(store, mode);
    const s = t.objectStore(store);
    let out;
    Promise.resolve(fn(s)).then(r => { out = r; });
    t.oncomplete = () => resolve(out?.result !== undefined ? out.result : out);
    t.onerror = () => reject(t.error);
    t.onabort = () => reject(t.error);
  }));
}

export async function listRoutes() {
  const all = await tx(STORE, 'readonly', s => s.getAll());
  return (all || []).sort((a, b) => (b.startedAt || b.createdAt) - (a.startedAt || a.createdAt));
}
export function getRoute(id) { return tx(STORE, 'readonly', s => s.get(id)); }
export function saveRoute(route) { return tx(STORE, 'readwrite', s => s.put(route)); }
export function deleteRoute(id) { return tx(STORE, 'readwrite', s => s.delete(id)); }

// Grabación en curso: se guarda cada pocos segundos para no perderla si la
// página se cierra o el teléfono se queda sin batería.
export function saveDraft(draft) { return tx('meta', 'readwrite', s => s.put(draft, DRAFT_KEY)); }
export function loadDraft() { return tx('meta', 'readonly', s => s.get(DRAFT_KEY)); }
export function clearDraft() { return tx('meta', 'readwrite', s => s.delete(DRAFT_KEY)); }
