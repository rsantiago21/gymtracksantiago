
import { USE_SUPABASE } from './config.js';
import * as SB from './supabase-client.js';

const KEY = 'gymtrack_v1';
const defaults = {
  exercises: [], routines: [], workouts: []
};

let db = { exercises: [], routines: [], workouts: [] };
let session = null;

const $ = s => document.querySelector(s);
const $$ = s => [...document.querySelectorAll(s)];
const esc = s => String(s).replace(/[&<>"']/g, m => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[m]));

// ---------- Carga local ----------
function loadLocal() {
  try {
    const stored = JSON.parse(localStorage.getItem(KEY) || 'null');
    if (!stored) return structuredClone(defaults);
    return {
      exercises: Array.isArray(stored.exercises) ? stored.exercises : [],
      routines:  Array.isArray(stored.routines)  ? stored.routines  : [],
      workouts:  Array.isArray(stored.workouts)  ? stored.workouts  : []
    };
  } catch { return structuredClone(defaults); }
}
function saveLocal() { localStorage.setItem(KEY, JSON.stringify(db)); }

// ---------- Carga remota ----------
async function loadRemote() {
  const data = await SB.fetchAll();
  db = { exercises: data.exercises, routines: data.routines, workouts: data.workouts };
}

// ---------- Guardado genérico ----------
async function refresh() {
  if (USE_SUPABASE) await loadRemote();
  else db = loadLocal();
  renderAll();
}

// ---------- Navegación ----------
function nav(page) {
  $$('.page').forEach(x => x.classList.toggle('active', x.id === page));
  $$('.nav').forEach(x => x.classList.toggle('active', x.dataset.page === page));
  $('#title').textContent = {dashboard:'Dashboard',workout:'Entrenamiento',routines:'Rutinas',history:'Historial',exercises:'Ejercicios'}[page] || 'Dashboard';
  window.scrollTo(0,0);
}
$$('.nav').forEach(b => b.onclick = () => nav(b.dataset.page));
$$('.textbtn').forEach(b => b.onclick = () => nav(b.dataset.page));

// ---------- Workout UI ----------
$('#quickStart').onclick = () => { nav('workout'); newWorkout(); };

function newWorkout() {
  $('#workoutName').value = 'Entrenamiento ' + new Date().toLocaleDateString('es-CR', {day:'2-digit', month:'2-digit'});
  $('#exerciseLog').innerHTML = '';
  addExerciseRow();
}

function addExerciseRow(name = '') {
  const box = document.createElement('div');
  box.className = 'exercise-card';
  box.innerHTML = `
    <div class="panel-head">
      <select class="exercise-select">
        <option value="">Seleccionar ejercicio</option>
        ${db.exercises.map(e => `<option ${e.name === name ? 'selected' : ''}>${esc(e.name)}</option>`).join('')}
      </select>
      <button class="danger remove-ex">Eliminar</button>
    </div>
    <div class="sets"></div>
    <button class="secondary add-set">+ Serie</button>`;
  $('#exerciseLog').appendChild(box);
  addSet(box);
  box.querySelector('.add-set').onclick = () => addSet(box);
  box.querySelector('.remove-ex').onclick = () => box.remove();
}

function addSet(box) {
  const n = box.querySelectorAll('.set-row').length + 1;
  const row = document.createElement('div');
  row.className = 'set-row';
  row.innerHTML = `
    <span>${n}</span>
    <input class="input weight" type="number" step="0.5" placeholder="kg">
    <input class="input reps" type="number" placeholder="reps">
    <input class="input rpe" type="number" step="0.5" placeholder="RPE">
    <button class="danger del-set">×</button>`;
  box.querySelector('.sets').appendChild(row);
  row.querySelector('.del-set').onclick = () => {
    row.remove();
    box.querySelectorAll('.set-row').forEach((r,i) => r.firstElementChild.textContent = i + 1);
  };
}

$('#addExercise').onclick = () => addExerciseRow();

$('#loadRoutine').onclick = () => {
  if (!db.routines.length) return alert('No tienes rutinas guardadas.');
  modal(
    'Cargar rutina',
    `<div class="form">
       <select id="pickRoutine" class="input">
         <option value="">Seleccionar rutina</option>
         ${db.routines.map((r,i) => `<option value="${i}">${esc(r.name)} — ${r.ex.length} ejercicios</option>`).join('')}
       </select>
       <label class="muted"><input type="checkbox" id="replaceLog" checked> Reemplazar el log actual</label>
       <button class="primary" id="ok">Cargar</button>
     </div>`,
    () => {
      $('#ok').onclick = () => {
        const idx = $('#pickRoutine').value;
        if (idx === '') return;
        const routine = db.routines[+idx];
        if ($('#replaceLog').checked) {
          $('#exerciseLog').innerHTML = '';
          $('#workoutName').value = routine.name + ' — ' + new Date().toLocaleDateString('es-CR',{day:'2-digit',month:'2-digit'});
        }
        routine.ex.forEach(name => {
          const match = db.exercises.find(e => e.name.toLowerCase() === name.toLowerCase());
          if (match) addExerciseRow(match.name);
        });
        $('#modal').classList.add('hidden');
      };
    }
  );
};

$('#saveWorkout').onclick = async () => {
  const blocks = [];
  $$('#exerciseLog .exercise-card').forEach(c => {
    const name = c.querySelector('.exercise-select').value;
    if (!name) return;
    const sets = [];
    c.querySelectorAll('.set-row').forEach(r => {
      const w = +r.querySelector('.weight').value || 0;
      const reps = +r.querySelector('.reps').value || 0;
      const rpe = +r.querySelector('.rpe').value || null;
      if (w && reps) sets.push({ w, reps, rpe });
    });
    if (sets.length) blocks.push({ name, sets });
  });
  if (!blocks.length) return alert('Agrega al menos un ejercicio con una serie válida.');

  const name = $('#workoutName').value || 'Entrenamiento';

  try {
    if (USE_SUPABASE) {
      await SB.saveWorkout(name, blocks, db.exercises);
    } else {
      db.workouts.unshift({ id: Date.now(), name, date: new Date().toISOString(), ex: blocks });
      saveLocal();
    }
    await refresh();
    nav('history');
  } catch (e) {
    alert('Error guardando: ' + e.message);
    console.error(e);
  }
};

// ---------- Render ----------
function renderDashboard() {
  const ws = db.workouts;
  $('#statWorkouts').textContent = ws.length;
  const vol = ws.reduce((a,w) => a + w.ex.reduce((x,e) => x + e.sets.reduce((z,s) => z + s.w * s.reps, 0), 0), 0);
  $('#statVolume').textContent = Math.round(vol).toLocaleString() + ' kg';
  $('#statExercises').textContent = new Set(ws.flatMap(w => w.ex.map(e => e.name))).size;

  let prs = 0;
  for (const ex of db.exercises) {
    let best = 0;
    ws.flatMap(w => w.ex.filter(e => e.name === ex.name)).forEach(e =>
      e.sets.forEach(s => { const est = s.w * (1 + s.reps / 30); if (est > best) best = est; })
    );
    if (best) prs++;
  }
  $('#statPRs').textContent = prs;

  $('#recent').innerHTML = ws.slice(0,5).map(w =>
    `<div class="row"><div><b>${esc(w.name)}</b><div class="statline">${w.ex.length} ejercicios · ${w.ex.reduce((a,e) => a + e.sets.length, 0)} series</div></div><span class="date">${new Date(w.date).toLocaleDateString('es-CR')}</span></div>`
  ).join('') || '<div class="empty">Todavía no hay entrenamientos.</div>';

  const now = new Date(), days = [];
  for (let i = 6; i >= 0; i--) {
    const d = new Date(now); d.setDate(now.getDate() - i);
    const count = ws.filter(w => new Date(w.date).toDateString() === d.toDateString()).length;
    days.push({d, count});
  }
  const mx = Math.max(1, ...days.map(x => x.count));
  $('#week').innerHTML = days.map(x =>
    `<div class="day"><div class="bar" style="height:${10 + x.count / mx * 105}px"></div><span>${x.d.toLocaleDateString('es-CR',{weekday:'short'}).slice(0,2)}</span></div>`
  ).join('');
}

function renderHistory() {
  $('#historyList').innerHTML = db.workouts.map(w =>
    `<div class="row"><div><b>${esc(w.name)}</b><div class="statline">${new Date(w.date).toLocaleString('es-CR')} · ${w.ex.map(e => esc(e.name)).join(', ')}</div></div><button class="danger" data-del-workout="${w.id}">Eliminar</button></div>`
  ).join('') || '<div class="empty">No hay sesiones registradas.</div>';

  $$('#historyList [data-del-workout]').forEach(b => {
    b.onclick = async () => {
      const id = b.dataset.delWorkout;
      if (USE_SUPABASE) await SB.deleteWorkout(id);
      else { db.workouts = db.workouts.filter(w => String(w.id) !== String(id)); saveLocal(); }
      await refresh();
    };
  });
}

function renderRoutines() {
  $('#routineList').innerHTML = db.routines.map((r,i) =>
    `<div class="row"><div><b>${esc(r.name)}</b><div class="routine-ex">${r.ex.map(esc).join(' · ')}</div></div><div><button class="secondary" data-use-routine="${i}">Usar</button> <button class="danger" data-del-routine="${i}">Eliminar</button></div></div>`
  ).join('') || '<div class="empty">No hay rutinas.</div>';

  $$('#routineList [data-use-routine]').forEach(b => {
    b.onclick = () => {
      const routine = db.routines[+b.dataset.useRoutine];
      nav('workout');
      $('#exerciseLog').innerHTML = '';
      $('#workoutName').value = routine.name + ' — ' + new Date().toLocaleDateString('es-CR',{day:'2-digit',month:'2-digit'});
      routine.ex.forEach(name => {
        const match = db.exercises.find(e => e.name.toLowerCase() === name.toLowerCase());
        if (match) addExerciseRow(match.name);
      });
    };
  });

  $$('#routineList [data-del-routine]').forEach(b => {
    b.onclick = async () => {
      const r = db.routines[+b.dataset.delRoutine];
      if (USE_SUPABASE) await SB.deleteRoutine(r.id);
      else { db.routines.splice(+b.dataset.delRoutine, 1); saveLocal(); }
      await refresh();
    };
  });
}

function renderExercises() {
  $('#exerciseList').innerHTML = db.exercises.map((e,i) =>
    `<div class="exercise-card"><b>${esc(e.name)}</b><button class="danger" style="float:right" data-del-ex="${i}">Eliminar</button></div>`
  ).join('') || '<div class="empty">No hay ejercicios.</div>';

  $$('#exerciseList [data-del-ex]').forEach(b => {
    b.onclick = async () => {
      const ex = db.exercises[+b.dataset.delEx];
      if (USE_SUPABASE) await SB.deleteExercise(ex.id);
      else {
        db.exercises.splice(+b.dataset.delEx, 1);
        db.routines.forEach(r => r.ex = r.ex.filter(x => x.toLowerCase() !== ex.name.toLowerCase()));
        db.workouts.forEach(w => w.ex = w.ex.filter(x => x.name.toLowerCase() !== ex.name.toLowerCase()));
        saveLocal();
      }
      await refresh();
    };
  });
}

// ---------- Modal ----------
function modal(title, html, submit) {
  $('#modalTitle').textContent = title;
  $('#modalBody').innerHTML = html;
  $('#modal').classList.remove('hidden');
  submit();
}
$('#closeModal').onclick = () => $('#modal').classList.add('hidden');
$('#modal').onclick = e => { if (e.target.id === 'modal') $('#modal').classList.add('hidden'); };

$('#newRoutine').onclick = () => modal(
  'Nueva rutina',
  `<div class="form">
     <input id="rname" class="input" placeholder="Nombre (ej. Upper A)">
     <input id="rex" class="input" placeholder="Ejercicios separados por coma">
     <button class="primary" id="ok">Guardar</button>
   </div>`,
  () => {
    $('#ok').onclick = async () => {
      const n = $('#rname').value.trim();
      if (!n) return;
      const names = $('#rex').value.split(',').map(x => x.trim()).filter(Boolean);
      try {
        if (USE_SUPABASE) await SB.addRoutine(n, names, db.exercises);
        else db.routines.push({ name: n, ex: names });
        $('#modal').classList.add('hidden');
        await refresh();
      } catch (e) { alert('Error: ' + e.message); }
    };
  }
);

$('#newExercise').onclick = () => modal(
  'Nuevo ejercicio',
  `<div class="form">
     <input id="ename" class="input" placeholder="Nombre del ejercicio">
     <button class="primary" id="ok">Guardar</button>
   </div>`,
  () => {
    $('#ok').onclick = async () => {
      const n = $('#ename').value.trim();
      if (!n) return;
      try {
        if (USE_SUPABASE) await SB.addExercise(n);
        else if (!db.exercises.some(e => e.name.toLowerCase() === n.toLowerCase())) db.exercises.push({ id: Date.now(), name: n });
        $('#modal').classList.add('hidden');
        await refresh();
      } catch (e) { alert('Error: ' + e.message); }
    };
  }
);

// ---------- Auth UI ----------
function showAuthScreen() {
  $('#auth').classList.remove('hidden');
  $('.app').style.display = 'none';
}
function hideAuthScreen() {
  $('#auth').classList.add('hidden');
  $('.app').style.display = '';
}
function updateUserBadge() {
  const email = session?.user?.email || '';
  $('#userEmail').textContent = email;
  $('#logoutBtn').style.display = session ? 'inline-block' : 'none';
}

$('#loginForm').onsubmit = async e => {
  e.preventDefault();
  const email = $('#authEmail').value.trim();
  const password = $('#authPassword').value;
  const isSignup = $('#authMode').textContent.includes('Crear');
  try {
    if (isSignup) await SB.signUp(email, password, email.split('@')[0]);
    else await SB.signIn(email, password);
    $('#authMsg').textContent = isSignup ? 'Revisa tu correo si se requiere confirmación.' : '';
  } catch (e) { $('#authMsg').textContent = 'Error: ' + e.message; }
};

$('#toggleAuth').onclick = () => {
  const t = $('#authMode');
  t.textContent = t.textContent.includes('Crear') ? 'Iniciar sesión' : 'Crear cuenta';
  $('#authSubmit').textContent = t.textContent;
};

$('#logoutBtn').onclick = async () => { await SB.signOut(); };

// ---------- Init ----------
function renderAll() {
  renderDashboard();
  renderHistory();
  renderRoutines();
  renderExercises();
}

(async function init() {
  if (!USE_SUPABASE) {
    // Modo local
    db = loadLocal();
    hideAuthScreen();
    updateUserBadge();
    renderAll();
    return;
  }

  // Modo Supabase
  SB.onAuthChange(async (s) => {
    session = s;
    updateUserBadge();
    if (s) {
      hideAuthScreen();
      try { await refresh(); } catch (e) { console.error(e); }
    } else {
      showAuthScreen();
    }
  });

  session = await SB.getSession();
  if (session) {
    hideAuthScreen();
    await refresh();
  } else {
    showAuthScreen();
  }
})();
