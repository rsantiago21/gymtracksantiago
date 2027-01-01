// =========================================================
// js/features/workout/crossfit-moves.js
// Ejercicios de CrossFit y sus variantes (Santiago, 31 dic).
//
// Una fila por ejercicio:
//   nombre | tipo | grupo | radar | movimiento | equipo | músculos | otras formas de decirlo | cómo se hace
// Los músculos van con su porcentaje y suman 100. Son ESTIMACIONES, hechas con el
// mismo criterio que reference-anatomy.js (los ejercicios parecidos llevan números
// parecidos), no medidas de un estudio.
//
// De acá salen, con ios-native/scripts/crossfit.mjs:
//   - el SQL que los agrega al catálogo general (sql/2026-12-31-crossfit.sql)
//   - los datos de la app de iPhone (TextoData.swift)
// Mientras no estén en el catálogo, el que haga falta se crea en la cuenta al
// guardar una rutina escrita (routine-text.js). Los que ya estaban en el catálogo
// (Burpees, Thrusters con Barra, Wall Balls, Swings...) no se repiten acá.
// =========================================================
import { MUSCLE_NAMES } from '../body/muscle-names.js';

export const MUSCLES = {
  q: ['quads', 'Cuádriceps'], h: ['hamstrings', 'Isquiotibiales'], g: ['glutes', 'Glúteo Mayor'], c: ['calves', 'Gastrocnemio'],
  lb: ['lower_back', 'Erectores Espinales'], t: ['traps', 'Trapecio'], l: ['lats', 'Dorsal Ancho'],
  fd: ['front_delts', 'Deltoides Anterior'], sd: ['side_delts', 'Deltoides Medio'], rd: ['rear_delts', 'Deltoides Posterior'],
  ch: ['chest', 'Pectoral Mayor'], bl: ['biceps_long', 'Bíceps Braquial (Porción Larga)'], bs: ['biceps_short', 'Bíceps Braquial (Porción Corta)'],
  tl: ['triceps_long', 'Tríceps Braquial (Porción Larga)'], tt: ['triceps_lateral', 'Tríceps Braquial (Porción Lateral)'],
  f: ['forearm_flexors', 'Flexores del Antebrazo'], a: ['abs', 'Recto Abdominal'], o: ['obliques', 'Oblicuos'], hf: ['hip_flexors', 'Flexores de Cadera']
};

const ROWS = `
Burpee con Salto (Jump Burpee)|reps|Piernas|legs|Cardio Metabólico|Peso Corporal|q30 g14 c10 ch18 fd10 tt6 a8 h4|burpee con salto alto, burpee con salto vertical, burpee tocando arriba, target burpee, burpee to target|Bajá el pecho al piso con los pies atrás.;Traé los pies y parate rápido.;Saltá lo más alto que puedas, con los brazos arriba.
Burpee sin Salto (Up-Down)|reps|Pecho|chest|Cardio Metabólico|Peso Corporal|ch24 q22 fd13 tt8 a13 g12 hf8|burpee without jump, sprawl|Manos al piso y pies atrás.;Bajá el pecho o quedate en plancha.;Traé los pies y parate, sin saltar.
Burpee con Salto al Cajón (Burpee Box Jump)|reps|Piernas|legs|Cardio Metabólico|Cajón|q32 g18 c12 h6 ch14 fd8 tt5 a5|burpee box jump over, burpee al cajon, burpee sobre el cajon, bbjo|Hacé un burpee frente al cajón.;Saltá al cajón con los dos pies.;Bajá con cuidado, mejor pisando.
Burpee sobre la Barra (Bar-Facing Burpee)|reps|Piernas|legs|Cardio Metabólico|Barra|q28 g14 c14 h4 ch18 fd9 tt6 a7|burpee over bar, lateral burpee over bar, burpee lateral sobre barra, burpee con salto sobre la barra, burpee over dumbbell|Hacé un burpee al lado o de frente a la barra.;Saltá la barra con los dos pies.;Girá y repetí del otro lado.
Burpee con Dominada (Burpee Pull-up)|reps|Espalda|back|Cardio Metabólico|Barra Fija|l25 bl5 bs5 f7 q18 g9 c5 ch12 fd6 tt3 a5|burpee a la barra fija|Hacé un burpee debajo de la barra.;Saltá y agarrate.;Subí hasta pasar la barbilla y soltate.
Burpee con Salto Largo (Burpee Broad Jump)|reps|Piernas|legs|Cardio Metabólico|Peso Corporal|q29 g19 h8 c10 ch14 fd8 tt5 a7|burpee largo, burpee con salto hacia adelante|Hacé un burpee.;Saltá hacia adelante lo más lejos que puedas.;Caé suave y empezá el otro ahí.
Burpee con Flexión (Burpee Push-up)|reps|Pecho|chest|Cardio Metabólico|Peso Corporal|ch28 fd13 tt9 tl5 q22 g9 c6 a8|burpee con lagartija, burpee estricto con flexion|Bajá a plancha y hacé una flexión completa.;Traé los pies a las manos.;Parate y saltá.
Devil Press con Mancuernas (Devil Press)|weight|Hombros|shoulders|Cardio Metabólico|Mancuerna|g17 h12 lb9 q14 fd16 sd7 t9 ch8 tt4 f4|devils press, burpee con mancuerna, burpee con arranque|Hacé un burpee con las manos en las mancuernas.;Abrí los pies y balanceá las dos entre las piernas.;Llevalas arriba de la cabeza en un solo viaje.
Man Maker con Mancuernas (Man Maker)|weight|Hombros|shoulders|Cardio Metabólico|Mancuerna|ch14 l12 fd15 tt7 q20 g12 a9 bl2 bs2 f3 lb4|manmaker|Flexión sobre las mancuernas y un remo por lado.;Cargalas a los hombros en sentadilla.;Subí y empujalas arriba de la cabeza.
Salto al Cajón (Box Jump)|reps|Piernas|legs|Pliometría|Cajón|q42 g25 c20 h10 a3|saltos al cajon, saltos a la caja, step down box jump|Pies al ancho de la cadera, frente al cajón.;Balanceá los brazos y saltá con los dos pies.;Estirá la cadera arriba y bajá pisando.
Salto sobre el Cajón (Box Jump Over)|reps|Piernas|legs|Pliometría|Cajón|q42 g24 c21 h9 a4|salto por encima del cajon, bjo, box over|Saltá al cajón con los dos pies.;Pasá al otro lado sin parar.;Girá y repetí.
Salto Largo (Broad Jump)|reps|Piernas|legs|Pliometría|Peso Corporal|g32 q32 h16 c17 a3|salto horizontal, standing long jump|Bajá la cadera y llevá los brazos atrás.;Saltá hacia adelante con los dos pies.;Caé suave, con las rodillas flexionadas.
Salto con Rodillas al Pecho (Tuck Jump)|reps|Piernas|legs|Pliometría|Peso Corporal|q35 c22 g18 hf15 a10||Saltá derecho hacia arriba.;Subí las rodillas al pecho.;Caé suave y repetí.
Sentadilla con Salto (Jump Squat)|reps|Piernas|legs|Pliometría|Peso Corporal|q46 g28 c16 h7 a3|squat jump, sentadilla explosiva|Bajá en sentadilla.;Saltá lo más alto que puedas.;Caé suave y bajá otra vez.
Zancada con Salto (Jumping Lunge)|reps|Piernas|legs|Pliometría|Peso Corporal|q44 g30 h10 c13 a3|lunge jump, split jump, zancadas saltadas|Bajá en zancada.;Saltá y cambiá de pierna en el aire.;Caé suave y repetí.
Salto de Cuerda Simple (Single Unders)|reps|Piernas|legs|Cardio Metabólico|Cuerda|c62 q15 f12 fd6 a5|saltar la cuerda, saltar cuerda, saltos de cuerda, jump rope, cuerda, saltos simples, single, skipping|Codos cerca del cuerpo.;Girá la cuerda con las muñecas.;Saltá bajito, en las puntas.
Salto de Cuerda Doble (Double Unders)|reps|Piernas|legs|Cardio Metabólico|Cuerda|c58 q17 f14 fd6 a5|dobles, saltos dobles, dobles de cuerda, cuerda doble, doble salto, double|Saltá un poco más alto que en el simple.;Girá rápido las muñecas: la cuerda pasa dos veces.;Mantené el cuerpo derecho.
Saltos de Tijera (Jumping Jacks)|reps|Piernas|legs|Cardio Metabólico|Peso Corporal|c40 sd20 q20 g15 a5|jacks, polichinelas, saltos de tijeras, payasos|Saltá abriendo piernas y brazos.;Volvé juntando.;Mantené un ritmo parejo.
Rodillas Arriba (High Knees)|time|Piernas|legs|Cardio Metabólico|Peso Corporal|hf35 q25 c25 a15|skipping alto, elevacion de rodillas en el lugar|Corré en el lugar.;Subí las rodillas hasta la cadera.;Caé en las puntas y mové los brazos.
Cargada con Sentadilla (Squat Clean)|weight|Piernas|legs|Potencia de Triple Extensión|Barra|q30 g22 h10 t14 lb9 fd5 f7 c3|cargada, clean, clean con sentadilla, full clean, cargada completa, cargada olimpica|Barra pegada a las espinillas, espalda recta.;Subí fuerte estirando la cadera.;Recibila en los hombros en sentadilla y parate.
Cargada de Potencia (Power Clean)|weight|Piernas|legs|Potencia de Triple Extensión|Barra|g22 q22 h13 t17 lb11 fd4 f8 c3|power clean, cargada de fuerza, cargada parado|Barra pegada a las espinillas, espalda recta.;Subí fuerte estirando la cadera.;Recibila en los hombros, apenas flexionado.
Cargada Colgada (Hang Power Clean)|weight|Piernas|legs|Potencia de Triple Extensión|Barra|g22 h14 q17 t20 lb10 fd5 f9 c3|hang clean, cargada desde colgado, cargada de potencia colgada, hang squat clean, cargada colgada con sentadilla|Empezá parado, con la barra en los muslos.;Bajala hasta arriba de la rodilla y estirá la cadera fuerte.;Recibila en los hombros.
Envión con Barra (Clean and Jerk)|weight|Hombros|shoulders|Potencia de Triple Extensión|Barra|q24 g18 h8 t13 lb8 fd13 sd4 tt5 tl2 f5|envion, clean jerk, cargada y envion, cargada y empuje, power clean and jerk, ground to overhead, del piso arriba, g2oh, gto|Cargá la barra a los hombros.;Flexioná un poco y empujá con las piernas.;Recibila arriba con los brazos estirados y parate.
Segundo Tiempo de Envión (Split Jerk)|weight|Hombros|shoulders|Empuje Vertical con Impulso|Barra|fd26 sd10 tt13 tl8 q22 g12 t6 c3|jerk, segundo tiempo, jerk con tijera|Barra en los hombros.;Flexioná un poco y empujá con las piernas.;Caé con un pie adelante y otro atrás, brazos estirados.
Push Press con Barra (Push Press)|weight|Hombros|shoulders|Empuje Vertical con Impulso|Barra|fd35 sd14 tt14 tl9 t6 q13 g6 c3|press con impulso, empuje con impulso, shoulder to overhead, hombro a arriba, s2oh, sto|Barra en los hombros.;Flexioná un poco las rodillas y empujá fuerte.;Terminá con los brazos, sin volver a flexionar.
Push Jerk con Barra (Push Jerk)|weight|Hombros|shoulders|Empuje Vertical con Impulso|Barra|fd28 sd11 tt13 tl8 t6 q19 g11 c4|power jerk, envion de fuerza|Barra en los hombros, flexioná y empujá.;Metete debajo flexionando otra vez.;Recibila con los brazos estirados y parate.
Push Press con Mancuernas (Dumbbell Push Press)|weight|Hombros|shoulders|Empuje Vertical con Impulso|Mancuerna|fd34 sd16 tt13 tl9 t6 q13 g6 c3|press con impulso con mancuernas, dumbbell shoulder to overhead|Mancuernas en los hombros.;Flexioná un poco y empujá con las piernas.;Terminá con los brazos estirados.
Arrancada de Potencia (Power Snatch)|weight|Hombros|shoulders|Potencia de Triple Extensión|Barra|g20 h13 q16 t19 lb11 sd8 fd5 f6 c2|power snatch, arranque de potencia|Agarre ancho, espalda recta.;Subí la barra pegada al cuerpo estirando la cadera.;Recibila arriba, apenas flexionado.
Arrancada Colgada (Hang Power Snatch)|weight|Hombros|shoulders|Potencia de Triple Extensión|Barra|g20 h14 q13 t21 lb10 sd9 fd5 f6 c2|hang snatch, arrancada desde colgado, arranque colgado|Empezá parado, barra en la cadera, agarre ancho.;Bajala a la rodilla y estirá la cadera fuerte.;Recibila arriba con los brazos estirados.
Arrancada con Mancuerna (Dumbbell Snatch)|weight|Hombros|shoulders|Potencia de Triple Extensión|Mancuerna|g22 h15 q15 t14 lb9 sd9 fd9 f5 o2|dumbbell power snatch, alternating dumbbell snatch, snatch con mancuerna alterno, arranque con mancuerna|Mancuerna en el piso, entre los pies.;Subila pegada al cuerpo estirando la cadera.;Terminá con el brazo estirado y cambiá de mano.
Cargada con Mancuernas (Dumbbell Clean)|weight|Piernas|legs|Potencia de Triple Extensión|Mancuerna|g23 q20 h15 t15 lb10 fd6 f8 bs3|dumbbell power clean, dumbbell hang clean, dumbbell squat clean, cargada colgada con mancuernas|Mancuernas a los lados de los pies.;Subí estirando la cadera.;Recibilas en los hombros.
Envión con Mancuernas (Dumbbell Clean and Jerk)|weight|Hombros|shoulders|Potencia de Triple Extensión|Mancuerna|g18 q20 h11 t11 lb8 fd16 sd6 tt5 f5|dumbbell ground to overhead, dumbbell hang clean and jerk|Cargá las mancuernas a los hombros.;Flexioná un poco y empujá.;Terminá con los brazos estirados.
Thrusters con Mancuernas (Dumbbell Thruster)|weight|Piernas|legs|Sentadilla + Press Combinado|Mancuerna|q35 g20 fd19 sd7 tt7 tl4 a5 h3|thruster con mancuernas, sentadilla con press con mancuernas|Mancuernas en los hombros.;Bajá en sentadilla completa.;Subí fuerte y empujalas arriba sin parar.
Cluster con Barra (Cluster)|weight|Piernas|legs|Sentadilla + Press Combinado|Barra|q32 g21 h7 t10 lb7 fd13 sd4 tt4 f2|squat clean thruster, cargada con thruster|Cargá la barra del piso en sentadilla.;Subí fuerte.;Empujala arriba en el mismo viaje y volvé al piso.
Peso Muerto Sumo con Remo Alto (Sumo Deadlift High Pull)|weight|Espalda|back|Potencia de Triple Extensión|Barra|g24 q18 h12 t20 sd12 lb6 f5 bs3|sdhp, sumo high pull, remo alto sumo|Pies abiertos, manos juntas al centro de la barra.;Subí estirando piernas y cadera.;Llevá la barra a la clavícula, codos arriba.
Sentadilla con Barra sobre la Cabeza (Overhead Squat)|weight|Piernas|legs|Sentadilla|Barra|q42 g23 h5 fd9 sd7 t6 lb4 a4|ohs, sentadilla overhead|Barra arriba de la cabeza, agarre ancho.;Bajá con el torso derecho y los brazos firmes.;Subí empujando el piso.
Zancadas con Barra al Frente (Front Rack Lunge)|weight|Piernas|legs|Sentadilla|Barra|q42 g33 h10 a6 fd5 t4|front rack lunges, zancada frontal con barra|Barra en los hombros, codos arriba.;Da un paso y bajá la rodilla de atrás.;Empujá con la de adelante y alterná.
Swing Americano con Pesa Rusa (American Swing)|weight|Glúteos|legs|Bisagra de Cadera|Kettlebell|g38 h24 lb12 fd12 sd5 f9|american kettlebell swing, swing americano, swing overhead, swing completo|Pesa entre las piernas, cadera atrás.;Empujá la cadera al frente.;Dejá que suba hasta arriba de la cabeza.
Cargada con Pesa Rusa (Kettlebell Clean)|weight|Piernas|legs|Potencia de Triple Extensión|Kettlebell|g28 h20 q12 lb10 t11 f11 bs5 fd3|clean con pesa rusa|Pesa entre las piernas.;Estirá la cadera y mantené la pesa cerca.;Recibila en el hombro sin golpear el brazo.
Arrancada con Pesa Rusa (Kettlebell Snatch)|weight|Hombros|shoulders|Potencia de Triple Extensión|Kettlebell|g27 h18 lb10 q8 t13 fd9 sd7 f8|snatch con pesa rusa|Balanceá la pesa entre las piernas.;Estirá la cadera y subila cerca del cuerpo.;Terminá con el brazo estirado.
Peso Muerto con Pesa Rusa (Kettlebell Deadlift)|weight|Piernas|legs|Bisagra de Cadera|Kettlebell|g30 h20 q20 lb17 f8 t5||Pesa entre los pies, espalda recta.;Subí empujando el piso.;Bajá controlando.
Peso Muerto con Mancuernas (Dumbbell Deadlift)|weight|Piernas|legs|Bisagra de Cadera|Mancuerna|g27 h22 q17 lb17 f10 t7||Mancuernas a los lados de los pies, espalda recta.;Subí empujando el piso.;Bajá controlando.
Levantamiento Turco (Turkish Get-up)|weight|Core|core|Estabilidad de Cuerpo Completo|Kettlebell|fd18 sd10 tt6 a20 o18 g14 q12 t2|tgu, levantada turca|Acostado, pesa arriba con el brazo firme.;Subí por pasos: codo, mano, rodilla, de pie.;Volvé por el mismo camino.
Cargada con Balón (Medicine Ball Clean)|weight|Piernas|legs|Potencia de Triple Extensión|Balón Medicinal|q38 g28 h12 t8 lb7 bs3 f4|med ball clean, cargada con balon medicinal|Balón en el piso, espalda recta.;Subí estirando la cadera.;Recibilo en sentadilla y parate.
Azote de Balón al Piso (Ball Slam)|weight|Core|core|Flexión Espinal Resistida|Balón Medicinal|a32 l25 g10 q12 o8 tl6 fd4 f3|slam ball, ball slams, azotes de balon, tirar el balon al piso|Balón arriba de la cabeza.;Tiralo al piso con todo el cuerpo.;Recogelo en cuclillas y repetí.
Saco al Hombro (Sandbag to Shoulder)|weight|Piernas|legs|Bisagra de Cadera|Saco|g26 h16 q17 lb15 t9 bl4 bs4 f6 a3|sandbag clean, saco sobre el hombro, sandbag over shoulder, cargada con saco|Abrazá el saco con la espalda recta.;Subilo al regazo.;Estirá la cadera y pasalo al hombro.
Caminata con Peso sobre la Cabeza (Overhead Carry)|weight|Hombros|shoulders|Traslación Isométrica con Carga|Mancuerna|fd25 sd20 t22 tt8 tl5 a10 o10|overhead walk, paseo con peso arriba|Peso arriba con los brazos estirados.;Costillas abajo y abdomen firme.;Caminá con pasos cortos.
Caminata con Peso al Frente (Front Rack Carry)|weight|Core|core|Traslación Isométrica con Carga|Kettlebell|a25 o15 lb15 t15 fd15 bs5 bl5 q5|front rack walk, paseo con peso al frente|Peso en los hombros, codos adelante.;Torso derecho y abdomen firme.;Caminá con pasos cortos.
Empuje de Trineo (Sled Push)|weight|Piernas|legs|Empuje Inferior|Trineo|q42 g26 c18 h6 fd3 a5|prowler push, empujar trineo, trineo|Brazos firmes y cuerpo inclinado.;Empujá el piso con pasos cortos.;No pares hasta terminar la distancia.
Arrastre de Trineo (Sled Pull)|weight|Piernas|legs|Tracción Horizontal|Trineo|h18 g18 q14 l20 t8 rd5 bl4 bs4 f9|sled drag, jalar trineo, arrastrar trineo|Agarrá la cuerda o el arnés.;Caminá hacia atrás o jalá con los brazos.;Mantené la espalda recta.
Volteo de Llanta (Tire Flip)|weight|Piernas|legs|Bisagra de Cadera|Llanta|g27 q24 h15 lb13 ch5 fd5 t4 bs3 f4|voltear llanta, tire flips|Pecho contra la llanta, manos debajo.;Empujá con las piernas.;Cuando esté parada, empujala hacia adelante.
Dominadas con Impulso (Kipping Pull-ups)|reps|Espalda|back|Tracción Vertical|Barra Fija|l45 bl8 bs8 rd7 f12 a13 fd2 t5|dominadas kipping, kipping|Balanceate entre arco y hueco.;Usá la cadera para subir.;Pasá la barbilla y empujá la barra para volver.
Dominadas Mariposa (Butterfly Pull-ups)|reps|Espalda|back|Tracción Vertical|Barra Fija|l44 bl7 bs7 rd8 f13 a14 fd2 t5|dominadas butterfly|Movimiento circular, sin parar.;Pasá la barbilla y caé hacia adelante.;Hacelas solo si ya te salen con impulso.
Dominadas al Pecho (Chest-to-Bar Pull-ups)|reps|Espalda|back|Tracción Vertical|Barra Fija|l45 bl8 bs8 rd11 t10 f11 a7|dominadas pecho a la barra, pecho a la barra, chest to bar|Agarrate un poco más ancho que los hombros.;Subí hasta que el pecho toque la barra.;Bajá hasta estirar los brazos.
Dominadas con Peso (Weighted Pull-ups)|weight|Espalda|back|Tracción Vertical|Barra Fija + Lastre|l55 bl10 bs10 rd10 f10 t5|dominadas lastradas, dominada con lastre|Colgate el peso con un cinturón o entre los pies.;Subí hasta pasar la barbilla.;Bajá despacio.
Muscle-up en Barra (Bar Muscle-up)|reps|Espalda|back|Tracción y Empuje Vertical|Barra Fija|l33 bl6 bs6 ch14 tt11 tl9 fd6 f8 a7|muscle up, bmu|Balanceate fuerte y jalá la barra a la cadera.;Pasá el pecho por encima.;Terminá con los brazos estirados.
Muscle-up en Anillas (Ring Muscle-up)|reps|Espalda|back|Tracción y Empuje Vertical|Anillas|l31 bl6 bs6 ch16 tt11 tl9 fd7 f8 a6|rmu|Agarre profundo en las anillas.;Jalá al pecho y pasá los hombros adelante.;Terminá el fondo con los brazos estirados.
Pies a la Barra (Toes-to-Bar)|reps|Core|core|Flexión Espinal Resistida|Barra Fija|a45 hf28 l10 f12 o5|pies a barra, puntas a la barra, toques de pies a la barra|Colgate de la barra.;Subí los dos pies hasta tocarla.;Bajá controlando el balanceo.
Rodillas a los Codos (Knees-to-Elbows)|reps|Core|core|Flexión Espinal Resistida|Barra Fija|a48 hf25 l10 f12 o5|rodillas a codos, k2e, knee raise colgado con codos|Colgate de la barra.;Subí las rodillas hasta tocar los codos.;Bajá controlando.
Fondos en Anillas (Ring Dips)|reps|Pecho|chest|Empuje Vertical|Anillas|ch37 fd15 tt22 tl16 a6 t4||Brazos estirados y anillas pegadas al cuerpo.;Bajá hasta que el hombro pase el codo.;Empujá hasta estirar.
Remo en Anillas (Ring Row)|reps|Espalda|back|Tracción Horizontal|Anillas|l38 t20 rd15 bl8 bs8 f8 a3|remo con anillas, remo en trx, trx row|Colgate con el cuerpo recto.;Jalá las anillas al pecho.;Bajá hasta estirar los brazos.
Flexión en Parada de Manos (Handstand Push-up)|reps|Hombros|shoulders|Empuje Vertical|Peso Corporal|fd42 sd15 tt17 tl11 t10 a5|hspu, pino con flexion, flexion de pino, strict handstand push up, kipping handstand push up, flexion vertical|Parada de manos contra la pared.;Bajá la cabeza al piso con control.;Empujá hasta estirar los brazos.
Flexión Pike (Pike Push-up)|reps|Hombros|shoulders|Empuje Vertical|Peso Corporal|fd42 sd13 tt17 tl11 ch10 a7|flexion en v invertida|Cadera alta, cuerpo en V al revés.;Bajá la cabeza entre las manos.;Empujá hasta estirar los brazos.
Caminata en Parada de Manos (Handstand Walk)|reps|Hombros|shoulders|Estabilidad Vertical|Peso Corporal|fd36 sd18 t18 tt9 tl5 a9 f5|caminar en manos, caminar de manos, hsw|Subí a la parada de manos.;Hombros empujando el piso.;Avanzá con pasos cortos de las manos.
Parada de Manos en Pared (Handstand Hold)|time|Hombros|shoulders|Estabilidad Vertical|Peso Corporal|fd36 sd17 t20 tt9 tl5 a13|parada de manos, pino, pino en pared, wall handstand, handstand|Manos al ancho de los hombros, cerca de la pared.;Empujá el piso y apretá el abdomen.;Aguantá respirando.
Caminata por la Pared (Wall Walk)|reps|Hombros|shoulders|Estabilidad Vertical|Peso Corporal|fd34 sd12 ch10 tt10 tl7 a20 t7|wall climb, trepar la pared, caminar por la pared|Boca abajo, pies en la pared.;Subí los pies mientras acercás las manos.;Bajá igual, con control.
Subida de Cuerda (Rope Climb)|reps|Espalda|back|Tracción Vertical|Cuerda|l37 bl10 bs10 f22 a9 hf7 rd5|trepar la cuerda, subir la cuerda, legless rope climb|Agarrá alto y trabá la cuerda con los pies.;Empujá con las piernas y jalá.;Bajá con control, sin resbalar.
Flexiones Soltando las Manos (Hand-Release Push-up)|reps|Pecho|chest|Empuje Peso Corporal|Peso Corporal|ch50 fd19 tt13 tl8 a8 rd2|flexiones con manos arriba, hr push up, flexiones manos despegadas|Bajá el pecho hasta el piso.;Despegá las manos un momento.;Empujá con el cuerpo recto.
Abdominales Completos (Sit-up)|reps|Core|core|Flexión Espinal|Peso Corporal|a70 hf22 o8|abdominales, abdominal, sit up, abmat sit up, butterfly sit up, abdominales mariposa, abs|Acostado, pies juntos o apoyados.;Subí el torso hasta sentarte.;Bajá controlando.
Abdominales en GHD (GHD Sit-up)|reps|Core|core|Flexión Espinal|Máquina GHD|a55 hf28 q12 o5||Pies trabados, cadera afuera del cojín.;Bajá el torso hasta donde controles.;Estirá las piernas y subí.
Abdominales en V (V-up)|reps|Core|core|Flexión Espinal|Peso Corporal|a62 hf30 o5 q3|v ups, navajas|Acostado, brazos atrás.;Subí piernas y brazos a la vez.;Tocá los pies y bajá con control.
Balanceo Hueco (Hollow Rock)|reps|Core|core|Estabilidad Anterior|Peso Corporal|a72 hf18 o7 q3|hollow rocks|Espalda baja pegada al piso, brazos y piernas arriba.;Mecete sin perder la forma.;Respirá corto.
Posición Hueca (Hollow Hold)|time|Core|core|Estabilidad Anterior|Peso Corporal|a72 hf18 o7 q3|hollow, hueco, hollow body, hollow body hold|Espalda baja pegada al piso.;Brazos y piernas estirados, apenas arriba.;Aguantá sin arquear la espalda.
Posición Arco (Arch Hold)|time|Espalda|back|Estabilidad Posterior|Peso Corporal|lb48 g28 h10 t9 rd5|arch, superman hold, superman isometrico|Boca abajo, brazos adelante.;Subí pecho y piernas.;Aguantá mirando al piso.
L-sit (L-sit Hold)|time|Core|core|Estabilidad Anterior|Paralelas|a42 hf28 q12 tt6 tl5 l7|l sit, sentado en l|Brazos estirados sobre paralelas o cajones.;Levantá las piernas rectas al frente.;Aguantá con los hombros abajo.
Sentadilla al Aire (Air Squat)|reps|Piernas|legs|Sentadilla|Peso Corporal|q57 g33 h6 a4|sentadilla sin peso, sentadilla libre sin peso, bodyweight squat, sentadilla con peso corporal|Pies al ancho de los hombros.;Bajá hasta que la cadera pase la rodilla.;Subí estirando la cadera.
Sentadilla a una Pierna (Pistol Squat)|reps|Piernas|legs|Sentadilla|Peso Corporal|q53 g30 h6 hf6 a5|pistol, pistols, single leg squat|Una pierna estirada al frente.;Bajá controlando con la otra.;Subí sin apoyar el pie.
Zancadas sin Peso (Bodyweight Lunge)|reps|Piernas|legs|Sentadilla|Peso Corporal|q48 g36 h12 a4|air lunge, zancadas con peso corporal, walking lunge sin peso|Da un paso largo.;Bajá la rodilla de atrás hasta casi tocar el piso.;Empujá con la de adelante y alterná.
Subidas al Cajón sin Peso (Box Step-up)|reps|Piernas|legs|Sentadilla|Cajón|q48 g34 h10 c8|step up sin peso, box step over, step over, pasar el cajon pisando|Un pie completo en el cajón.;Subí empujando con esa pierna.;Bajá con control y alterná.
Sentadilla Isométrica en Pared (Wall Sit)|time|Piernas|legs|Sentadilla|Peso Corporal|q75 g18 h4 c3|silla en la pared, sentarse en la pared, silla romana en pared|Espalda contra la pared.;Rodillas a 90 grados.;Aguantá sin apoyar las manos en las piernas.
Paso de Oso (Bear Crawl)|reps|Core|core|Traslación de Cuerpo Completo|Peso Corporal|a26 o10 fd24 q22 tt8 ch6 t4|caminata de oso, gateo de oso|Manos y pies en el piso, rodillas cerca del piso.;Avanzá con mano y pie contrarios.;Cadera baja y espalda plana.
Correr (Run)|cardio|Cardio|legs|Cardio|Ninguno|q28 c28 h20 g18 hf6|correr, run, carrera, trotar, shuttle run, corrida, sprint|Pasos cortos y rápidos.;Hombros sueltos y mirada al frente.;Buscá un ritmo que puedas sostener.
Remo en Ergómetro (Row Erg)|cardio|Cardio|back|Cardio|Remo|q24 g17 h13 l18 t10 bl4 bs4 f6 lb4|remo ergometro, remo en maquina concept, remar, rower, row, rowing, row erg, concept 2|Empujá primero con las piernas.;Después abrí la espalda y jalá con los brazos.;Volvé en el orden contrario.
Bicicleta de Aire (Assault Bike)|cardio|Cardio|legs|Cardio|Bicicleta de Aire|q38 g18 h12 c8 fd8 ch6 l5 tt5|assault bike, assault, echo bike, air bike, airbike, bici de aire, fan bike, bike assault|Asiento a la altura de la cadera.;Empujá y jalá con los brazos mientras pedaleás.;Empezá más suave de lo que creés.
Bicicleta Ergómetro (Bike Erg)|cardio|Cardio|legs|Cardio|Bicicleta|q52 g22 h14 c12|bikeerg, bici ergometro|Ajustá el asiento a la cadera.;Pedaleá redondo y parejo.;Subí la resistencia de a poco.
Ergómetro de Esquí (Ski Erg)|cardio|Cardio|back|Cardio|SkiErg|l36 tl15 tt8 a20 rd6 g7 h5 f3|ski, skierg, esqui|Brazos arriba y jalá los mangos hacia abajo.;Acompañá con el abdomen y la cadera.;Volvé a pararte derecho.
Nadar (Swim)|cardio|Cardio|back|Cardio|Ninguno|l32 fd12 sd10 ch12 tl9 rd6 a9 g5 q5|nadar, natacion, swim, swimming|Cuerpo largo y horizontal.;Girá para respirar, sin levantar la cabeza.;Patada corta y constante.
`;

export const CROSSFIT = ROWS.trim().split('\n').map(line => {
  const [name, type, group, radar, pattern, equipment, muscles, also, how] = line.split('|');
  const anatomy = muscles.split(' ').map(x => { const m = x.match(/^([a-z]+)(\d+)$/); return { zone: MUSCLES[m[1]][0], text: MUSCLES[m[1]][1], pct: +m[2] }; })
    .sort((a, b) => b.pct - a.pct);
  return { name, type, group, radar, pattern, equipment, focus: 'CrossFit', anatomy, also: also.split(',').map(s => s.trim()).filter(Boolean), how: how.split(';') };
});

// Principal: los que hacen al menos la mitad del trabajo del que más hace.
export const roleOf = (move, row) => row.pct * 2 >= move.anatomy[0].pct ? 'primary' : 'secondary';

const BY_NAME = new Map(CROSSFIT.map(m => [m.name.toLowerCase(), m]));
export const crossfitMove = name => BY_NAME.get(String(name || '').trim().toLowerCase()) || null;

// Para "¿Cómo se hace?" y el mapa de calor: la misma forma que las guías.
const GUIDES = new Map(CROSSFIT.map(m => {
  const short = m.name.replace(/\s*\([^)]*\)/g, '').trim();
  const key = 'cf_' + short.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, '_');
  return [m.name, { key, name: short, img: key === 'cf_salto_de_cuerda_simple' ? 'Rope_Jumping' : null, how: m.how,
    muscles: m.anatomy.slice(0, 3).map(a => MUSCLE_NAMES[a.zone]).join(', '), anatomy: Object.fromEntries(m.anatomy.map(a => [a.zone, a.pct])) }];
}));
const BY_KEY = new Map([...GUIDES.values()].map(g => [g.key, g]));
export const crossfitGuide = name => GUIDES.get(crossfitMove(name)?.name) || null;
export const crossfitAnatomy = key => BY_KEY.get(key)?.anatomy || null;
