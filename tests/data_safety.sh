#!/usr/bin/env bash
# The user's files, tracks and keys survive errors, doubts and dry runs, and
# unfinished work is never called a success. Offline: curl, trans and ffsubsync are
# stand-ins, HOME is temporary.
#
# Usage: tests/data_safety.sh   (SUBTOOL=<path> tests another copy of the script)
# Prints one PASS or FAIL line per check, exits 1 when one failed.
set -uo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SUBTOOL="${SUBTOOL:-$PROJECT_DIR/subtool.sh}"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_CONFIG_HOME="$T/config" XDG_CACHE_HOME="$T/cache"
unset ZAI_API_KEY OPENAI_API_KEY OPENAI_WHISPER_API_KEY ANTHROPIC_API_KEY MISTRAL_API_KEY GEMINI_API_KEY
BIN="$T/bin"; W="$T/work"
mkdir -p "$HOME" "$BIN" "$W"
FAILED=0

check() {
    local desc="$1"; shift
    if "$@"; then echo "PASS $desc"; else echo "FAIL $desc"; FAILED=1; fi
}
not() { ! "$@"; }
has() { grep -qE -- "$2" <<< "$1"; }

# ── Stand-ins ──
# curl: the first "<part of the arguments>|<status>|<body file>" rule that matches.
# Logs its arguments, and apart what it reads on standard input.
cat > "$BIN/curl" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKE_DIR/args"
out="" prev="" keep_body=false
for a in "$@"; do
    [[ "$prev" == "-o" ]] && out="$a"
    [[ "$prev" == "-K" && "$a" == "-" ]] && cat >> "$FAKE_DIR/stdin"
    [[ "$a" == "--fail-with-body" ]] && keep_body=true
    prev="$a"
done
while IFS='|' read -r part status body; do
    [[ "$*" == *"$part"* ]] || continue
    if [[ "$status" -ge 400 ]]; then
        $keep_body && [[ -n "$body" ]] && cat "$body"
        echo "curl: (22) The requested URL returned error: $status" >&2
        exit 22
    fi
    [[ "$status" == "000" ]] && break
    if [[ -n "$out" ]]; then cat "$body" > "$out"; else cat "$body"; fi
    exit 0
done < "$FAKE_DIR/rules"
echo "curl: (6) Could not resolve host" >&2
exit 6
FAKE
cat > "$BIN/trans" <<'FAKE'
#!/usr/bin/env bash
[[ -n "${FAKE_TRANS_FAIL:-}" ]] && exit 1
file="" prev=""
for a in "$@"; do [[ "$prev" == "-i" ]] && file="$a"; prev="$a"; done
[[ -n "$file" ]] && sed 's/^/T:/' "$file"
exit 0
FAKE
printf '#!/usr/bin/env bash\nexit 1\n' > "$BIN/ffsubsync"
printf '#!/usr/bin/env bash\nexit 0\n' > "$BIN/sleep"
chmod +x "$BIN"/*
export FAKE_DIR="$T/fake"; mkdir -p "$FAKE_DIR"
rules() { : > "$FAKE_DIR/args"; : > "$FAKE_DIR/stdin"; printf '%s\n' "$@" > "$FAKE_DIR/rules"; }

# run <args...>: sets RC, OUT (stdout) and ERR (stderr, without colors)
run() {
    RC=0
    OUT=$(cd "$W" && PATH="$BIN:$PATH" "$SUBTOOL" "$@" 2>"$T/err" </dev/null) || RC=$?
    ERR=$(sed $'s/\x1b\\[[0-9;]*m//g' "$T/err")
}
# Every file under the work folder with its content, to compare before and after
state() { (cd "$W" && find . -type f -print | sort | while IFS= read -r f; do cksum "$f"; done; find . -type d | sort); }

srt() { printf '1\n%s --> %s\n%s\n\n2\n00:00:04,000 --> 00:00:05,000\n%s again\n\n' "$1" "$2" "$3" "$3"; }
srt 00:00:01,000 00:00:03,000 Bonjour > "$T/fr.srt"
srt 00:00:01,000 00:00:03,000 Hallo > "$T/de.srt"
srt 00:00:01,000 00:00:03,000 Hello > "$T/en.srt"
printf '[]\n' > "$T/none.json"
printf '%s\n' '[{"SubDownloadLink":"https://fake.invalid/one.gz","SubFileName":"one.srt","LanguageName":"X","SubDownloadsCnt":"1","SubRating":"1"}]' > "$T/one.json"
gzip -c "$T/en.srt" > "$T/one.gz"
FOUND=("rest.opensubtitles.org|200|$T/one.json" "fake.invalid/one.gz|200|$T/one.gz")
NOTHING="rest.opensubtitles.org|200|$T/none.json"

ffmpeg -v error -f lavfi -i color=black:s=64x64:d=6 -c:v libx264 -preset ultrafast "$T/plain.mkv" -y </dev/null
ffmpeg -v error -i "$T/plain.mkv" -i "$T/en.srt" -map 0 -map 1 -c copy -c:s srt \
    -metadata:s:s:0 language=eng "$T/english.mkv" -y </dev/null
ffmpeg -v error -i "$T/plain.mkv" -i "$T/en.srt" -map 0 -map 1 -c copy -c:s mov_text \
    -metadata:s:s:0 language=eng "$T/english.mp4" -y </dev/null
langs() { ffprobe -v error -select_streams s -show_entries stream_tags=language -of csv=p=0 "$1" | tr '\n' ' '; }
titles() { ffprobe -v error -select_streams s -show_streams -of json "$1" | jq -r '.streams[].tags.handler_name' | sed 's/ \[.*//' | tr '\n' ' '; }
default_lang() {
    ffprobe -v error -select_streams s -show_streams -of json "$1" |
        jq -r '[.streams[] | select(.disposition.default == 1) | .tags.language] | join(" ")'
}
cue1() { ffmpeg -v error -i "$1" -map 0:s:0 -f srt - </dev/null | awk '/-->/ && !t { t = $1 " " $3 } END { print t }'; }

# ── auto: the user's files next to the video ──
rules "$NOTHING"
movie() { rm -rf "$W"; mkdir -p "$W"; cp "$T/plain.mkv" "$W/M.mkv"; cp "$T/fr.srt" "$W/M.fr.srt"; }
kept() { cmp -s "$W/M.$1.srt" "$2"; }

movie; cp "$T/de.srt" "$W/M.de.srt"; echo "my own mix" > "$W/M.mix.srt"; cp "$W/M.mix.srt" "$T/mix.srt"
run auto M.mkv -l fr --mix de --mix-translate --no-embed -p openai
check "mix, translation impossible: the German subtitle is kept" kept de "$T/de.srt"
check "mix, translation impossible: the mix is kept" kept mix "$T/mix.srt"
check "mix, translation impossible: the run fails and says why" eval '[ "$RC" -eq 1 ] && has "$ERR" "OPENAI_API_KEY|could not be made"'
run auto M.mkv -l fr --mix de --mix-translate --no-embed
check "mix-translate: the German subtitle is kept" kept de "$T/de.srt"
check "mix-translate: the mix is kept, the new one has another name" eval 'kept mix "$T/mix.srt" && grep -q "T:Bonjour" "$W/M.mix-2.srt"'
rm -f "$W"/M.*-2.srt
run auto M.mkv -l fr --mix de --no-embed
check "mix: the mix is kept, the new one has another name" eval '[ "$RC" -eq 0 ] && kept mix "$T/mix.srt" && grep -q "<i>Hallo</i>" "$W/M.mix-2.srt"'
run auto M.mkv -l fr --mix de --no-embed
check "mix again: the same mix is not written twice" eval '[ "$RC" -eq 0 ] && [ ! -e "$W/M.mix-3.srt" ]'
rm -f "$W/M.mix-2.srt"
run auto M.mkv -l fr --mix de
check "mix, embedded: only the user's files are left" [ "$RC:$(cd "$W" && ls | tr '\n' ' ')" = "0:M.de.srt M.fr.srt M.mix.srt M.mkv " ]
check "mix, embedded: they are untouched" eval 'kept mix "$T/mix.srt" && kept de "$T/de.srt" && kept fr "$T/fr.srt"'
check "mix, embedded: the video has the new one" [ "$(langs "$W/M.mkv")" = "fre ger mul " ]

movie; rm "$W/M.fr.srt"; cp "$T/de.srt" "$W/M.de.srt"; cp "$T/mix.srt" "$W/M.mix.srt"
run auto M.mkv -l fr --mix --no-embed --no-transcribe
check "mix of a translation: the mix is kept, the new one has another name" eval 'kept mix "$T/mix.srt" && [ -s "$W/M.mix-2.srt" ]'

movie
run auto M.mkv -l fr --mix de --no-embed --skip-steps sync -p openai
check "mix that can't be made: the run fails" [ "$RC" -eq 1 ]

movie; rm "$W/M.fr.srt"; echo "mine" > "$W/M.pt-br.srt"; cp "$W/M.pt-br.srt" "$T/ptbr.srt"
rules "sublanguageid-pt-br|200|$T/one.json" "$NOTHING" "fake.invalid/one.gz|200|$T/one.gz"
run auto M.mkv -l fr --fallback-langs pt-br --no-embed --no-transcribe
check "fallback download: a subtitle of the same name is kept" kept pt-br "$T/ptbr.srt"

movie; rm "$W/M.fr.srt"; echo "corrected by hand" > "$W/M.fr.synced.srt"; cp "$W/M.fr.synced.srt" "$T/synced.srt"
rules "${FOUND[@]}"
run auto M.mkv -l fr --no-embed
check "sync: the output of autosync next to the video is kept" kept fr.synced "$T/synced.srt"

# whisper stand-in: what it hears is English
cat > "$BIN/whisper" <<FAKE
#!/usr/bin/env bash
while [[ \$# -gt 0 ]]; do [[ "\$1" == "--output_dir" ]] && dir="\$2"; [[ -f "\$1" ]] && audio="\$1"; shift; done
printf '1\n00:00:01,000 --> 00:00:02,000\nwhat would you think about this and that\n\n' > "\$dir/\$(basename "\${audio%.*}").srt"
FAKE
chmod +x "$BIN/whisper"
rm -rf "$W"; mkdir -p "$W"; rules "$NOTHING"
ffmpeg -v error -i "$T/plain.mkv" -f lavfi -i anullsrc=r=16000:cl=mono -shortest -c:v copy -c:a aac "$W/M.mkv" -y </dev/null
cp "$T/en.srt" "$W/M.en.srt"
run auto M.mkv -l fr --force-transcribe --no-embed
check "transcription: the subtitle that was there is kept" kept en "$T/en.srt"
check "transcription: and the transcript is translated" grep -q "T:what would" "$W/M.fr.srt"
rm -f "$BIN/whisper"; rules "$NOTHING"

# ── auto: a working copy that can't be made ──
printf '#!/usr/bin/env bash\nexit 1\n' > "$BIN/cp"; chmod +x "$BIN/cp"
movie; before=$(state)
run auto M.mkv -l fr --skip-steps sync --sync-shift 2000
check "no working copy: nothing changes, and the run fails" eval '[ "$RC" -eq 1 ] && [ "$before" = "$(state)" ]'
rm "$BIN/cp"; cp "$T/de.srt" "$W/M.de.srt"
printf '#!/usr/bin/env bash\n[[ "$1" == *.de.srt ]] && exit 1\nexec /bin/cp "$@"\n' > "$BIN/cp"; chmod +x "$BIN/cp"
run auto M.mkv -l fr --mix de --no-embed --skip-steps sync --sync-shift 2000
check "no working copy of the mix source: it doesn't change, and the run fails" eval '[ "$RC" -eq 1 ] && kept de "$T/de.srt"'
rm "$BIN/cp"

# ── The video is replaced once everything worked, or not at all ──
# (a .mov keeps no French language code, whatever the track: only count them)
for ext in MP4 M4V MOV mp4; do
    rm -rf "$W"; mkdir -p "$W"; cp "$T/english.mp4" "$W/U.$ext"; cp "$T/fr.srt" "$W/U.fr.srt"
    run auto "U.$ext" -l fr --strip-existing --skip-steps sync
    check "strip-existing .$ext: the new track replaces the old one" [ "$RC:$(titles "$W/U.$ext")" = "0:French " ]
    run embed "U.$ext" --sub U.fr.srt -l fr
    check "embed .$ext: works" [ "$RC:$(ffprobe -v error -select_streams s -show_entries stream=index -of csv=p=0 "$W/U.subbed.$ext" | grep -c .)" = "0:2" ]
done
# An ffmpeg that can remove tracks, but not add one
FFMPEG=$(command -v ffmpeg)
printf '#!/usr/bin/env bash\n[[ "$*" == *handler_name* ]] && exit 1\nexec "%s" "$@"\n' "$FFMPEG" > "$BIN/ffmpeg"; chmod +x "$BIN/ffmpeg"
rm -rf "$W"; mkdir -p "$W"; cp "$T/english.mkv" "$W/V.mkv"; cp "$T/fr.srt" "$W/V.fr.srt"; before=$(state)
run auto V.mkv -l fr --strip-existing --skip-steps sync
check "strip-existing, embed fails: the video keeps its tracks" eval '[ "$RC" -eq 1 ] && [ "$before" = "$(state)" ]'
# The mix fails to embed after the target did: the files are all that is left of it
printf '#!/usr/bin/env bash\n[[ "$*" == *language=mul* ]] && exit 1\nexec "%s" "$@"\n' "$FFMPEG" > "$BIN/ffmpeg"; chmod +x "$BIN/ffmpeg"
movie; cp "$T/de.srt" "$W/M.de.srt"
run auto M.mkv -l fr --mix de
check "mix not embedded: the run fails and the mix is kept" eval '[ "$RC" -eq 1 ] && [ -s "$W/M.mix.srt" ]'
rm "$BIN/ffmpeg"

# ── A command that fails keeps the output of the one that worked ──
rm -rf "$W"; mkdir -p "$W"; echo "no cue" > "$W/bad.srt"; echo "not a video" > "$W/bad.mkv"
for name in bad.fixed.srt bad.synced.srt bad.subbed.mkv; do echo "good work" > "$W/$name"; done
before=$(state)
run fix bad.srt; check "fix that fails: the earlier output is kept" eval '[ "$RC" -eq 1 ] && [ "$before" = "$(state)" ]'
run sync bad.srt --shift 500; check "sync that fails: the earlier output is kept" eval '[ "$RC" -eq 1 ] && [ "$before" = "$(state)" ]'
run embed bad.mkv --sub "$T/fr.srt"; check "embed that fails: the earlier output is kept" eval '[ "$RC" -eq 1 ] && [ "$before" = "$(state)" ]'
printf '#!/usr/bin/env bash\necho junk > "$5"; exit 1\n' > "$BIN/ffsubsync"
run autosync bad.srt --ref "$T/fr.srt"; check "autosync that fails: the earlier output is kept" eval '[ "$RC" -eq 1 ] && [ "$before" = "$(state)" ]'
printf '#!/usr/bin/env bash\nexit 1\n' > "$BIN/ffsubsync"
cp "$T/fr.srt" "$W/M.mix.srt"; before=$(state)
run mix M.mix.srt --mix-with "$T/de.srt"
check "mix: never writes over one of its two sources" eval '[ "$RC" -eq 1 ] && [ "$before" = "$(state)" ]'

# ── --dry-run: the disk is the same after ──
rm -rf "$W"; mkdir -p "$W/videos"
cp "$T/english.mkv" "$W/M.mkv"; cp "$T/fr.srt" "$W/M.fr.srt"; cp "$T/de.srt" "$W/M.de.srt"
cp "$T/plain.mkv" "$W/videos/A.mkv"; echo "fr:A.mkv" > "$W/videos/.subtool_batch_state"
echo "mine" > "$W/one.srt.en.srt"
rules "${FOUND[@]}" "example.invalid|200|$T/en.srt"
dry() {
    local before; before=$(state)
    run "$@" --dry-run
    check "dry run: $1 ${*:2:3}: writes nothing, succeeds" eval '[ "$RC" -eq 0 ] && [ "$before" = "$(state)" ]'
}
dry get -q Inception -l en --auto
check "dry run: get shows what was found" has "$ERR" "one.srt"
dry get --url https://example.invalid/a.srt -l fr
dry get -q "Dark S01E01-E02" -l en
check "dry run: get with a range names the files" has "$ERR" "Would write: .*S01E02.en.srt"
dry get -q "Dark S01" -l en --max-ep 2 -o new
dry search -q Inception -l en --auto
dry batch -q "Dark S01" -l en --max-ep 1
dry scan videos -l fr
dry auto videos -l fr
check "dry run: auto shows the files a real run would redo" has "$ERR" "Would download"
dry auto M.mkv -l fr --mix de --strip-existing
dry strip M.mkv
check "dry run: strip lists the tracks" has "$ERR" "eng"
dry strip M.mkv --keep-files
dry translate M.fr.srt -l en
dry clean M.fr.srt
dry sync M.fr.srt --shift 500
dry convert M.fr.srt --to vtt
dry merge M.fr.srt --merge-with M.de.srt
dry mix M.fr.srt --mix-with M.de.srt
dry mix M.fr.srt -l en
dry fix M.fr.srt
dry extract M.mkv
dry embed M.mkv --sub M.fr.srt -l fr
dry autosync M.fr.srt --ref M.de.srt
dry transcribe M.mkv
run config set DEFAULT_LANG de --dry-run; run config get DEFAULT_LANG
check "dry run: config set changes nothing" [ -z "$OUT" ]
rules "sublanguageid-eng|200|$T/one.json" "$NOTHING" "fake.invalid/one.gz|200|$T/one.gz"
dry get -q Inception -l fr --auto --force-translate
dry batch -q "Dark S01" -l fr --max-ep 2 --force-translate

# ── Keys: neither in the arguments, that any process can read, nor on the screen ──
rm -rf "$W"; mkdir -p "$W"; cp "$T/en.srt" "$W/k.srt"; KEY='dummy-MARKER"key\1'
printf '{"error":{"code":"invalid_api_key","type":"auth","message":"Incorrect API key: dummy-MARKER, asked by ANSWER-TEXT"}}' > "$T/refused.json"
printf '%s' '{"choices":[{"message":{"content":"1: a\n2: b"}}],"content":[{"text":"1: a\n2: b"}],"candidates":[{"content":{"parts":[{"text":"1: a\n2: b"}]}}]}' > "$T/answer.json"
for p in zai-codeplan:ZAI_API_KEY openai:OPENAI_API_KEY claude:ANTHROPIC_API_KEY mistral:MISTRAL_API_KEY gemini:GEMINI_API_KEY; do
    name="${p%%:*}"
    export "${p#*:}=$KEY"
    rules "https://|401|$T/refused.json"
    run translate k.srt -l fr --from en -p "$name"
    check "$name: a refused key is not shown, nor the answer" eval '[ "$RC" -eq 1 ] && not has "$ERR$OUT" "MARKER|ANSWER"'
    check "$name: the reason is" has "$ERR" "error: 401"
    check "$name: the key is not in the arguments of curl" not grep -q MARKER "$FAKE_DIR/args"
    rules "https://|200|$T/answer.json"
    run translate k.srt -l fr --from en -p "$name"
    check "$name: the key is sent, and the answer used" eval '[ "$RC" -eq 0 ] && grep -qF "dummy-MARKER\\\"key\\\\1" "$FAKE_DIR/stdin" && grep -q "^a$" "$W/k.fr.srt"'
    run check; check "$name: check doesn't show the key" not has "$OUT$ERR" "dumm|key.1"
    unset "${p#*:}"
done
check "a refused key: the error code is shown" eval 'OPENAI_API_KEY="$KEY"; export OPENAI_API_KEY; rules "https://|401|$T/refused.json"; run translate k.srt -l fr --from en -p openai; unset OPENAI_API_KEY; has "$ERR" "error code: invalid_api_key"'
ffmpeg -v error -f lavfi -i anullsrc=r=16000:cl=mono -t 1 "$W/a.wav" -y </dev/null
export OPENAI_WHISPER_API_KEY="$KEY"
rules "https://|401|$T/refused.json"
run transcribe a.wav --transcribe-provider openai-api
check "transcription: the key is neither shown nor in the arguments" eval '[ "$RC" -eq 1 ] && not has "$ERR$OUT" "MARKER|ANSWER" && not grep -q MARKER "$FAKE_DIR/args" && grep -q MARKER "$FAKE_DIR/stdin"'
unset OPENAI_WHISPER_API_KEY
printf '#!/usr/bin/env bash\necho "bad key $ANTHROPIC_API_KEY" >&2; exit 1\n' > "$BIN/claude"; chmod +x "$BIN/claude"
ANTHROPIC_API_KEY="$KEY" run translate k.srt -l fr --from en -p claude-code
check "claude-code: a key in its messages is hidden" eval 'has "$ERR" "bad key \*\*\*" && not has "$ERR" MARKER'
run config set OPENAI_API_KEY "$KEY"
# (a PATH without nano nor vim)
mkdir -p "$T/tools"
for tool in bash basename mkdir cat sed chmod rm pkill; do ln -s "$(command -v $tool)" "$T/tools/$tool"; done
RC=0; OUT=$(EDITOR="" PATH="$T/tools" "$SUBTOOL" config 2>&1 </dev/null) || RC=$?
check "config without an editor: the keys are hidden" eval '[ "$RC" -eq 0 ] && has "$OUT" "OPENAI_API_KEY=\"\*\*\*\"" && not has "$OUT" MARKER'
run config set OPENAI_API_KEY ""

# ── Seasons: a hole and an outage are failures, the end of the season isn't ──
rm -rf "$W"; mkdir -p "$W"
rules "episode-1/|200|$T/one.json" "episode-3/|200|$T/one.json" "$NOTHING" "fake.invalid/one.gz|200|$T/one.gz"
run batch -q "Gap S01" -l en --max-ep 3
check "batch: a missing episode in the middle fails, the next ones are downloaded" eval '[ "$RC" -eq 1 ] && has "$ERR" "Downloaded: 2 .*Failed: 1" && [ -s "$W/S01/Gap_S01E03.en.srt" ]'
run batch -q "Gap S01" -l en --max-ep 1
check "batch: a complete season succeeds" [ "$RC" -eq 0 ]
rules "episode-1/|200|$T/one.json" "sublanguageid-eng|000|" "$NOTHING" "fake.invalid/one.gz|200|$T/one.gz"
run batch -q "Out S01" -l fr --max-ep 2 --force-translate
check "batch: an outage in a fallback language is a failure" eval '[ "$RC" -eq 1 ] && has "$ERR" "S01E02: search failed" && not has "$ERR" "S01E02: nothing found"'
rules "sublanguageid-eng|000|" "$NOTHING"
run get -q "Out" -l fr --force-translate
check "get: an outage in a fallback language isn't \"no subtitles\"" eval '[ "$RC" -eq 1 ] && has "$ERR" "could not be reached" && not has "$ERR" "found in any language"'

# ── The default track is the language asked for ──
for ext in mkv mp4; do
    rm -rf "$W"; mkdir -p "$W"; ffmpeg -v error -i "$T/plain.mkv" -c copy "$W/Dual.$ext" -y </dev/null
    rules "${FOUND[@]}"
    run auto "Dual.$ext" -l en,fr --skip-steps sync
    check "default ($ext): the last language of the list" [ "$RC:$(default_lang "$W/Dual.$ext")" = "0:fre" ]
    before=$(state); run auto "Dual.$ext" -l en,fr --skip-steps sync
    check "default ($ext): the same command again changes nothing" [ "$before" = "$(state)" ]
    run auto "Dual.$ext" -l en --skip-steps sync
    check "default ($ext): another language asked for becomes the default" [ "$RC:$(default_lang "$W/Dual.$ext")" = "0:eng" ]
    before=$(state); run auto "Dual.$ext" -l en --skip-steps sync
    check "default ($ext): and then nothing changes" [ "$before" = "$(state)" ]
done

# ── A shift can be undone, even one that starts before 0 ──
for ext in mkv mp4; do
    rm -rf "$W"; mkdir -p "$W"; ffmpeg -v error -i "$T/plain.mkv" -c copy "$W/S.$ext" -y </dev/null
    rules "${FOUND[@]}"
    run auto "S.$ext" -l en --skip-steps sync --sync-shift -2000
    check "shift -2000 ($ext): the first cue starts at 0" [ "$(cue1 "$W/S.$ext")" = "00:00:00,000 00:00:01,000" ]
    run auto "S.$ext" -l en --skip-steps sync --sync-shift -1500
    check "shift changed to -1500 ($ext): counted from the original" [ "$(cue1 "$W/S.$ext")" = "00:00:00,000 00:00:01,500" ]
    run auto "S.$ext" -l en --skip-steps sync --sync-shift 0
    check "shift undone ($ext): the original timing is back" [ "$RC:$(cue1 "$W/S.$ext")" = "0:00:00:01,000 00:00:03,000" ]
done
rm -rf "$W"; mkdir -p "$W"; cp "$T/plain.mkv" "$W/K.mkv"
run auto K.mkv -l en --skip-steps sync --sync-shift -2000 --no-embed
run auto K.mkv -l en --skip-steps sync --sync-shift 0
check "shift undone from the file left behind: the original timing" [ "$(cue1 "$W/K.mkv")" = "00:00:01,000 00:00:03,000" ]
rm -rf "$W"; mkdir -p "$W"; cp "$T/plain.mkv" "$W/L.mkv"
run auto L.mkv -l en --skip-steps sync --sync-shift -2000
rm -rf "$XDG_CONFIG_HOME/subtool/unshifted"
run auto L.mkv -l en --skip-steps sync --sync-shift 0
check "shift undone without the original: said" has "$ERR" "timing was not kept"

exit $FAILED
