// config.js
export const SUPABASE_URL = 'https://TU-PROYECTO.supabase.co';
export const SUPABASE_ANON_KEY = 'TU-ANON-KEY-AQUI';

// Si dejas estos vacíos, la app funciona en modo local (localStorage).
export const USE_SUPABASE = SUPABASE_URL.startsWith('https://') && SUPABASE_ANON_KEY.length > 20;
