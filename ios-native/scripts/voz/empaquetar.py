# Junta lo grabado en los dos archivos que usan las apps: todos los MP3 uno detrás del otro
# y el índice {clave: [desde, largo]}. Cada pedazo queda con el mismo volumen.
#   python3 empaquetar.py <lista.json> <carpeta de wav> <assets/voz/mujer-1>
import json, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
import numpy as np, soundfile as sf
lista, src, out = json.load(open(sys.argv[1])), sys.argv[2], sys.argv[3]
def one(i):
    a, sr = sf.read(f'{src}/{i:04d}.wav'); n = int(sr * .02)
    e = np.sqrt(np.array([(a[j:j + n] ** 2).mean() for j in range(0, len(a) - n, n)])); loud = e[e > e.max() * .15]
    a = a * (10 ** (-18 / 20) / np.sqrt((loud ** 2).mean())); top = np.abs(a).max()
    if top > .89: a = np.where(np.abs(a) > .6, np.sign(a) * (.6 + .29 * np.tanh((np.abs(a) - .6) / .29)), a)   # picos, suave
    return subprocess.run(['ffmpeg', '-loglevel', 'error', '-f', 'f32le', '-ar', str(sr), '-ac', '1', '-i', '-', '-ar', '24000', '-c:a', 'libmp3lame', '-b:a', '40k',
                           '-id3v2_version', '0', '-write_id3v1', '0', '-map_metadata', '-1', '-f', 'mp3', '-'], input=a.astype('<f4').tobytes(), stdout=subprocess.PIPE, check=True).stdout
with ThreadPoolExecutor(4) as ex: parts = list(ex.map(one, range(len(lista))))
index, at = {}, 0
with open(out + '.bin', 'wb') as f:
    for c, b in zip(lista, parts): index[c['key']] = [at, len(b)]; f.write(b); at += len(b)
json.dump(index, open(out + '.json', 'w'), ensure_ascii=False, separators=(',', ':'))
print(out, len(parts), 'pedazos', round(at / 1e6, 2), 'MB')
