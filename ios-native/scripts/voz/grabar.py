# Graba los pedazos de lista.json con una voz de Supertonic 3 y revisa cada uno: otro
# programa (Whisper) lo escucha y, si no entiende lo mismo, se graba de nuevo.
#   python3 grabar.py <voz: 2 mujer, 5 hombre> <lista.json> <carpeta> <carpeta de modelos> [parte/partes]
# Modelos: k2-fsa/sherpa-onnx, releases tts-models (supertonic-3) y asr-models (whisper-small).
import difflib, json, os, re, sys, unicodedata
import numpy as np, sherpa_onnx as so, soundfile as sf
sid, lista, out, M = int(sys.argv[1]), json.load(open(sys.argv[2])), sys.argv[3], sys.argv[4]
part, parts = map(int, (sys.argv[5] if len(sys.argv) > 5 else '0/1').split('/'))
p = M + '/st3/'
tts = so.OfflineTts(so.OfflineTtsConfig(model=so.OfflineTtsModelConfig(num_threads=1, supertonic=so.OfflineTtsSupertonicModelConfig(
    duration_predictor=p + 'duration_predictor.int8.onnx', text_encoder=p + 'text_encoder.int8.onnx', vector_estimator=p + 'vector_estimator.int8.onnx',
    vocoder=p + 'vocoder.int8.onnx', tts_json=p + 'tts.json', unicode_indexer=p + 'unicode_indexer.bin', voice_style=p + 'voice.bin'))))
w = M + '/wh/small-'
asr = so.OfflineRecognizer.from_whisper(encoder=w + 'encoder.int8.onnx', decoder=w + 'decoder.int8.onnx', tokens=w + 'tokens.txt', language='es', task='transcribe', num_threads=1)
KEEP = {'face', 'glute'}
def seseo(t):    # la c y la z como s, como se habla acá
    def f(m):
        x = m.group(0)
        if x.lower() in KEEP: return x
        x = re.sub(r'c(?=[eiéí])', 's', x); x = re.sub(r'C(?=[eiéí])', 'S', x)
        return x.replace('z', 's').replace('Z', 'S')
    return re.sub(r'\w+', f, t)
U = 'cero uno dos tres cuatro cinco seis siete ocho nueve diez once doce trece catorce quince dieciseis diecisiete dieciocho diecinueve veinte veintiuno veintidos veintitres veinticuatro veinticinco veintiseis veintisiete veintiocho veintinueve'.split()
D = '- - - treinta cuarenta cincuenta sesenta setenta ochenta noventa'.split()
C = '- ciento doscientos trescientos cuatrocientos quinientos seiscientos setecientos ochocientos novecientos'.split()
def es(n):
    if n < 30: return U[n]
    if n < 100: return D[n // 10] + (' y ' + U[n % 10] if n % 10 else '')
    if n == 100: return 'cien'
    return C[n // 100] + (' ' + es(n % 100) if n % 100 else '') if n < 1000 else str(n)
def plain(t):    # para comparar por cómo suena, no por cómo se escribe
    t = re.sub(r'(\d)[.,](\d)', r'\1 coma \2', t.lower()); t = re.sub(r'\d+', lambda m: ' ' + es(int(m.group(0))) + ' ', t)
    t = ''.join(c for c in unicodedata.normalize('NFD', t.replace('ñ', 'ni')) if unicodedata.category(c) != 'Mn')
    t = re.sub(r'[^a-z ]', ' ', t)
    for a, b in (('ch', '#'), ('h', ''), ('#', 'ch'), ('ce', 'se'), ('ci', 'si'), ('z', 's'), ('v', 'b'), ('ll', 'y'), ('qu', 'k'), ('k', 'c'), ('x', 's'), ('un ', 'uno '), ('ss', 's')): t = t.replace(a, b)
    return ''.join(t.split())
def trim(a, sr, pad=.05):
    n = int(sr * .01); e = np.convolve(np.abs(a), np.ones(n) / n, 'same'); i = np.where(e > .018 * np.abs(a).max())[0]
    a = a[max(0, i[0] - int(sr * pad)):min(len(a), i[-1] + int(sr * pad))].copy(); k = int(sr * .008)
    a[:k] *= np.linspace(0, 1, k); a[-k:] *= np.linspace(1, 0, k)
    return a
def hear(a, sr):
    s = asr.create_stream(); s.accept_waveform(sr, np.concatenate([np.zeros(int(sr * .3), 'f4'), a.astype('f4'), np.zeros(int(sr * .5), 'f4')])); asr.decode_stream(s); return s.result.text.strip()
os.makedirs(out, exist_ok=True); log = open(f'{out}/log-{part}.jsonl', 'a')
for i, c in enumerate(lista):
    f = f'{out}/{i:04d}.wav'
    if i % parts != part or os.path.exists(f): continue
    best = None; wants = [plain(c['say']), plain(c.get('voz', c['say']))]
    for n in range(5):
        g = so.GenerationConfig(); g.sid = sid; g.speed = 1.0; g.num_steps = 12; g.extra = {'lang': 'es'}
        r = tts.generate(seseo(c.get('voz', c['say'])), g); a = trim(np.array(r.samples), r.sample_rate); t = hear(a, r.sample_rate)
        q = max(difflib.SequenceMatcher(None, x, plain(t)).ratio() for x in wants)
        if best is None or q > best[0]: best = (q, t, a, r.sample_rate, n)
        if q >= (.97 if c['kind'] != 'ejercicio' else .9): break
    sf.write(f, best[2], best[3], subtype='PCM_16')
    log.write(json.dumps({'i': i, 'key': c['key'], 'q': round(best[0], 2), 'heard': best[1], 'tries': best[4] + 1, 's': round(len(best[2]) / best[3], 2)}, ensure_ascii=False) + '\n'); log.flush()
