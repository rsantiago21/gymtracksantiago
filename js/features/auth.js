// =========================================================
// js/features/auth.js
// Pantalla de login/signup + badge de sesión + reset password.
// =========================================================
import { $ } from '../core/utils.js';
import { state } from '../core/state.js';
import * as SB from '../../supabase-client.js';
import { webOrigin } from '../core/native.js';

export function initAuth() {
  // ---- Submit del formulario (login o signup) ----
  $('#loginForm').onsubmit = async e => {
    e.preventDefault();
    const email = $('#authEmail').value.trim();
    const password = $('#authPassword').value;
    const isSignup = $('#authMode').textContent.includes('Crear');
    $('#authMsg').textContent = '';
    try {
      if (isSignup) await SB.signUp(email, password, email.split('@')[0]);
      else await SB.signIn(email, password);
      if (isSignup) {
        $('#authMsg').textContent = 'Revisa tu correo si se requiere confirmación.';
      }
    } catch (e) {
      $('#authMsg').textContent = 'Error: ' + e.message;
    }
  };

  // ---- Toggle login / signup ----
  $('#toggleAuth').onclick = () => {
    const isSignup = $('#authMode').textContent.includes('Crear');
    const next = !isSignup;
    $('#authMode').textContent = next ? 'Crear cuenta' : 'Iniciar sesión';
    $('#authSubmit').textContent = next ? 'Crear cuenta' : 'Iniciar sesión';
    $('#toggleAuth').textContent = next
      ? '¿Ya tienes cuenta? Iniciar sesión'
      : '¿No tienes cuenta? Crear cuenta';
    $('#authMsg').textContent = '';
  };

  // ---- Botón "Olvidé mi contraseña" ----
  const forgotBtn = $('#forgotPassword');
  if (forgotBtn) {
    forgotBtn.onclick = async () => {
      const email = $('#authEmail').value.trim();
      if (!email) {
        $('#authMsg').textContent = 'Escribe tu correo primero.';
        return;
      }
      $('#authMsg').textContent = '';
      try {
        const { error } = await SB.supabase.auth.resetPasswordForEmail(email, {
          redirectTo: webOrigin() + '/reset-password.html'
        });
        if (error) throw error;
        $('#authMsg').textContent = 'Te enviamos un correo para restablecer tu contraseña.';
      } catch (e) {
        $('#authMsg').textContent = 'Error: ' + e.message;
      }
    };
  }

  // ---- Logout ----
  $('#logoutBtn').onclick = async () => { await SB.signOut(); };
}

export function showAuthScreen() {
  // Si la pantalla de instalación PWA está visible, no mostrar auth
  const installScreen = document.querySelector('#pwaInstallScreen');
  if (installScreen && !installScreen.classList.contains('hidden')) return;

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
