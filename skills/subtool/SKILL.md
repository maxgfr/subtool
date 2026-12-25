---
name: subtool
description: Work on the subtitles and tracks of a video with the subtool CLI — order the audio and subtitle tracks by language ("put French first"), find and download subtitles, translate, transcribe, sync, clean, convert, merge, extract or embed them. Use when the user has video or subtitle files (mkv, mp4, srt, vtt, ass) and asks for any of these, e.g. "ordonne les langues en mettant le français premier, et aussi les sous-titres", "find French subtitles for this film", "the subtitles are 2 seconds late". Not for editing the picture or the sound.
---

# subtool

Runs `subtool`, one command per task. Check it is there with `subtool --version`; if not, offer
`brew install maxgfr/tap/subtool` and wait for a yes. `order` needs version 1.22.0 or later: `brew upgrade subtool`.
`subtool --help` lists every option; `subtool check` says which optional tools are missing.

## From the request to the command

| The user wants | Command |
|---|---|
| To see the tracks of a video | `subtool order film.mkv` without `-l` (changes nothing, unless `DEFAULT_LANG` is in the config: then add `--dry-run`) |
| French first, audio and subtitles | `subtool order film.mkv -l fr` |
| French, then English, then the rest | `subtool order film.mkv -l fr,en` |
| French sound but English subtitles first | `subtool order film.mkv -l fr --only audio`, then `subtool order film.mkv -l en --only subs` |
| The same for a season | `subtool order "path/to/folder" -l fr` |
| Subtitles found, synced and put in the video | `subtool auto film.mkv -l fr` (file, folder or playlist) |
| Subtitles next to the video, video untouched | `subtool auto film.mkv -l fr --no-embed` |
| Subtitles for a title, no video | `subtool get -q "Inception 2010" -l fr --auto -o folder` |
| Two languages at once on screen | `subtool auto film.mkv -l fr --mix en` |
| A subtitle translated | `subtool translate film.en.srt --from en -l fr` |
| Subtitles made from the sound | `subtool transcribe film.mkv --from en` |
| Subtitles late or early by a constant time | `subtool sync film.srt --shift -2000` (milliseconds; negative shows them earlier) |
| Subtitles that drift | `subtool autosync film.srt --ref film.mkv` |
| A subtitle taken out of a video | `subtool extract film.mkv --track 0`, or `--all` |
| A subtitle put in a video | `subtool embed film.mkv --sub film.fr.srt -l fr` (writes `film.subbed.mkv`) |
| Ads, tags or sound descriptions removed | `subtool clean film.srt` |
| Broken numbering, overlaps, encoding | `subtool fix film.srt` |
| Another format | `subtool convert film.srt --to vtt` (`srt`, `vtt`, `ass`) |

Languages are codes: `fr`, `en`, `de`, `es`, `ja`, `pt-BR`… Translate the user's words into them.

## Rules

1. Work only on the files and folders the user named. Look for them in the current folder first (`find . -maxdepth 3 -name "Films*"`; a bare `ls` may be an alias that prints nothing here), then at the path as written. If one isn't there, stop and ask where it is: never take another folder, a similar name or the user's film library instead, even when it looks like what they meant.
2. `order`, `strip` and `auto` replace the video itself, and the former version is lost. Run them with `--dry-run` first: `order` then prints the tracks as they are ("now") and as they would be ("in the new order"), and "Would write" means the file still has to change. For one video the user named, go on. For a folder, show how many videos and which ones would change, and wait for a yes, unless the user has already seen that list. When nobody can answer, use `--keep-files` with `order` and `strip`, and run nothing else that replaces a file. Never run `strip` or `--strip-existing` unless the user asked to remove tracks.
3. Never leave a command waiting for an answer: pass `--auto` to `get`, `--track <n>` or `--all` to `extract`. Quote every path.
4. `get`, `search`, `batch`, `scan`, `auto` and the default `translate` send the title or the text to online services. `translate -p codex` also needs `--trust-codex-input`, which only the user can decide.
5. Messages are on stderr, and the exit code is not 0 when something failed. Say what failed; don't report a success the command didn't print.
6. In the end, name the files written, and for `order` check the result with `subtool order film.mkv --dry-run -l <same languages>`: it says "Already in this order".

A player that is open keeps the old tracks: the video has to be opened again. A player set to a preferred language can still choose another track.
