// config.js
export const SUPABASE_URL = 'https://ctfxvknetueqxwbcqhxk.supabase.co';
export const SUPABASE_ANON_KEY = 'sb_publishable_esBGrxErt8VS8KceznnG2w_9InNiZGI';

// Si dejas estos vacíos, la app funciona en modo local (localStorage).
export const USE_SUPABASE = SUPABASE_URL.startsWith('https://') && SUPABASE_ANON_KEY.length > 20;
