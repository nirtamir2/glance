#!/bin/bash
set -euo pipefail
app=build/Glance.app/Contents/MacOS/Glance
mkdir -p build
say -v Samantha --file-format=WAVE --data-format=LEI16@16000 -o build/en.wav "I said fifteen percent, not fifty percent."
"$app" --smoke build/en.wav 0 | tee build/en.txt
grep -q '15' build/en.txt
grep -q 'אמרתי' build/en.txt
# At this speed the recognizer can commit both final sentences in one event.
say -v Samantha -r 290 --file-format=WAVE --data-format=LEI16@16000 -o build/fast.wav \
  "Please write down the address before you leave because the meeting has moved to the office near the train station. We need to bring the tickets and make sure everyone arrives by seven. If you have any questions just call me on the way and I will meet you outside. Thank you for your help."
"$app" --smoke build/fast.wav 0 | tee build/fast.txt
grep -qi '^en.*thank you' build/fast.txt
grep -q '^translation.*תודה' build/fast.txt
if say -v '?' | grep '^Carmit ' >/dev/null; then
  say -v Carmit --file-format=WAVE --data-format=LEI16@16000 -o build/he.wav "אנחנו יכולים לשלוח את זה ביום שישי, אם הלקוח יאשר."
  "$app" --smoke build/he.wav 1 | tee build/he.txt
  grep -q 'שישי' build/he.txt
  python3 - <<'PY'
import wave
with wave.open("build/both.wav","wb") as out:
    out.setparams((1,2,16000,0,"NONE","not compressed"))
    for name in ("en","he"):
        with wave.open("build/"+name+".wav","rb") as source:
            out.writeframes(source.readframes(source.getnframes()))
        out.writeframes(bytes(32000))
PY
  "$app" --smoke build/both.wav 2 | tee build/auto.txt
  grep -q '^en' build/auto.txt
  grep -q '^he' build/auto.txt
fi
