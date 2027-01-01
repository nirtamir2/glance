"""Stage only the on-device English and Hebrew packs and synthetic test speech."""
from pathlib import Path
import hashlib
import gzip
import json
import shutil
import subprocess
import wave

root = Path("build/mobile/Models")
root.mkdir(exist_ok=True, parents=True)
lang = json.loads(Path("assets/languages.json").read_text())
base = "https://huggingface.co/"
tiny = base + "TelegramMessenger/TinyASR/resolve/" + lang["asr"] + "/models/"
opus = base + "manancode/opus-mt-en-he-ctranslate2-android/resolve/" + lang["models"]["en-he"] + "/"


def matches(p, digest):
    return p.is_file() and hashlib.sha256(p.read_bytes()).hexdigest() == digest


for row in Path("mobile/models.sha256").read_text().splitlines():
    digest, name = row.split()
    dest = root / name
    if matches(dest, digest):
        continue
    dest.parent.mkdir(exist_ok=True)
    cache = Path(".deps/models") / name
    if matches(cache, digest):
        shutil.copyfile(cache, dest)
        continue
    compressed = not name.startswith("opus/")
    url = tiny + name + ".gz" if compressed else opus + dest.name
    tmp = dest.with_suffix(".part")
    subprocess.run(["curl", "-fLsS", "--retry", "3", url, "-o", tmp], check=True)
    if compressed:
        with gzip.open(tmp) as source, dest.open("wb") as f:
            shutil.copyfileobj(source, f)
        tmp.unlink()
    else:
        tmp.replace(dest)
    if not matches(dest, digest):
        raise ValueError("Model checksum mismatch for " + name)

# Synthesize locally. No recording or speech file is checked into the repository.
for code, voice, phrases in [
    ("en", "Samantha", [
        "Can we meet at the train station tomorrow?",
        "The first train leaves at ten thirty.",
        "I'll bring the tickets and two cups of coffee.",
        "See you on the platform."]),
    ("he", "Carmit", [
        "אפשר להיפגש מחר בתחנת הרכבת?",
        "הרכבת הראשונה יוצאת בעשר וחצי.",
        "אני אביא את הכרטיסים ושתי כוסות קפה.",
        "נתראה על הרציף."])
]:
    dest = root / (code + ".pcm")
    if dest.exists() and dest.stat().st_mtime > Path(__file__).stat().st_mtime:
        continue
    tmp = root.parent / (code + ".wav")
    with dest.with_suffix(".part").open("wb") as out:
        for phrase in phrases:
            subprocess.run(["say", "-v", voice, "--file-format=WAVE", "--data-format=LEI16@16000",
                            "-o", tmp, phrase], check=True)
            with wave.open(str(tmp)) as f:
                assert (f.getframerate(), f.getsampwidth(), f.getnchannels()) == (16000, 2, 1)
                out.write(f.readframes(f.getnframes()))
                out.write(bytes(32000))
    tmp.unlink()
    dest.with_suffix(".part").replace(dest)
