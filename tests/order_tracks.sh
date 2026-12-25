#!/usr/bin/env bash
# Exercise the order command, and what every command does with the odd streams of a video, on real files, offline.
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SUBTOOL="${SUBTOOL:-$PROJECT_DIR/subtool.sh}"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
export XDG_CONFIG_HOME="$W/config" XDG_CACHE_HOME="$W/cache"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"
FAILED=0

ok() { local name="$1"; shift; if "$@"; then printf 'PASS: %s\n' "$name"; else printf 'FAIL: %s\n' "$name"; FAILED=1; fi; }
run() { RC=0; (cd "$W" && "$SUBTOOL" "$@") > "$W/log" 2>&1 < /dev/null || RC=$?; }
# "a:fre* a:eng s:fre*": the tracks of a file, the default ones with a star, the forced ones with a "!"
tracks() {
    ffprobe -v error -show_streams -of json "$W/$1" | jq -r '[.streams[] | select(.codec_type == "audio" or .codec_type == "subtitle")
        | .codec_type[0:1] + ":" + (.tags.language // "und") + (if .disposition.default == 1 then "*" else "" end)
          + (if .disposition.forced == 1 then "!" else "" end)] | join(" ")'
}
is() { [[ "$(tracks "$1")" == "$2" ]] || { printf '  got %s\n' "$(tracks "$1")"; return 1; }; }
# A hash of the packets of one stream
hash_of() { ffmpeg -v error -nostdin -i "$W/$1" -map "$2" -c copy -f md5 -; }
kinds() { ffprobe -v error -show_streams -of json "$W/$1" | jq -r '[.streams[].codec_type] | join(" ")'; }
chapters() { ffprobe -v error -show_chapters -of json "$W/$1" | jq -r '[.chapters[].tags.title] | join(" ")'; }
srt() { printf '1\n00:00:00,100 --> 00:00:00,900\n%s\n\n' "$1"; }

srt 'Bonjour.' > "$W/fr.srt"; srt 'Hello.' > "$W/en.srt"; srt 'Guten Tag.' > "$W/de.srt"; srt 'Panneau.' > "$W/forced.srt"
printf ';FFMETADATA1\ntitle=Film\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=0\nEND=1000\ntitle=One\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=1000\nEND=2000\ntitle=Two\n' > "$W/meta.txt"
make() { # <file> <subtitle codec> [options...]
    local out="$1" codec="$2"; shift 2
    ffmpeg -v error -nostdin -f lavfi -i 'color=black:s=32x32:d=2' -f lavfi -i 'sine=f=300:d=2' -f lavfi -i 'sine=f=600:d=2' -f lavfi -i 'sine=f=900:d=2' \
        -i "$W/en.srt" -i "$W/forced.srt" -i "$W/fr.srt" -i "$W/de.srt" -i "$W/meta.txt" \
        -map 0 -map 1 -map 2 -map 3 -map 4 -map 5 -map 6 -map 7 -map_metadata 8 -map_chapters 8 -c:v libx264 -c:a aac -c:s "$codec" \
        -metadata:s:a:0 language=eng -metadata:s:a:1 language=ger -metadata:s:a:2 language=fra \
        -metadata:s:s:0 language=eng -metadata:s:s:1 language=fre -metadata:s:s:2 language=fra -metadata:s:s:3 language=ger \
        -disposition:a:0 default -disposition:s:0 default -disposition:s:1 forced "$@" "$W/$out" -y
}
make film.mkv srt -attach "$W/meta.txt" -metadata:s:t mimetype=font/ttf
make film.mp4 mov_text

# ── French first ──
fr_audio=$(hash_of film.mkv 0:a:2); en_audio=$(hash_of film.mkv 0:a:0)
cp "$W/film.mkv" "$W/a.mkv"; run order a.mkv
ok "order without a language: lists the tracks, changes nothing" cmp -s "$W/film.mkv" "$W/a.mkv"
ok "order without a language: names them" grep -q 'French' "$W/log"
run order a.mkv -l fr --dry-run
ok "order --dry-run: writes nothing" cmp -s "$W/film.mkv" "$W/a.mkv"
ok "order --dry-run: says the order there is, apart from the new one" grep -q 'audio tracks now: eng (default), ger, fra' "$W/log"
run order a.mkv -l fr
ok "order -l fr: exits with 0" [ "$RC" -eq 0 ]
ok "order -l fr: French audio and subtitles are first and default, the forced track is second" is a.mkv 'a:fra* a:eng a:ger s:fra* s:fre! s:eng s:ger'
ok "order -l fr: the first audio track is the French sound" [ "$(hash_of a.mkv 0:a:0)" = "$fr_audio" ]
ok "order -l fr: the second one is the English sound" [ "$(hash_of a.mkv 0:a:1)" = "$en_audio" ]
ok "order -l fr: the first subtitle is the French text" grep -q 'Bonjour' <(ffmpeg -v error -nostdin -i "$W/a.mkv" -map 0:s:0 -f srt -)
ok "order -l fr: the attachment is kept" [ "$(kinds a.mkv)" = "$(kinds film.mkv)" ]
ok "order -l fr: the chapters are kept" [ "$(chapters a.mkv)" = "One Two" ]
ok "order -l fr: no file is left behind" [ -z "$(find "$W" -name '*.tmp.*')" ]
cp "$W/a.mkv" "$W/b.mkv"; run order a.mkv -l fr
ok "order again: the file isn't written again" bash -c 'cmp -s "$1/a.mkv" "$1/b.mkv" && grep -q Already "$1/log"' _ "$W"

# ── Several languages, one kind, another container ──
cp "$W/film.mp4" "$W/a.mp4"; run order a.mp4 -l 'de, fr'
ok "order -l de,fr: the order of the languages is the one asked for (MP4)" bash -c '[[ "$1" == "a:ger* a:fr"[ae]" a:eng s:ger* s:fr"* ]]' _ "$(tracks a.mp4)"
ok "order: MP4 chapters are kept, without a second chapter track" bash -c '[ "$1" = "$2" ] && [ "$3" = "One Two" ]' _ "$(kinds a.mp4)" "$(kinds film.mp4)" "$(chapters a.mp4)"
cp "$W/a.mp4" "$W/b.mp4"; run order a.mp4 -l de,fr
ok "order again: an MP4 isn't written again" cmp -s "$W/a.mp4" "$W/b.mp4"
cp "$W/film.mkv" "$W/a.mkv"; run order a.mkv -l fr --only audio
ok "order --only audio: the subtitles stay as they are" is a.mkv 'a:fra* a:eng a:ger s:eng* s:fre! s:fra s:ger'
run order a.mkv -l de --only subs
ok "order --only subs: the audio stays as it is" is a.mkv 'a:fra* a:eng a:ger s:ger* s:eng s:fre! s:fra'
run order a.mkv -l de --only video
ok "order --only video: refused" bash -c '[ "$1" -ne 0 ] && grep -q "audio or subs" "$2"' _ "$RC" "$W/log"

# ── Nothing to order ──
cp "$W/film.mkv" "$W/a.mkv"; run order a.mkv -l ja
ok "order: a language the video doesn't have is a failure, the video is unchanged" bash -c '[ "$1" -eq 1 ] && cmp -s "$2/film.mkv" "$2/a.mkv"' _ "$RC" "$W"
ffmpeg -v error -nostdin -i "$W/film.mkv" -map 0:v -map 0:a:0 -map 0:s -c copy "$W/enonly.mkv" -y
run order enonly.mkv -l fr
ok "order: without a French audio track, the subtitles are ordered and it is said" bash -c '[ "$1" -eq 0 ] && grep -q "No audio track in fr" "$2"' _ "$RC" "$W/log"
ok "order: ... and the audio is unchanged" bash -c '[[ "$1" == "a:eng* s:fra* "* ]]' _ "$(tracks enonly.mkv)"
printf 'not a video' > "$W/bad.mkv"; run order bad.mkv -l fr
ok "order: a broken video is a failure, and is unchanged" bash -c '[ "$1" -eq 1 ] && [ "$(cat "$2")" = "not a video" ]' _ "$RC" "$W/bad.mkv"
rm "$W/bad.mkv"

# ── A folder, and a copy ──
mkdir -p "$W/show/S 1"; cp "$W/film.mkv" "$W/show/S 1/E1 -l en.mkv"; cp "$W/film.mp4" "$W/show/-E2.mp4"
run order show -l fr --keep-files
ok "order --keep-files: the originals are unchanged" bash -c 'cmp -s "$1/film.mkv" "$1/show/S 1/E1 -l en.mkv" && cmp -s "$1/film.mp4" "$1/show/-E2.mp4"' _ "$W"
ok "order --keep-files: each copy is next to its video" is 'show/S 1/E1 -l en.ordered.mkv' 'a:fra* a:eng a:ger s:fra* s:fre! s:eng s:ger'
run order show -l fr
ok "order <folder>: every video is ordered, not the copies" bash -c '[ "$1" -eq 0 ] && [ "$(grep -c "Tracks ordered" "$2")" -eq 2 ]' _ "$RC" "$W/log"

# ── Streams ffmpeg can't copy, and those it writes again by itself ──
ffmpeg -v error -nostdin -i "$W/film.mp4" -map 0:v -map 0:a -map 0:s -map_chapters -1 -c copy -timecode 01:00:00:00 "$W/camera.mp4" -y
ok "timecode: the test file has such a track" grep -q data <<< "$(kinds camera.mp4)"
timecode() { ffprobe -v error -select_streams v -show_entries stream_tags=timecode -of csv=p=0 "$W/$1"; }
run embed camera.mp4 --sub de.srt -l de
ok "embed: a video with a timecode track" bash -c '[ "$1" -eq 0 ] && [ "$2" = "01:00:00:00" ]' _ "$RC" "$(timecode camera.subbed.mp4)"
cp "$W/camera.mp4" "$W/a.mp4"; run order a.mp4 -l fr
ok "order: a video with a timecode track" bash -c '[ "$1" -eq 0 ] && [ "$2" = "01:00:00:00" ]' _ "$RC" "$(timecode a.mp4)"
run strip a.mp4
ok "strip: a video with a timecode track" bash -c '[ "$1" -eq 0 ] && [[ "$2" != *subtitle* ]]' _ "$RC" "$(kinds a.mp4)"
run embed film.mp4 --sub de.srt -l de
ok "embed: one more track, and only one, in an MP4 with chapters" [ "$(kinds film.subbed.mp4)" = "$(sed 's/ data$/ subtitle data/' <<< "$(kinds film.mp4)")" ]

# ── Every spelling of a language ──
cp "$W/film.mp4" "$W/uk.mp4"; run embed uk.mp4 --sub de.srt -l uk
ok "embed -l uk: an MP4 keeps the language" grep -q 's:ukr' <<< "$(tracks uk.subbed.mp4)"
run embed film.mkv --sub de.srt -l pt-BR
ok "embed -l pt-BR: the track is Portuguese" grep -q 's:por' <<< "$(tracks film.subbed.mkv)"
ffmpeg -v error -nostdin -i "$W/film.mkv" -map 0:v -map 0:a -map 0:s:2 -c copy "$W/tagged.mkv" -y
cp "$W/tagged.mkv" "$W/kept.mkv"; run auto tagged.mkv -l fr --skip-steps sync --no-transcribe
ok 'auto -l fr: the track tagged "fra" is used, nothing is looked for' bash -c '[ "$1" -eq 0 ] && grep -q "Extracted embedded subtitle (fr" "$2"' _ "$RC" "$W/log"

[ "$FAILED" -eq 0 ]
