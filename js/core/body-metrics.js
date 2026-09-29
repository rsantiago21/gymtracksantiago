// =========================================================
// js/core/body-metrics.js
// Fórmulas antropométricas y metabólicas.
// Todas las funciones son puras y devuelven null si faltan datos.
// =========================================================

// ---------- IMC ----------
export function calcBMI(weightKg, heightCm) {
  if (!weightKg || !heightCm) return null;
  const h = heightCm / 100;
  return +(weightKg / (h * h)).toFixed(1);
}

export function bmiCategory(bmi) {
  if (bmi == null) return '';
  if (bmi < 18.5) return 'Bajo peso';
  if (bmi < 25)   return 'Normal';
  if (bmi < 30)   return 'Sobrepeso';
  if (bmi < 35)   return 'Obesidad I';
  if (bmi < 40)   return 'Obesidad II';
  return 'Obesidad III';
}

// ---------- Peso ideal (Devine, 1974) ----------
export function calcIdealWeight(heightCm, sex) {
  if (!heightCm || !sex) return null;
  const inchesOver5ft = (heightCm - 152.4) / 2.54;
  const base = sex === 'm' ? 50 : 45.5;
  return +(base + 2.3 * inchesOver5ft).toFixed(1);
}

// ---------- TMB (Mifflin-St Jeor, 1990) ----------
export function calcBMR(weightKg, heightCm, age, sex) {
  if (!weightKg || !heightCm || age == null || !sex) return null;
  const base = 10 * weightKg + 6.25 * heightCm - 5 * age;
  return Math.round(sex === 'm' ? base + 5 : base - 161);
}

// ---------- TDEE ----------
const ACTIVITY_FACTORS = {
  sedentary:   1.2,
  light:       1.375,
  moderate:    1.55,
  active:      1.725,
  very_active: 1.9
};

export function calcTDEE(bmr, activityLevel) {
  if (!bmr || !activityLevel) return null;
  const f = ACTIVITY_FACTORS[activityLevel];
  return f ? Math.round(bmr * f) : null;
}

export const ACTIVITY_LABELS = {
  sedentary:  'Sedentario',
  light:      'Ligero',
  moderate:   'Moderado',
  active:     'Activo',
  very_active:'Muy activo'
};

// ---------- % grasa US Navy ----------
// Hombres: necesita cuello, cintura, altura
// Mujeres: necesita cuello, cintura, cadera, altura
export function calcNavyBodyFat({ sex, heightCm, neck, waist, hips }) {
  if (!sex || !heightCm || !neck || !waist) return null;
  if (sex === 'f' && !hips) return null;
  const log10 = Math.log10;
  if (sex === 'm') {
    const bf = 86.010 * log10(waist - neck) - 70.041 * log10(heightCm) + 36.76;
    return bf > 0 ? +bf.toFixed(1) : null;
  } else {
    const bf = 163.205 * log10(waist + hips - neck) - 97.684 * log10(heightCm) - 78.387;
    return bf > 0 ? +bf.toFixed(1) : null;
  }
}

// ---------- Edad a partir de fecha de nacimiento ----------
export function ageFromBirthdate(birthdate) {
  if (!birthdate) return null;
  const b = new Date(birthdate);
  const now = new Date();
  let age = now.getFullYear() - b.getFullYear();
  const m = now.getMonth() - b.getMonth();
  if (m < 0 || (m === 0 && now.getDate() < b.getDate())) age--;
  return age;
}

// =========================================================
// TMI (Triponderal Mass Index)
// =========================================================
export function calcTMI(weightKg, heightCm) {
  if (!weightKg || !heightCm) return null;
  const h = heightCm / 100;
  return +(weightKg / (h * h * h)).toFixed(2);
}

export function tmiCategory(tmi) {
  if (tmi == null) return '';
  if (tmi < 12.5) return 'Bajo';
  if (tmi < 15.5) return 'Normal';
  if (tmi < 17.5) return 'Sobrepeso';
  return 'Obesidad';
}

// =========================================================
// IMC ajustado por actividad
// =========================================================
export function bmiCategoryForActivity(bmi, activityLevel) {
  if (bmi == null) return '';
  const isActive = activityLevel === 'active' || activityLevel === 'very_active';
  const overweightThreshold = isActive ? 28.2 : 25;
  const obeseThreshold = isActive ? 33.7 : 30;
  if (bmi < 18.5) return 'Bajo peso';
  if (bmi < overweightThreshold) return 'Normal';
  if (bmi < obeseThreshold) return 'Sobrepeso';
  if (bmi < 40) return 'Obesidad';
  return 'Obesidad severa';
}

// =========================================================
// Riesgo por cintura (OMS)
// =========================================================
export function waistRisk(waistCm, sex) {
  if (!waistCm || !sex) return null;
  if (sex === 'm') {
    if (waistCm >= 102) return 'high';
    if (waistCm >= 94) return 'moderate';
    return 'low';
  } else {
    if (waistCm >= 88) return 'high';
    if (waistCm >= 80) return 'moderate';
    return 'low';
  }
}

export function waistRiskLabel(risk) {
  return {
    low: 'Sin riesgo',
    moderate: 'Riesgo aumentado',
    high: 'Riesgo alto'
  }[risk] || '';
}
