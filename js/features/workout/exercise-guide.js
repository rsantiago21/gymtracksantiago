// =========================================================
// js/features/workout/exercise-guide.js
// Nombres sencillos + "¿Cómo se hace?" con ilustración animada.
//
// Las ilustraciones vienen de Free Exercise DB
// (https://github.com/yuhonas/free-exercise-db), publicada como dominio
// público (Unlicense). Se guardan en assets/ejercicios/<id>/0.jpg y 1.jpg
// (posición inicial y final); alternarlas da la animación.
//
// Cada ejercicio de tu catálogo se reconoce por palabras de su nombre, en
// español o inglés. Si el reconocimiento se equivoca, en la ficha puedes
// elegir otra ilustración y ponerle tu propio nombre corto; eso se guarda en
// tus ajustes (settings.exerciseGuide / settings.exerciseAliases).
// =========================================================
import { state } from '../../core/state.js';
import { $, esc } from '../../core/utils.js';
import { modal, closeModal } from '../../core/ui.js';
import { crossfitGuide } from './crossfit-moves.js';
import { saveSettings, saveLocalSettings } from '../../core/theme.js';

const IMG_BASE = 'assets/ejercicios/';
const SHORT_NAME_MAX = 24;

// m: grupos de palabras; deben aparecer todos (cualquier alternativa de cada grupo).
// no: palabras que descartan la entrada.
// Las palabras se comparan contra el inicio de cada palabra del nombre, sin tildes.
export const GUIDES = [
  // ---------- Pecho ----------
  { key:'bench_incline_db', name:'Press inclinado con mancuernas', img:'Incline_Dumbbell_Press', muscles:'Pecho alto, hombros, tríceps',
    m:[['press','bench','banca'],['inclin','incline'],['mancuern','dumbbell','db']],
    how:['Banco a unos 30–45°.','Baja las mancuernas a los lados del pecho alto.','Empuja hacia arriba juntándolas un poco.'] },
  { key:'bench_incline', name:'Press inclinado', img:'Barbell_Incline_Bench_Press_-_Medium_Grip', muscles:'Pecho alto, hombros, tríceps',
    m:[['press','bench','banca'],['inclin','incline']], no:['mancuern','dumbbell','smith','maquina','machine'],
    how:['Banco a unos 30–45°.','Baja la barra a la parte alta del pecho.','Empuja hasta estirar los brazos sin bloquear de golpe.'] },
  { key:'bench_incline_smith', name:'Press inclinado en Smith', img:'Smith_Machine_Incline_Bench_Press', muscles:'Pecho alto, hombros, tríceps',
    m:[['press','bench','banca'],['inclin','incline'],['smith','multipower']],
    how:['Banco inclinado bajo la barra guiada.','Baja la barra al pecho alto.','Empuja controlando la subida.'] },
  { key:'bench_decline', name:'Press declinado', img:'Decline_Barbell_Bench_Press', muscles:'Pecho bajo, tríceps',
    m:[['press','bench','banca'],['declin','decline']],
    how:['Banco con la cabeza más abajo que la cadera.','Baja la barra a la parte baja del pecho.','Empuja hacia arriba.'] },
  { key:'bench_db', name:'Press de pecho con mancuernas', img:'Dumbbell_Bench_Press', muscles:'Pecho, hombros, tríceps',
    m:[['press','bench','banca','pecho'],['mancuern','dumbbell','db']], no:['inclin','declin','hombro','shoulder','militar'],
    how:['Acostado en banco plano, una mancuerna en cada mano.','Baja hasta los lados del pecho.','Empuja hacia arriba.'] },
  { key:'bench_machine', name:'Press de pecho en máquina', img:'Machine_Bench_Press', muscles:'Pecho, hombros, tríceps',
    m:[['press','bench','banca','pecho','chest'],['maquina','machine','hammer','sentado','seated']], no:['inclin','declin','hombro','shoulder','militar','pierna','leg'],
    how:['Ajusta el asiento: agarres a la altura del pecho.','Empuja hacia adelante sin despegar la espalda.','Vuelve despacio.'] },
  { key:'bench_close', name:'Press de banca agarre cerrado', img:'Close-Grip_Barbell_Bench_Press', muscles:'Tríceps, pecho',
    m:[['press','bench','banca'],['cerrad','close','estrech','angost']],
    how:['Manos a la anchura de los hombros.','Baja la barra rozando el cuerpo con codos pegados.','Empuja con los tríceps.'] },
  { key:'bench', name:'Press de banca', img:'Barbell_Bench_Press_-_Medium_Grip', muscles:'Pecho, hombros, tríceps',
    m:[['press','bench','banca']], no:['inclin','declin','mancuern','dumbbell','cerrad','close','pierna','leg','hombro','shoulder','militar','overhead'],
    how:['Acostado, ojos bajo la barra, pies firmes.','Baja la barra a la mitad del pecho.','Empuja hasta estirar los brazos.'] },
  { key:'fly_cable', name:'Cruce de poleas', img:'Cable_Crossover', muscles:'Pecho',
    m:[['cruce','crossover','cross','apertura','fly','flye','pec'],['polea','cable','crossover','cruce']], no:['posterior','rear','invers','reverse','jalon','pulldown'],
    how:['De pie entre las dos poleas, un paso adelante.','Junta las manos al frente en arco.','Abre despacio hasta sentir el estiramiento.'] },
  { key:'fly_machine', name:'Aperturas en máquina (pec deck)', img:'Butterfly', muscles:'Pecho',
    m:[['pec','mariposa','butterfly','contractor','apertura','fly','peck']], no:['posterior','rear','invers','reverse','mancuern','dumbbell','polea','cable','inclin'],
    how:['Espalda pegada al respaldo.','Junta los brazos al frente.','Abre despacio sin pasar la línea de los hombros.'] },
  { key:'fly_incline', name:'Aperturas inclinadas', img:'Incline_Dumbbell_Flyes', muscles:'Pecho alto',
    m:[['apertura','fly','flye'],['inclin','incline']],
    how:['Banco inclinado, mancuernas arriba.','Abre los brazos en arco con codos un poco flexionados.','Cierra apretando el pecho.'] },
  { key:'fly_db', name:'Aperturas con mancuernas', img:'Dumbbell_Flyes', muscles:'Pecho',
    m:[['apertura','fly','flye']], no:['posterior','rear','invers','reverse','polea','cable','inclin','maquina','machine','pec'],
    how:['Acostado, mancuernas sobre el pecho.','Abre en arco con codos un poco flexionados.','Cierra como abrazando un árbol.'] },
  { key:'pushup', name:'Flexiones (lagartijas)', img:'Pushups', muscles:'Pecho, tríceps, core',
    m:[['flexion','lagartij','push up','pushup','push-up','pechada','planchas de pecho']],
    how:['Manos un poco más abiertas que los hombros.','Cuerpo recto de cabeza a talones.','Baja el pecho casi al suelo y empuja.'] },
  { key:'dips', name:'Fondos en paralelas', img:'Dips_-_Chest_Version', muscles:'Pecho bajo, tríceps',
    m:[['fondo','dip']], no:['banco','bench','maquina','machine'],
    how:['Sujétate en las barras con brazos estirados.','Baja flexionando los codos.','Sube empujando hasta estirar.'] },
  { key:'dips_bench', name:'Fondos en banco', img:'Bench_Dips', muscles:'Tríceps',
    m:[['fondo','dip'],['banco','bench','silla']],
    how:['Manos en el borde del banco, piernas al frente.','Baja doblando los codos hacia atrás.','Sube con los tríceps.'] },
  { key:'pullover', name:'Pullover', img:'Bent-Arm_Dumbbell_Pullover', muscles:'Pecho, dorsales',
    m:[['pullover','pull over','jalon tras nuca acostado']],
    how:['Acostado, mancuerna sobre el pecho con ambas manos.','Llévala hacia atrás por encima de la cabeza.','Vuelve con los brazos casi estirados.'] },

  // ---------- Espalda ----------
  { key:'chinup', name:'Dominadas supinas (chin-up)', img:'Chin-Up', muscles:'Dorsales, bíceps',
    m:[['chin','dominada supin','dominadas supin','dominada con agarre supino']],
    how:['Palmas hacia ti, brazos estirados.','Sube hasta pasar la barbilla de la barra.','Baja controlando.'] },
  { key:'pullup_assist', name:'Dominadas asistidas', img:'Band_Assisted_Pull-Up', muscles:'Dorsales, bíceps',
    m:[['dominad','pull up','pullup','pull-up'],['asistid','assist','banda','band','maquina','machine','gravitron']],
    how:['Usa la banda o la máquina como ayuda.','Sube llevando el pecho a la barra.','Baja despacio.'] },
  { key:'pullup', name:'Dominadas', img:'Pullups', muscles:'Dorsales, bíceps',
    m:[['dominad','pull up','pullup','pull-up','barra fija']], no:['asistid','assist','banda','band','chin','supin'],
    how:['Agarre un poco más ancho que los hombros.','Sube llevando el pecho a la barra.','Baja hasta estirar los brazos.'] },
  { key:'pulldown_close', name:'Jalón al pecho agarre cerrado', img:'Close-Grip_Front_Lat_Pulldown', muscles:'Dorsales, bíceps',
    m:[['jalon','pulldown','pull down','jalones'],['cerrad','close','estrech','neutro','triangulo','v bar','v-bar']], no:['tricep','brazo recto','straight','rigid'],
    how:['Sentado, agarre estrecho.','Lleva el agarre al pecho sacando pecho.','Sube despacio.'] },
  { key:'pulldown_straight', name:'Jalón con brazos rectos', img:'Straight-Arm_Pulldown', muscles:'Dorsales',
    m:[['jalon','pulldown','pull down','pullover'],['brazo recto','brazos recto','straight','rigid','pullover en polea']], no:['tricep'],
    how:['De pie frente a la polea alta.','Baja la barra hasta los muslos con brazos casi rectos.','Sube controlando.'] },
  { key:'pulldown', name:'Jalón al pecho', img:'Wide-Grip_Lat_Pulldown', muscles:'Dorsales, bíceps',
    m:[['jalon','pulldown','pull down','jalones','lat pull']], no:['tricep','cerrad','close','estrech','straight','brazo recto'],
    how:['Sentado, muslos sujetos, agarre ancho.','Baja la barra al pecho alto.','Sube despacio hasta estirar.'] },
  { key:'row_cable', name:'Remo sentado en polea', img:'Seated_Cable_Rows', muscles:'Espalda media, dorsales, bíceps',
    m:[['remo','row'],['sentad','seated','polea','cable','gironda']], no:['menton','upright','alto','vertical','ergomet','maquina de remo','rowing machine','cardio'],
    how:['Sentado con espalda recta y rodillas un poco flexionadas.','Tira del agarre hacia el abdomen.','Junta las escápulas y vuelve despacio.'] },
  { key:'row_tbar', name:'Remo en T', img:'T-Bar_Row_with_Handle', muscles:'Espalda media, dorsales',
    m:[['remo','row'],['t bar','tbar','t-bar','en t','landmine','barra t']],
    how:['Inclinado con la espalda recta.','Tira del agarre hacia el pecho.','Baja controlando.'] },
  { key:'row_db', name:'Remo con mancuerna', img:'One-Arm_Dumbbell_Row', muscles:'Dorsales, espalda media',
    m:[['remo','row'],['mancuern','dumbbell','db','una mano','un brazo','unilateral','one arm']], no:['menton','upright','inclin'],
    how:['Rodilla y mano apoyadas en el banco.','Tira de la mancuerna hacia la cadera.','Baja estirando el brazo.'] },
  { key:'row_machine', name:'Remo en máquina', img:'Seated_Cable_Rows', muscles:'Espalda media, dorsales',
    m:[['remo','row'],['maquina','machine','hammer','articulad']], no:['menton','upright','ergomet','maquina de remo','rowing machine','cardio'],
    how:['Pecho apoyado en el respaldo.','Tira de los agarres llevando los codos atrás.','Vuelve despacio.'] },
  { key:'row_inverted', name:'Remo invertido', img:'Inverted_Row', muscles:'Espalda, bíceps',
    m:[['remo','row'],['invertid','inverted','australian','australiano','trx']],
    how:['Cuelga bajo una barra con cuerpo recto.','Tira llevando el pecho a la barra.','Baja controlando.'] },
  { key:'row_upright', name:'Remo al mentón', img:'Smith_Machine_Upright_Row', muscles:'Hombros, trapecio',
    m:[['remo','row'],['menton','upright','alto','vertical','al cuello']],
    how:['De pie, barra o mancuernas al frente.','Sube pegado al cuerpo hasta el pecho.','Codos más altos que las manos.'] },
  { key:'row_bb', name:'Remo con barra', img:'Bent_Over_Barbell_Row', muscles:'Espalda media, dorsales',
    m:[['remo','row']], no:['menton','upright','sentad','seated','polea','cable','mancuern','dumbbell','t bar','tbar','maquina','machine','invertid','ergomet','cardio','alto','vertical'],
    how:['Inclina el torso con la espalda recta.','Tira de la barra hacia el ombligo.','Baja estirando los brazos.'] },
  { key:'deadlift_romanian', name:'Peso muerto rumano', img:'Romanian_Deadlift', muscles:'Isquiotibiales, glúteos, lumbar',
    m:[['rumano','romanian','rdl','piernas rigid','pierna rigid','stiff','piernas rect','pierna rect']],
    how:['Rodillas apenas flexionadas.','Baja la barra pegada a las piernas llevando la cadera atrás.','Sube apretando glúteos.'] },
  { key:'deadlift_sumo', name:'Peso muerto sumo', img:'Sumo_Deadlift', muscles:'Glúteos, piernas, espalda',
    m:[['peso muerto','deadlift'],['sumo']],
    how:['Pies muy abiertos, manos por dentro de las piernas.','Empuja el suelo y sube con la espalda recta.','Baja controlando.'] },
  { key:'deadlift', name:'Peso muerto', img:'Barbell_Deadlift', muscles:'Espalda, glúteos, piernas',
    m:[['peso muerto','deadlift']], no:['rumano','romanian','rigid','stiff','sumo','rect'],
    how:['Barra sobre la mitad del pie.','Espalda recta, sube empujando el suelo.','Baja la barra pegada a las piernas.'] },
  { key:'hyperext', name:'Hiperextensiones (lumbares)', img:'Hyperextensions_Back_Extensions', muscles:'Lumbar, glúteos',
    m:[['hiperexten','hyperexten','lumbar','extension de espalda','extensiones de espalda','back extension']],
    how:['Cadera apoyada en el banco.','Baja el torso con la espalda recta.','Sube hasta alinear el cuerpo.'] },
  { key:'goodmorning', name:'Buenos días', img:'Good_Morning', muscles:'Isquiotibiales, lumbar',
    m:[['buenos dias','good morning']],
    how:['Barra sobre la espalda alta.','Inclina el torso llevando la cadera atrás.','Sube con la espalda recta.'] },
  { key:'shrug', name:'Encogimientos de hombros', img:'Dumbbell_Shrug', muscles:'Trapecio',
    m:[['encogimient','shrug','trapecio']],
    how:['De pie con peso en las manos.','Sube los hombros hacia las orejas.','Baja despacio.'] },

  // ---------- Piernas ----------
  { key:'squat_front', name:'Sentadilla frontal', img:'Front_Squat_Clean_Grip', muscles:'Cuádriceps, glúteos, core',
    m:[['sentadill','squat'],['frontal','front']],
    how:['Barra apoyada delante de los hombros.','Baja con el torso erguido.','Sube empujando el suelo.'] },
  { key:'squat_hack', name:'Sentadilla hack', img:'Hack_Squat', muscles:'Cuádriceps, glúteos',
    m:[['hack','jaca']],
    how:['Espalda pegada al respaldo de la máquina.','Baja flexionando las rodillas.','Sube sin bloquear las rodillas.'] },
  { key:'squat_bulgarian', name:'Sentadilla búlgara', img:'Split_Squat_with_Dumbbells', muscles:'Cuádriceps, glúteos',
    m:[['bulgar','split squat','sentadilla dividida','zancada estatica','zancada bulgara']],
    how:['Pie de atrás apoyado en un banco.','Baja la rodilla de atrás hacia el suelo.','Sube con la pierna de adelante.'] },
  { key:'squat_goblet', name:'Sentadilla goblet (con mancuerna)', img:'Goblet_Squat', muscles:'Cuádriceps, glúteos',
    m:[['sentadill','squat'],['goblet','copa','mancuern','dumbbell','kettlebell','pesa rusa']], no:['bulgar'],
    how:['Sujeta la mancuerna pegada al pecho.','Baja entre las rodillas con el torso erguido.','Sube empujando el suelo.'] },
  { key:'squat_smith', name:'Sentadilla en Smith', img:'Smith_Machine_Squat', muscles:'Cuádriceps, glúteos',
    m:[['sentadill','squat'],['smith','multipower','guiad']],
    how:['Barra guiada sobre la espalda alta.','Pies un poco adelantados.','Baja y sube controlando.'] },
  { key:'squat_bw', name:'Sentadilla sin peso', img:'Bodyweight_Squat', muscles:'Cuádriceps, glúteos',
    m:[['sentadill','squat'],['sin peso','bodyweight','peso corporal','aire','air']],
    how:['Pies al ancho de los hombros.','Baja como si te sentaras.','Sube empujando el suelo.'] },
  { key:'squat', name:'Sentadilla', img:'Barbell_Squat', muscles:'Cuádriceps, glúteos',
    m:[['sentadill','squat']], no:['frontal','front','hack','bulgar','split','goblet','copa','mancuern','dumbbell','smith','multipower','sin peso','bodyweight','salto','jump','sumo'],
    how:['Barra sobre la espalda alta.','Baja con el pecho arriba, rodillas hacia afuera.','Sube empujando el suelo.'] },
  { key:'squat_sumo', name:'Sentadilla sumo', img:'Plie_Dumbbell_Squat', muscles:'Glúteos, aductores, cuádriceps',
    m:[['sentadill','squat'],['sumo','plie']],
    how:['Pies muy abiertos, puntas hacia afuera.','Baja con el torso erguido.','Sube apretando glúteos.'] },
  { key:'legpress', name:'Prensa de piernas', img:'Leg_Press', muscles:'Cuádriceps, glúteos',
    m:[['prensa','leg press','press de pierna','press pierna','press de piernas']], no:['pantorrill','gemel','calf'],
    how:['Pies al ancho de los hombros en la plataforma.','Baja hasta formar unos 90° con las rodillas.','Empuja sin bloquear las rodillas.'] },
  { key:'lunge', name:'Zancadas (desplantes)', img:'Dumbbell_Lunges', muscles:'Cuádriceps, glúteos',
    m:[['zancad','estocad','desplant','lunge','tijera']], no:['bulgar','estatica','salto','jump'],
    how:['Da un paso largo al frente.','Baja la rodilla de atrás cerca del suelo.','Empuja con la pierna de adelante para volver.'] },
  { key:'stepup', name:'Subidas al cajón', img:'Dumbbell_Step_Ups', muscles:'Cuádriceps, glúteos',
    m:[['step up','step-up','stepup','subida','subidas']],
    how:['Un pie completo sobre el cajón o banco.','Sube empujando con esa pierna.','Baja controlando.'] },
  { key:'legext', name:'Extensión de cuádriceps', img:'Leg_Extensions', muscles:'Cuádriceps',
    m:[['extension','extensiones','leg ext','sillon'],['cuadricep','quad','pierna','leg','sillon']], no:['tricep','espalda','back','lumbar','cadera','hip'],
    how:['Sentado con la espalda apoyada.','Estira las piernas hasta arriba.','Baja despacio.'] },
  { key:'legcurl_seated', name:'Curl femoral sentado', img:'Seated_Leg_Curl', muscles:'Isquiotibiales',
    m:[['curl','flexion'],['femoral','isquio','leg','pierna','hamstring'],['sentad','seated']],
    how:['Sentado, rodillo sobre los tobillos.','Lleva los talones hacia abajo y atrás.','Vuelve despacio.'] },
  { key:'legcurl', name:'Curl femoral', img:'Lying_Leg_Curls', muscles:'Isquiotibiales',
    m:[['curl','flexion'],['femoral','isquio','leg','pierna','hamstring']], no:['sentad','seated','biceps','bicep'],
    how:['Acostado boca abajo, rodillo sobre los tobillos.','Lleva los talones a los glúteos.','Baja despacio.'] },
  { key:'calf_seated', name:'Pantorrillas sentado', img:'Seated_Calf_Raise', muscles:'Pantorrillas',
    m:[['pantorrill','gemel','calf','soleo','talon'],['sentad','seated']],
    how:['Sentado con el peso sobre las rodillas.','Sube los talones lo más alto posible.','Baja hasta estirar.'] },
  { key:'calf', name:'Elevación de pantorrillas', img:'Standing_Calf_Raises', muscles:'Pantorrillas',
    m:[['pantorrill','gemel','calf','talon','talones']], no:['sentad','seated','estiramiento','stretch'],
    how:['Puntas de los pies sobre un escalón.','Sube los talones lo más alto posible.','Baja hasta estirar.'] },
  { key:'hipthrust', name:'Hip thrust (empuje de cadera)', img:'Barbell_Hip_Thrust', muscles:'Glúteos',
    m:[['hip thrust','hipthrust','empuje de cadera','empujes de cadera','thrust']],
    how:['Espalda alta apoyada en un banco, barra sobre la cadera.','Sube la cadera hasta alinear tronco y muslos.','Aprieta glúteos y baja.'] },
  { key:'glutebridge', name:'Puente de glúteo', img:'Barbell_Glute_Bridge', muscles:'Glúteos',
    m:[['puente','bridge','elevacion de cadera','elevaciones de cadera']], no:['lateral','side'],
    how:['Acostado con rodillas flexionadas.','Sube la cadera apretando glúteos.','Baja despacio.'] },
  { key:'glutekick', name:'Patada de glúteo', img:'Glute_Kickback', muscles:'Glúteos',
    m:[['patada','kickback','kick back'],['glute','gluteo','pierna','cadera','polea','cable']], no:['tricep'],
    how:['En cuatro apoyos o en polea.','Lleva una pierna atrás y arriba.','Vuelve controlando.'] },
  { key:'abductor', name:'Abductores (abrir piernas)', img:'Thigh_Abductor', muscles:'Glúteo medio',
    m:[['abductor','abduccion','abduction']],
    how:['Sentado en la máquina.','Abre las piernas hacia afuera.','Cierra despacio.'] },
  // De pie en polea: no hay ilustración libre de esta versión, mejor sin foto
  // que con la de la máquina sentada.
  { key:'abductor_cable', name:'Abducción de cadera en polea', img:null, muscles:'Glúteo medio',
    m:[['abductor','abduccion','abduction'],['polea','cable','standing']],
    how:['De pie de lado a la polea, tobillera en la pierna de afuera.','Agarrate de la máquina y llevá la pierna hacia afuera, sin inclinar el cuerpo.','Volvé despacio.'] },
  { key:'adductor_cable', name:'Aducción de cadera en polea', img:'Cable_Hip_Adduction', muscles:'Aductores',
    m:[['aductor','aduccion','adductor','adduction'],['polea','cable','standing']],
    how:['De pie de lado a la polea, tobillera en la pierna de adentro.','Agarrate de la máquina y cruzá la pierna por delante de la otra.','Volvé despacio.'] },
  { key:'adductor', name:'Aductores (cerrar piernas)', img:'Thigh_Adductor', muscles:'Aductores',
    m:[['aductor','aduccion','adductor','adduction']],
    how:['Sentado en la máquina.','Junta las piernas.','Abre despacio.'] },

  // ---------- Hombros ----------
  { key:'arnold', name:'Press Arnold', img:'Arnold_Dumbbell_Press', muscles:'Hombros',
    m:[['arnold']],
    how:['Mancuernas frente a la cara, palmas hacia ti.','Gira las palmas mientras subes.','Baja deshaciendo el giro.'] },
  { key:'ohp_db', name:'Press de hombro con mancuernas', img:'Dumbbell_Shoulder_Press', muscles:'Hombros, tríceps',
    m:[['press','empuje'],['hombro','shoulder','militar','military','overhead','deltoid'],['mancuern','dumbbell','db']],
    how:['Sentado, mancuernas a la altura de las orejas.','Empuja hacia arriba.','Baja hasta la altura de las orejas.'] },
  { key:'ohp_machine', name:'Press de hombro en máquina', img:'Machine_Shoulder_Military_Press', muscles:'Hombros, tríceps',
    m:[['press','empuje'],['hombro','shoulder','militar','military','overhead','deltoid'],['maquina','machine','smith','hammer']],
    how:['Ajusta el asiento: agarres a la altura de los hombros.','Empuja hacia arriba.','Baja despacio.'] },
  { key:'ohp', name:'Press militar', img:'Standing_Military_Press', muscles:'Hombros, tríceps',
    m:[['press','empuje'],['hombro','shoulder','militar','military','overhead','deltoid']],
    how:['Barra a la altura de la clavícula.','Empuja por encima de la cabeza.','Baja controlando.'] },
  { key:'lateral', name:'Elevaciones laterales', img:'Side_Lateral_Raise', muscles:'Hombro (lateral)',
    m:[['elevacion','elevaciones','vuelo','raise','alzada'],['lateral','laterales','side']], no:['frontal','front','posterior','rear','pierna','leg'],
    how:['De pie, mancuernas a los lados.','Sube los brazos hasta la altura de los hombros.','Baja despacio.'] },
  { key:'frontraise', name:'Elevaciones frontales', img:'Front_Dumbbell_Raise', muscles:'Hombro (frontal)',
    m:[['elevacion','elevaciones','vuelo','raise','alzada'],['frontal','frontales','front']],
    how:['De pie, peso frente a los muslos.','Sube al frente hasta la altura de los hombros.','Baja despacio.'] },
  { key:'reardelt', name:'Pájaros (hombro posterior)', img:'Seated_Bent-Over_Rear_Delt_Raise', muscles:'Hombro posterior, espalda alta',
    m:[['pajaro','posterior','rear delt','reverse fly','reverse flye','apertura invers','aperturas invers','vuelo posterior','deltoide posterior','peck deck invers','pec deck invers','reverse']], no:['curl','crunch','lunge','zancad'],
    how:['Inclinado hacia adelante con espalda recta.','Abre los brazos hacia los lados.','Baja despacio.'] },
  { key:'facepull', name:'Face pull (jalón a la cara)', img:'Face_Pull', muscles:'Hombro posterior, espalda alta',
    m:[['face pull','facepull','jalon a la cara','jalon a cara','tiron a la cara']],
    how:['Polea alta con cuerda.','Tira hacia la cara abriendo los codos.','Vuelve despacio.'] },

  // ---------- Brazos ----------
  { key:'curl_hammer', name:'Curl martillo', img:'Hammer_Curls', muscles:'Bíceps, antebrazo',
    m:[['martillo','hammer curl','curl hammer','neutro']], no:['press','banca','bench'],
    how:['Palmas mirándose entre sí.','Sube las mancuernas sin mover los codos.','Baja despacio.'] },
  { key:'curl_preacher', name:'Curl en banco Scott (predicador)', img:'Preacher_Curl', muscles:'Bíceps',
    m:[['curl','bicep'],['predicador','scott','preacher','atril']],
    how:['Brazos apoyados en el cojín.','Sube el peso hacia los hombros.','Baja hasta casi estirar.'] },
  { key:'curl_concentration', name:'Curl concentrado', img:'Concentration_Curls', muscles:'Bíceps',
    m:[['curl','bicep'],['concentrad','concentration']],
    how:['Sentado, codo apoyado en el muslo.','Sube la mancuerna hacia el hombro.','Baja despacio.'] },
  { key:'curl_incline', name:'Curl inclinado', img:'Alternate_Incline_Dumbbell_Curl', muscles:'Bíceps',
    m:[['curl','bicep'],['inclin','incline']],
    how:['Sentado en banco inclinado, brazos colgando.','Sube las mancuernas sin mover los codos.','Baja hasta estirar.'] },
  { key:'curl_cable', name:'Curl de bíceps en polea', img:'Standing_Biceps_Cable_Curl', muscles:'Bíceps',
    m:[['curl','bicep'],['polea','cable']], no:['tricep','femoral','leg','pierna','muneca','wrist','martillo','hammer'],
    how:['De pie frente a la polea baja.','Sube el agarre sin mover los codos.','Baja despacio.'] },
  { key:'curl_db', name:'Curl de bíceps con mancuernas', img:'Dumbbell_Bicep_Curl', muscles:'Bíceps',
    m:[['curl','bicep'],['mancuern','dumbbell','db','alterno','alternado','alternating']], no:['martillo','hammer','predicador','scott','preacher','concentrad','inclin','femoral','leg','pierna','muneca','wrist','tricep'],
    how:['De pie, mancuernas a los lados, palmas al frente.','Sube sin mover los codos.','Baja despacio.'] },
  { key:'curl', name:'Curl de bíceps', img:'Barbell_Curl', muscles:'Bíceps',
    m:[['curl','bicep']], no:['martillo','hammer','predicador','scott','preacher','concentrad','inclin','femoral','isquio','leg','pierna','muneca','wrist','tricep','polea','cable','mancuern','dumbbell','abdomin','crunch'],
    how:['De pie, barra con palmas al frente.','Sube sin mover los codos.','Baja despacio.'] },
  { key:'wristcurl', name:'Curl de muñeca (antebrazo)', img:'Seated_Palm-Up_Barbell_Wrist_Curl', muscles:'Antebrazo',
    m:[['muneca','wrist','antebrazo','forearm']],
    how:['Antebrazos apoyados en los muslos.','Sube el peso solo con la muñeca.','Baja despacio.'] },
  { key:'tri_rope', name:'Tríceps en polea con cuerda', img:'Triceps_Pushdown_-_Rope_Attachment', muscles:'Tríceps',
    m:[['tricep','pushdown','push down','jalon','extension'],['cuerda','rope']], no:['nuca','overhead','cabeza','trasnuca','tras nuca'],
    how:['Polea alta, codos pegados al cuerpo.','Empuja hacia abajo abriendo la cuerda al final.','Sube despacio.'] },
  { key:'tri_overhead', name:'Extensión de tríceps sobre la cabeza', img:'Cable_Rope_Overhead_Triceps_Extension', muscles:'Tríceps',
    m:[['tricep','extension','copa','nuca'],['nuca','overhead','cabeza','copa','trasnuca','tras nuca','francesa de pie']], no:['skull','frances','acostad','lying'],
    how:['Peso detrás de la cabeza, codos apuntando arriba.','Estira los brazos hacia arriba.','Baja despacio.'] },
  { key:'tri_skull', name:'Press francés (rompecráneos)', img:'EZ-Bar_Skullcrusher', muscles:'Tríceps',
    m:[['frances','skull','rompecraneo','rompe craneo','lying tricep','extension acostad']],
    how:['Acostado, barra sobre la frente.','Baja doblando solo los codos.','Estira los brazos.'] },
  { key:'tri_kickback', name:'Patada de tríceps', img:'Tricep_Dumbbell_Kickback', muscles:'Tríceps',
    m:[['patada','kickback','kick back'],['tricep']],
    how:['Inclinado, codo pegado al cuerpo.','Estira el brazo hacia atrás.','Vuelve despacio.'] },
  { key:'tri_pushdown', name:'Tríceps en polea', img:'Triceps_Pushdown', muscles:'Tríceps',
    m:[['tricep','pushdown','push down']], no:['nuca','overhead','cabeza','frances','skull','patada','kickback','fondo','dip','press','cerrad'],
    how:['Polea alta, codos pegados al cuerpo.','Empuja hacia abajo hasta estirar.','Sube despacio.'] },

  // ---------- Core ----------
  { key:'plank_side', name:'Plancha lateral', img:'Side_Bridge', muscles:'Oblicuos, core',
    m:[['plancha','plank','puente','bridge'],['lateral','side']],
    how:['De lado, apoyado en el antebrazo.','Sube la cadera hasta alinear el cuerpo.','Mantén la posición.'] },
  { key:'plank', name:'Plancha', img:'Plank', muscles:'Core',
    m:[['plancha','plank']], no:['lateral','side','pecho'],
    how:['Antebrazos en el suelo, cuerpo recto.','Aprieta abdomen y glúteos.','Mantén sin hundir la cadera.'] },
  { key:'legraise_hanging', name:'Elevación de piernas colgado', img:'Hanging_Leg_Raise', muscles:'Abdomen bajo',
    m:[['elevacion','elevaciones','raise','levantamiento'],['pierna','rodilla','leg','knee'],['colgad','hanging','barra','paralela','capitan','captain']],
    how:['Cuelga de la barra.','Sube las piernas sin balancearte.','Baja despacio.'] },
  { key:'legraise', name:'Elevación de piernas', img:'Flat_Bench_Lying_Leg_Raise', muscles:'Abdomen bajo',
    m:[['elevacion','elevaciones','raise','levantamiento'],['pierna','leg']], no:['lateral','side','pantorrill','gemel','calf','frontal','front'],
    how:['Acostado, manos bajo la cadera.','Sube las piernas rectas.','Baja sin tocar el suelo.'] },
  { key:'russian', name:'Giros rusos', img:'Russian_Twist', muscles:'Oblicuos',
    m:[['russian','ruso','rusos','giro','twist','rotacion']],
    how:['Sentado con el torso inclinado atrás.','Gira el torso de lado a lado.','Mantén el abdomen apretado.'] },
  { key:'abwheel', name:'Rueda abdominal', img:'Ab_Roller', muscles:'Core',
    m:[['rueda','wheel','roller','rollout']],
    how:['De rodillas, manos en la rueda.','Rueda hacia adelante con el abdomen firme.','Vuelve sin arquear la espalda.'] },
  { key:'crunch_cable', name:'Crunch en polea', img:'Cable_Crunch', muscles:'Abdomen',
    m:[['crunch','abdomin','encogimiento abdominal'],['polea','cable','rodillas','kneeling']],
    how:['De rodillas frente a la polea alta.','Encoge el torso hacia el suelo.','Vuelve despacio.'] },
  { key:'crunch_machine', name:'Abdominales en máquina', img:'Ab_Crunch_Machine', muscles:'Abdomen',
    m:[['crunch','abdomin'],['maquina','machine']],
    how:['Sentado en la máquina.','Encoge el torso.','Vuelve despacio.'] },
  { key:'oblique', name:'Abdominales oblicuos', img:'Oblique_Crunches_-_On_The_Floor', muscles:'Oblicuos',
    m:[['oblicu','oblique','bicicleta abdominal','bicycle crunch']],
    how:['Acostado, rodillas flexionadas.','Gira el torso llevando el codo a la rodilla contraria.','Alterna lados.'] },
  { key:'crunch', name:'Abdominales (crunch)', img:'Crunches', muscles:'Abdomen',
    m:[['crunch','abdomin','abs','encogimiento abdominal','sit up','situp']], no:['polea','cable','maquina','machine','oblicu','rueda'],
    how:['Acostado, rodillas flexionadas.','Despega los hombros del suelo apretando el abdomen.','Baja despacio.'] },
  { key:'mountain', name:'Escaladores', img:'Mountain_Climbers', muscles:'Core, cardio',
    m:[['escalador','mountain','climber']],
    how:['Posición de plancha alta.','Lleva las rodillas al pecho alternando.','Mantén la cadera baja.'] },
  { key:'superman', name:'Superman', img:'Superman', muscles:'Lumbar',
    m:[['superman']],
    how:['Boca abajo, brazos al frente.','Sube brazos y piernas a la vez.','Baja despacio.'] },

  // ---------- Cuerpo completo / cardio ----------
  { key:'burpee', name:'Burpees', img:null, muscles:'Cuerpo completo',
    m:[['burpee']],
    how:['Baja a cuclillas y lleva los pies atrás.','Haz una flexión opcional.','Vuelve y salta arriba.'] },
  { key:'jacks', name:'Saltos de tijera', img:null, muscles:'Cardio',
    m:[['jumping jack','salto de tijera','saltos de tijera','tijeras']],
    how:['Salta abriendo piernas y brazos.','Vuelve juntando.','Mantén un ritmo constante.'] },
  { key:'rope', name:'Saltar la cuerda', img:'Rope_Jumping', muscles:'Cardio, pantorrillas',
    m:[['cuerda','rope','comba','suiza']], no:['tricep','polea','cable','face','jalon'],
    how:['Codos cerca del cuerpo.','Gira la cuerda con las muñecas.','Salta poco, en las puntas.'] },
  { key:'swing', name:'Swing con pesa rusa', img:'One-Arm_Kettlebell_Swings', muscles:'Glúteos, isquios, core',
    m:[['swing','balanceo']],
    how:['Pesa entre las piernas, cadera atrás.','Empuja la cadera al frente para subirla.','Deja que baje y repite.'] },
  { key:'farmer', name:'Paseo del granjero', img:'Farmers_Walk', muscles:'Agarre, core, trapecio',
    m:[['granjero','farmer']],
    how:['Peso pesado en cada mano.','Camina erguido con pasos cortos.','Mantén los hombros atrás.'] },
  { key:'treadmill', name:'Caminadora / correr', img:'Running_Treadmill', muscles:'Cardio',
    m:[['caminadora','cinta','treadmill','correr','trotar','running','run','jogging','caminar','walking','trote']], no:['zancad','lunge'],
    how:['Empieza suave para calentar.','Mantén un ritmo que puedas sostener.','Baja la velocidad para terminar.'] },
  { key:'bike', name:'Bicicleta estática', img:'Bicycling_Stationary', muscles:'Cardio, piernas',
    m:[['bicicleta','bici','bike','spinning','cicla','cycling','bicycling']], no:['abdomin','crunch'],
    how:['Ajusta el asiento a la altura de la cadera.','Pedalea a ritmo constante.','Sube la resistencia de a poco.'] },
  { key:'elliptical', name:'Elíptica', img:'Elliptical_Trainer', muscles:'Cardio',
    m:[['eliptic','elliptic']],
    how:['Pies firmes en los pedales.','Empuja y tira de los brazos.','Mantén un ritmo constante.'] },
  { key:'rower', name:'Máquina de remo (cardio)', img:'Rowing_Stationary', muscles:'Cardio, espalda, piernas',
    m:[['ergometr','maquina de remo','remo ergo','rowing machine','remoergometro','concept'],],
    how:['Empuja primero con las piernas.','Luego tira con la espalda y los brazos.','Vuelve en orden inverso.'] }
];

const GUIDE_BY_KEY = Object.fromEntries(GUIDES.map(g => [g.key, g]));

// ---------------------------------------------------------
// Normalización y reconocimiento
// ---------------------------------------------------------
export function norm(s) {
  return ' ' + String(s || '')
    .normalize('NFD').replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .trim() + ' ';
}

function hasWord(n, kw) {
  return n.includes(' ' + norm(kw).trim());
}

function scoreGuide(g, n) {
  if (g.no && g.no.some(k => hasWord(n, k))) return 0;
  let score = 0;
  for (const group of g.m) {
    const hit = group.find(k => hasWord(n, k));
    if (!hit) return 0;
    score += 10 + hit.length;  // más grupos y palabras más largas = más específico
  }
  return score;
}

const _matchCache = new Map();
export function matchGuide(name) {
  const n = norm(name);
  if (_matchCache.has(n)) return _matchCache.get(n);
  // Los de CrossFit se reconocen por su nombre exacto: "Burpee con Dominada" no es una dominada.
  let best = crossfitGuide(name), bestScore = 0;
  if (best) { _matchCache.set(n, best); return best; }
  // Un estiramiento no es el ejercicio de ese músculo: "Estiramiento de Pecho" salía
  // con el nombre y el dibujo del pec deck.
  if (!/^ (estir|stretch)/.test(n)) for (const g of GUIDES) {
    const s = scoreGuide(g, n);
    if (s > bestScore) { best = g; bestScore = s; }
  }
  _matchCache.set(n, best);
  return best;
}

// ---------------------------------------------------------
// API para el resto de la app
// ---------------------------------------------------------
function guideMap()  { return state.settings.exerciseGuide   || (state.settings.exerciseGuide = {}); }
function aliasMap()  { return state.settings.exerciseAliases || (state.settings.exerciseAliases = {}); }

// Guía de un ejercicio (objeto de tu catálogo). null si no hay.
export function guideFor(ex) {
  if (!ex) return null;
  const chosen = ex.id != null ? guideMap()[ex.id] : undefined;
  if (chosen === 'none') return null;
  if (chosen && GUIDE_BY_KEY[chosen]) return GUIDE_BY_KEY[chosen];
  return matchGuide(ex.name);
}

// Nombre corto para mostrar.
export function displayName(ex) {
  if (!ex) return '';
  const alias = ex.id != null ? aliasMap()[ex.id] : '';
  if (alias) return alias;
  // Quitar lo que va entre paréntesis (suele ser el nombre técnico o en inglés).
  const clean = String(ex.name).replace(/\s*\([^)]*\)\s*/g, ' ').replace(/\s+/g, ' ').trim() || ex.name;
  // Si tu nombre ya es corto, se respeta; si es largo o técnico, se usa el de la guía.
  if (clean.length <= SHORT_NAME_MAX) return clean;
  const g = guideFor(ex);
  return g ? g.name : clean;
}

// Nombre original solo si aporta algo distinto al corto.
export function technicalName(ex) {
  if (!ex) return '';
  const short = displayName(ex);
  return norm(short) === norm(ex.name) ? '' : ex.name;
}

// Texto para buscar: nombre original + nombre corto + nombre de la guía.
export function searchText(ex) {
  const g = guideFor(ex);
  return norm([ex.name, displayName(ex), g ? g.name : ''].join(' '));
}

export function guideImages(g) {
  return g && g.img ? [`${IMG_BASE}${g.img}/0.jpg`, `${IMG_BASE}${g.img}/1.jpg`] : [];
}

export function guideThumbHtml(g, cls = '') {
  if (!g || !g.img) return '';
  const [a, b] = guideImages(g);
  return `<span class="ex-anim ${cls}" aria-hidden="true">
            <img src="${a}" alt="" loading="lazy" draggable="false"><img src="${b}" alt="" loading="lazy" draggable="false">
          </span>`;
}

// ---------------------------------------------------------
// Ficha "¿Cómo se hace?"
// ---------------------------------------------------------
export function openGuideSheet(ex, { onChange } = {}) {
  if (!ex) return;
  const g = guideFor(ex);
  const alias = aliasMap()[ex.id] || '';
  const chosen = guideMap()[ex.id] || '';

  const options = [...GUIDES].sort((a, b) => a.name.localeCompare(b.name, 'es'));

  modal(
    displayName(ex),
    `<div class="guide">
       ${g ? `
         ${g.img ? `<div class="guide-anim">${guideThumbHtml(g, 'big')}</div>` : ''}
         <ol class="guide-steps">${g.how.map(s => `<li>${esc(s)}</li>`).join('')}</ol>
         <p class="muted guide-muscles"><b>Trabaja:</b> ${esc(g.muscles)}</p>
       ` : `
         <p class="muted">No reconocí este ejercicio. Elige abajo el que más se parezca para ver la animación.</p>
       `}
       ${technicalName(ex) ? `<p class="muted guide-tech">Nombre en tu catálogo: ${esc(ex.name)}</p>` : ''}

       <details class="guide-edit">
         <summary>Cambiar nombre corto o ilustración</summary>
         <div class="form">
           <label class="muted">Cómo quieres verlo (versión corta)</label>
           <input id="guideAlias" class="input" maxlength="40" placeholder="${esc(g ? g.name : displayName(ex))}" value="${esc(alias)}">
           <label class="muted">Ilustración</label>
           <select id="guidePick" class="input">
             <option value="" ${!chosen ? 'selected' : ''}>Automática${g && !chosen ? ' (' + esc(g.name) + ')' : ''}</option>
             <option value="none" ${chosen === 'none' ? 'selected' : ''}>Sin ilustración</option>
             ${options.map(o => `<option value="${o.key}" ${chosen === o.key ? 'selected' : ''}>${esc(o.name)}</option>`).join('')}
           </select>
           <button class="primary" id="guideSave" type="button">Guardar</button>
         </div>
       </details>
       <p class="guide-credit">Ilustraciones: Free Exercise DB (dominio público).</p>
     </div>`,
    () => {
      $('#guideSave').onclick = async () => {
        const a = $('#guideAlias').value.trim();
        const p = $('#guidePick').value;
        if (a) aliasMap()[ex.id] = a; else delete aliasMap()[ex.id];
        if (p) guideMap()[ex.id] = p; else delete guideMap()[ex.id];
        saveLocalSettings();
        await saveSettings();
        closeModal();
        if (onChange) onChange();
      };
    }
  );
}
