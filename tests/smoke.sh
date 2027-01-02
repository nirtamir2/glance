#!/bin/bash
set -euo pipefail
app=${1:-build/Glance.app/Contents/MacOS/Glance}
mkdir -p build
export GLANCE_MODEL_DIR="${GLANCE_MODEL_DIR:-$PWD/build/test-models}"
"$app" --download auto he
"$app" --download es en
afconvert -f WAVE -d LEI16@16000 -c 1 site/demo.mp3 build/spanish.wav
"$app" --smoke build/spanish.wav es en | tee build/spanish.txt
grep -qi '^es.*jueves' build/spanish.txt
grep -qi '^translation.*Thursday' build/spanish.txt
say -v Samantha --file-format=WAVE --data-format=LEI16@16000 -o build/en.wav "I said fifteen percent, not fifty percent."
"$app" --smoke build/en.wav en he | tee build/en.txt
grep -q '15' build/en.txt
grep -q 'אמרתי' build/en.txt
# Argument-domain preferences apply only to this process. Both the
# transcript and the translation must see the corrected phrase.
"$app" --smoke build/en.wav en he -SpeechCorrections 'I said = You said' | tee build/corrected.txt
grep -qi '^en.*You said 15' build/corrected.txt
grep -q '^translation.*אמרת ' build/corrected.txt
# Speech starts just before the 12-second fallback. Counting the initial
# silence as a stall used to split "I said" in the middle of the first word.
python3 - <<'PY'
import wave
with wave.open("build/en.wav","rb") as source, wave.open("build/quiet.wav","wb") as out:
    out.setparams(source.getparams())
    out.writeframes(bytes(2 * (12 * 16000 - 4000)))
    out.writeframes(source.readframes(source.getnframes()))
PY
"$app" --smoke build/quiet.wav en he | tee build/quiet.txt
grep -qi '^en.*I said 15' build/quiet.txt
# At this speed the recognizer can commit both final sentences in one event.
say -v Samantha -r 290 --file-format=WAVE --data-format=LEI16@16000 -o build/fast.wav \
  "Please write down the address before you leave because the meeting has moved to the office near the train station. We need to bring the tickets and make sure everyone arrives by seven. If you have any questions just call me on the way and I will meet you outside. Thank you for your help."
"$app" --smoke build/fast.wav en he | tee build/fast.txt
grep -qi '^en.*thank you' build/fast.txt
grep -q '^translation.*תודה' build/fast.txt
# Both sides of a call: them on the left, you on the right. You start before
# they finish, and their voice leaks into your microphone a little later.
say -v Samantha --file-format=WAVE --data-format=LEI16@16000 -o build/them.wav "Thanks for joining. We need a little more time for the design. Can we move the meeting to Thursday?"
say -v Samantha -r 190 --file-format=WAVE --data-format=LEI16@16000 -o build/me.wav "Yes, that is good for me. What time should I come?"
say -v Samantha --file-format=WAVE --data-format=LEI16@16000 -o build/them2.wav "Three in the afternoon. Please invite Maya as well."
python3 - <<'PY'
import array, wave
def read(name):
    with wave.open("build/"+name+".wav","rb") as f: return array.array("h",f.readframes(f.getnframes()))
them, me, again = read("them"), read("me"), read("them2")
start = len(them)-8000
back = start+len(me)+8000
n = back+len(again)+24000
left, right = [0]*n, [0]*n
for i, x in enumerate(them): left[i] = x
for i, x in enumerate(again): left[back+i] = x
for i, x in enumerate(me): right[start+i] = x
for i in range(1600,n): right[i] += left[i-1600]//6
out = array.array("h")
for x, y in zip(left,right):
    out.append(x)
    out.append(max(-32768,min(32767,y)))
with wave.open("build/call.wav","wb") as f:
    f.setparams((2,2,16000,0,"NONE","not compressed"))
    f.writeframes(out.tobytes())
PY
"$app" --smoke build/call.wav en | tee build/call.txt
awk '/Them: .*Thursday/ { asked=1 }
     /Me: .*[Ww]hat time/ { answered=1 }
     /Them: .*Maya/ { ended=1 }
     /Me: .*(design|Maya|afternoon)/ { echoed=1 }
     END { exit !(asked && answered && ended && !echoed) }' build/call.txt
if say -v '?' | grep '^Carmit ' >/dev/null; then
  say -v Carmit --file-format=WAVE --data-format=LEI16@16000 -o build/he.wav "אנחנו יכולים לשלוח את זה ביום שישי, אם הלקוח יאשר."
  "$app" --smoke build/he.wav he | tee build/he.txt
  grep -q 'שישי' build/he.txt
  # Continuous Hebrew used to grow an English decoder without a single
  # commit. Resume on the first English words, even without a quiet gap.
  say -v Carmit --file-format=WAVE --data-format=LEI16@16000 -o build/other.wav \
    "שלום לכולם. היום נדבר על התוכנית החדשה של החברה. אנחנו צריכים לסיים את הפרויקט עד סוף החודש, ולכן חשוב שכולם יעדכנו את המשימות שלהם. אחרי ההפסקה נעבור על השאלות שלכם ונחליט מה הצעדים הבאים."
  python3 - <<'PY'
import wave
with wave.open("build/resume.wav","wb") as out:
    out.setparams((1,2,16000,0,"NONE","not compressed"))
    for name in ("other","other","en"):
        with wave.open("build/"+name+".wav","rb") as source:
            out.writeframes(source.readframes(source.getnframes()))
with wave.open("build/both.wav","wb") as out:
    out.setparams((1,2,16000,0,"NONE","not compressed"))
    for name in ("en","he","en"):
        with wave.open("build/"+name+".wav","rb") as source:
            out.writeframes(source.readframes(source.getnframes()))
        out.writeframes(bytes(32000))
PY
  "$app" --smoke build/resume.wav en he | tee build/resume.txt
  grep -qi '^en.*I said 15' build/resume.txt
  grep -qi '^en.*50' build/resume.txt
  test "$(grep -ci '^en.*I said' build/resume.txt)" -eq 1
  if grep -q '^he' build/resume.txt; then exit 1; fi
  "$app" --smoke build/both.wav auto he | tee build/auto.txt
  awk -F '\t' '$1=="en" && !stage { stage=1 }
               $1=="he" && stage==1 { stage=2 }
               $1=="en" && stage==2 { stage=3 }
               END { exit stage!=3 }' build/auto.txt
  # Any set of languages works, not only English and Hebrew.
  "$app" --download en,he,es
  python3 - <<'PY'
import wave
with wave.open("build/three.wav","wb") as out:
    out.setparams((1,2,16000,0,"NONE","not compressed"))
    for name in ("en","spanish","he"):
        with wave.open("build/"+name+".wav","rb") as source:
            out.writeframes(source.readframes(source.getnframes()))
        out.writeframes(bytes(32000))
PY
  "$app" --smoke build/three.wav en,he,es | tee build/three.txt
  awk -F '\t' '$1=="en" && /15/ { stage=1 }
               $1=="es" && /jueves/ && stage==1 { stage=2 }
               $1=="he" && /שישי/ && stage==2 { stage=3 }
               END { exit stage!=3 }' build/three.txt
  # A switch to Hebrew in the middle of a turn, without a pause to split it.
  python3 - <<'PY'
import wave
with wave.open("build/switch.wav","wb") as out:
    out.setparams((1,2,16000,0,"NONE","not compressed"))
    for name in ("fast","other"):
        with wave.open("build/"+name+".wav","rb") as source:
            out.writeframes(source.readframes(source.getnframes()))
PY
  "$app" --smoke build/switch.wav auto | tee build/switch.txt
  grep -qi '^en.*thank you' build/switch.txt
  grep -q '^he.*ההפסקה' build/switch.txt
fi
