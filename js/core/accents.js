// =========================================================
// js/core/accents.js
// Colores listos de Ajustes (Santiago, 30 dic): cada tema tiene los suyos.
// Un toque cambia la silueta, los botones y las gráficas; el tema no se toca,
// y cambiar de tema no cambia el color elegido (solo cambian las sugerencias).
//
// Cómo se eligieron:
//  - Se leen bien (4.3:1 o más) sobre el fondo de su tema, igual que el texto
//    de los botones encima, sin que readableAccent los tenga que ajustar.
//  - Full black: vivos. Oscuro: un poco más suaves. Claro: profundos.
//  - Nada de verde, amarillo, naranja ni rojo: ya son las pendientes de Rutas,
//    "listo" y "borrar". Tampoco el morado de las series descendentes.
//  - Blanco y Negro dejan la silueta en naranja, como todo acento sin color.
// =========================================================
export const ACCENTS = {
  dark: [
    { name: 'Océano',    hex: '#66b8ff' },
    { name: 'Laguna',    hex: '#4fd8d0' },
    { name: 'Orquídea',  hex: '#e39bf7' },
    { name: 'Rosa',      hex: '#ff94c2' },
    { name: 'Lima',      hex: '#cbe86b' },
    { name: 'Blanco',    hex: '#f2f4f7' },
  ],
  light: [
    { name: 'Cobalto',   hex: '#2563eb' },
    { name: 'Laguna',    hex: '#0c7f8c' },
    { name: 'Uva',       hex: '#9d2fce' },
    { name: 'Frambuesa', hex: '#d61f78' },
    { name: 'Marino',    hex: '#1e3a8a' },
    { name: 'Negro',     hex: '#111111' },
  ],
  black: [
    { name: 'Eléctrico', hex: '#4db2ff' },
    { name: 'Turquesa',  hex: '#0ee8e1' },
    { name: 'Fucsia',    hex: '#f57dff' },
    { name: 'Rosa neón', hex: '#ff80b8' },
    { name: 'Lima',      hex: '#c8f53c' },
    { name: 'Blanco',    hex: '#ffffff' },
  ],
};
