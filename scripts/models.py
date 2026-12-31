"""Download the fixed model snapshots. The packaged app never needs a network."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import gzip, hashlib, shutil, subprocess

root = Path('.deps/models')
tiny = 'TelegramMessenger/TinyASR/resolve/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models'
opus = 'manancode/opus-mt-en-he-ctranslate2-android/resolve/1faa63b92ac9daffeef092500695c160d6b37cc6'
files = {s: tiny + '/' + s + '.gz' for s in ['en-ru-uk.tzf','he.tzf','tinylid.bin','silero_vad.onnx']}
files.update({'opus/' + s: opus + '/' + s for s in ['model.bin','config.json','shared_vocabulary.json','source.spm','target.spm']})
hashes = {name: sha for sha,name in (line.split() for line in Path('scripts/models.sha256').read_text().splitlines())}

def check(path, key):
    return path.exists() and hashlib.sha256(path.read_bytes()).hexdigest() == hashes[key]

def download(key):
    path = root / key
    path.parent.mkdir(parents=True, exist_ok=True)
    if check(path,key): return
    tmp = path.with_suffix('.part')
    subprocess.run(['curl','--retry','3','-fsSL','https://huggingface.co/'+files[key],'-o',tmp],check=True)
    if files[key].endswith('.gz'):
        with gzip.open(tmp) as src, path.with_suffix('.raw').open('wb') as target:
            shutil.copyfileobj(src,target)
        path.with_suffix('.raw').replace(tmp)
    if not check(tmp,key): raise ValueError('Checksum mismatch: '+key)
    tmp.replace(path)
with ThreadPoolExecutor(4) as pool:
    list(pool.map(download, files))
