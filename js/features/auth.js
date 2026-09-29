// =========================================================
// js/features/auth.js
// Pantalla de login/signup + badge de sesión.
// =========================================================
import { $ } from '../core/utils.js';
import { state } from '../core/state.js';
import * as SB from '../../supabase-client.js';

export function initAuth() {
  $('#loginForm').onsubmit = async e => {
    e.preventDefault();
    const email = $('#authEmail').value.trim();
    const password = $('#authPassword').value;
    const isSignup = $('#authMode').textContent.includes('Crear');
    $('#authMsg').textContent = '';
    try {
      if (isSignup) await SB.signUp(email, password, email.split('@')[0]);
      else await SB.signIn(email, password);
      $('#authMsg').textContent = isSignup ? 'Revisa tu correo si se requiere confirmación.' : '';
    } catch (e) {
      $('#authMsg').textContent = 'Error: ' + e.message;
    }
  };

  $('#toggleAuth').onclick = () => {
    const t = $('#authMode');
    t.textContent = t.textContent.includes('Crear') ? 'Iniciar sesión' : 'Crear cuenta';
    $('#authSubmit').textContent = t.textContent;
  };

  $('#logoutBtn').onclick = async () => { await SB.signOut(); };
}

export function showAuthScreen() {
  $('#auth').classList.remove('hidden');
  $('.app').style.display = 'none';
}

export function hideAuthScreen() {
  $('#auth').classList.add('hidden');
  $('.app').style.display = '';
}

export function updateUserBadge() {
  const email = state.session?.user?.email || '';
  $('#userEmail').textContent = email;
  $('#logoutBtn').style.display = state.session ? 'inline-block' : 'none';
}