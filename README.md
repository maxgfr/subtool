# subtool

All-in-one CLI for subtitle management: download, translate, transcribe, convert, sync, clean, merge, fix, extract, and embed subtitles.

## Features

- **Multi-source download** from OpenSubtitles.org (default) and Podnapisi — no API keys needed
- **Multi-language** — download subtitles in multiple languages at once (`-l en,fr`)
- **Fast translation** with Google Translate (default, via [translate-shell](https://github.com/soimort/translate-shell)) — no API key needed
- **AI translation** with Claude Code, OpenAI, Gemini, Mistral, etc.
- **Auto mode** — one command: download + translate + sync + embed (`subtool auto`), with transcription fallback
- **Transcription** — generate subtitles from video audio via Whisper (local) or OpenAI API
- **Smart parsing** — auto-detects movies, episodes, seasons, ranges, IMDb IDs
- **Format conversion** between SRT, VTT, and ASS
- **Language learning mix** — dual-language subtitles (one language on top, the other below in italic; `--swap` reverses them)
- **Track order** — put the audio and subtitle tracks of a language first, and make them the default ones (`subtool order movie.mkv -l fr,en`)
- **Agent skill** — ask your coding agent in plain words: "put French first, in the audio and the subtitles"
- **Subtitle tools**: info, clean, sync, fix, merge, mix, extract, embed, text, diff
- **Auto-sync** with video using [ffsubsync](https://github.com/smacke/ffsubsync)
- **Folder scan** — auto-download subtitles for all video files in a directory
- **Playlist support** — batch process a list of video files from a `.txt` file
- **Batch download** for full seasons
- **Fuzzy search** — tolerates typos, accents, dots/underscores in queries
- **Shell completions** for bash, zsh, and fish
- **Progress bar** for long operations (translation, batch processing)
- **Configurable models** per provider

## Installation

### Homebrew

```bash
brew install maxgfr/tap/subtool
subtool --help
```

### Manual

```bash
curl -Lo subtool https://github.com/maxgfr/subtool/raw/main/subtool.sh
chmod +x subtool
sudo mv subtool /usr/local/bin/
```

### Dependencies

- `jq` — JSON parsing
- `curl` — HTTP requests
- `translate-shell` — Google Translate CLI (default translation provider). Install: `brew install translate-shell`
- `ffmpeg` / `ffprobe` (optional) — extract/embed subtitles, video analysis
- `ffsubsync` (optional) — auto-sync subtitles with video. Runs automatically via `uvx` if [uv](https://docs.astral.sh/uv/) is installed, or install permanently with `uv tool install ffsubsync`
- `openai-whisper` (optional) — speech-to-text transcription. Runs automatically via `uvx` if uv is installed, or install with `pip install openai-whisper`

## Translation Providers

### Default: Google Translate (free, fast, no API key)

| Provider | ID | Description |
|---|---|---|
| **Google Translate** | `google` | Default. Uses [translate-shell](https://github.com/soimort/translate-shell) (`trans`) |

### AI providers (optional, for higher quality)

| Provider | ID | Default Model | Description |
|---|---|---|---|
| **Claude Code** | `claude-code` | `haiku` | Claude Code CLI (effort low). No API key required. |
| **OpenAI Codex** | `codex` | Codex CLI config | Codex CLI in ephemeral, read-only mode. Requires `--trust-codex-input`; no API key environment variable required. |
| **Z.ai Coding Plan** | `zai-codeplan` | `glm-4.7` | Z.ai Coding Plan API (`ZAI_API_KEY`) |
| **OpenAI** | `openai` | `gpt-5-mini` | OpenAI Chat Completions API |
| **Claude API** | `claude` | `claude-haiku-4-5` | Anthropic Messages API |
| **Mistral** | `mistral` | `mistral-small-latest` | Mistral AI API |
| **Gemini** | `gemini` | `gemini-2.5-flash` | Google Gemini API |

Codex is an agentic CLI whose configured tools may read local files. Subtool therefore refuses to send subtitle content to Codex unless each invocation includes `--trust-codex-input`. Use that option only after you trust the subtitle source; downloaded subtitles can contain prompt-injection text.

```bash
# Default: Google Translate (fast)
subtool translate subs.srt -l fr --from de

# Use an AI provider for higher quality
subtool translate subs.srt -l fr -p claude-code -m sonnet
subtool translate subs.srt -l fr -p codex --trust-codex-input # uses the model configured in Codex
subtool translate subs.srt -l fr -p codex --trust-codex-input -m <model-id>
subtool translate subs.srt -l fr -p openai
```

## Transcription Providers

Generate subtitles from video audio when no subtitles are available online.

| Provider | ID | Description |
|---|---|---|
| **Whisper** | `whisper` | Default. Local, free. Uses [openai-whisper](https://github.com/openai/whisper) (or `uvx openai-whisper`) |
| **OpenAI API** | `openai-api` | Cloud. Requires `OPENAI_WHISPER_API_KEY` or `OPENAI_API_KEY`. 25MB file limit. |

```bash
# Transcribe video to subtitles
subtool transcribe movie.mkv                             # auto-detect language
subtool transcribe movie.mkv --from en                   # hint source language
subtool transcribe movie.mkv --whisper-model large        # use larger model
subtool transcribe movie.mkv --transcribe-provider openai-api  # use cloud API
```

## Usage

When `auto` embeds subtitles, the requested language becomes the default subtitle
track. With `--mix`, the bilingual track becomes the default; with multiple target
languages, the last processed language becomes the default. Existing subtitle
tracks remain available, but their default and forced flags are cleared so they
do not take priority. Reopen the video in your player after `auto` finishes to
load the updated tracks; explicit player preferences can override the default.

```bash
# Auto mode: download + translate + sync + embed — one command
subtool auto ~/Movies/Die.Discounter -l fr               # all-in-one (Google Translate)
subtool auto ~/Movies/Die.Discounter -l fr -p claude-code # use Claude for translation
subtool auto ~/Movies/Die.Discounter -l fr -p codex --trust-codex-input # only for trusted subtitle sources
subtool auto ~/Movies/Die.Discounter -l fr -p openai      # use OpenAI for translation
subtool auto movie.mkv -l fr                              # single file
subtool auto movie.mkv -l fr --mix                        # dual-language: FR (top) + another language it finds (bottom)
subtool auto movie.mkv -l fr --mix de                     # dual-language: FR (top) + DE (bottom); --swap reverses
subtool auto movie.mkv -l fr --mix de --mix-translate     # translate FR→DE for mix (no download)
subtool auto ~/Movies/Die.Discounter -l en,fr             # multi-language
subtool auto ~/Movies/Die.Discounter -l fr --no-embed     # skip embed
subtool auto movie.mkv -l fr --force-transcribe           # skip download, always transcribe
subtool auto movie.mkv -l fr --no-transcribe              # disable transcription fallback

# Transcribe (generate subtitles from audio)
subtool transcribe movie.mkv
subtool transcribe movie.mkv --from en --whisper-model large

# Download subtitles
subtool get -q "Inception 2010" -l fr
subtool get -q "Breaking Bad S05E14" -l en
subtool get -q "Breaking Bad S05E14" -l en,fr --auto      # both languages

# Batch download a full season
subtool batch -q "Dark S01" -l en

# Scan a folder and auto-download subtitles for all videos
subtool scan ~/Movies/Die.Discounter -l fr
subtool scan ~/Movies/Die.Discounter -l fr --dry-run          # preview only
subtool scan ~/Movies/Die.Discounter -l fr -q "Die Discounter" # override title

# Search without downloading
subtool search -q "Parasite" -l en

# Translate subtitles (default: Google Translate — fast, free)
subtool translate subs.srt -l fr --from de
subtool translate subs.srt -l fr --from de -p claude-code    # use AI instead
subtool translate subs.srt -l fr --from de -p codex --trust-codex-input # use Codex CLI for trusted input

# Subtitle info
subtool info subs.srt

# Clean (remove HTML tags, HI/SDH, ads)
subtool clean subs.srt

# Time sync (shift timestamps)
subtool sync subs.srt --shift +2000
subtool sync subs.srt --shift -500

# Auto-sync with video
subtool autosync subs.srt --ref video.mkv

# Convert between formats
subtool convert subs.srt --to vtt
subtool convert subs.srt --to ass
subtool convert subs.ass --to srt

# Merge bilingual subtitles
subtool merge primary.srt --merge-with secondary.srt

# Mix subtitles for language learning
subtool mix movie.de.srt --mix-with movie.fr.srt          # from two files
subtool mix movie.de.srt -l fr                            # translate + mix

# Fix broken subtitles (renumber, fix overlaps, sort by timestamp, UTF-8)
subtool fix broken.srt

# Extract subtitles from video
subtool extract video.mkv                  # interactive track selection
subtool extract video.mkv --all            # extract all subtitle tracks
subtool extract video.mkv --track 2        # extract specific track

# Embed subtitles into video
subtool embed video.mkv --sub subs.srt -l fr

# Order the tracks: French first, then English, then the others (audio and subtitles)
subtool order movie.mkv                    # list the tracks, change nothing
subtool order movie.mkv -l fr,en           # the first track of each kind becomes the default one
subtool order movie.mkv -l fr --only audio # or --only subs
subtool order ~/Movies/Dark -l fr --dry-run # a whole folder; shows the new order, writes nothing
subtool order movie.mkv -l fr --keep-files # writes movie.ordered.mkv, keeps the original

# Export plain text (no timestamps)
subtool text subs.srt > script.txt

# Compare two subtitle files
subtool diff original.srt --diff-with translated.srt

# Batch from playlist file (one video path per line)
subtool auto --playlist videos.txt -l fr

# Check environment (deps, API keys, config)
subtool check

# Shell completions
eval "$(subtool completions bash)"                              # bash
source <(subtool completions zsh)                               # zsh
subtool completions fish > ~/.config/fish/completions/subtool.fish  # fish

# Man page
subtool manpage | man -l -
```

`order` replaces the video once the new one is complete, without encoding anything
again. In the same language, a full track comes before a forced, commentary or SDH
one. It exits with 1, and leaves the video as it is, when no track is in an asked language.

## Use it from a coding agent

The repository holds an [agent skill](skills/subtool/SKILL.md) for Claude Code, Codex, Cursor and others:

```bash
npx skills add maxgfr/subtool --skill subtool -g
```

Then ask in plain words, in any language: "put the French tracks first in this folder,
audio and subtitles", "find French subtitles for this film", "translate these subtitles
to Spanish", "these subtitles are two seconds late". The skill runs the `subtool` command,
which has to be installed.

## Flags

| Flag | Description |
|---|---|
| `--auto` | Auto-select most downloaded result (no interactive prompt) |
| `--dry-run` | Show what a command would do or write, without writing anything (every command) |
| `--embed` | Force embed subtitles into video (default in `auto` if ffmpeg available) |
| `--no-embed` | Disable auto-embed in `auto` mode |
| `--strip-existing` | Remove all existing subtitle tracks before embedding (implies `--force-embed`) |
| `--url <url>` | Provide a subtitle URL directly for download |
| `--json` | Output results as JSON (implies `--quiet`) |
| `--transcribe-provider <p>` | Transcription provider (`whisper` or `openai-api`) |
| `--whisper-model <model>` | Whisper model size (`tiny`, `base`, `small`, `medium`, `large`) |
| `--force-transcribe` | Force transcription in `auto` (skip subtitle download) |
| `--no-transcribe` | Disable transcription fallback in `auto` mode |
| `--chunk-size <n>` | Translation chunk size in lines (default: 80 google, 500 LLM) |
| `--max-tokens <n>` | Max output tokens for LLM translation (default: auto per provider) |
| `--all` | Extract all subtitle tracks at once (`extract` command) |
| `--only <audio\|subs>` | Order only the audio, or only the subtitle tracks (`order` command) |
| `--track <num>` | Extract a specific subtitle track (`extract` command) |
| `--mix [lang]` | Enable dual-language mix in `auto` mode (optional language, e.g. `--mix de`; auto-detects if omitted) |
| `--mix-with <file>` | Second file for `mix` (dual-language subtitles) |
| `--mix-translate` | Force mix to translate target subtitle instead of searching/downloading |
| `--diff-with <file>` | Second file for `diff` comparison |
| `--playlist <file>` | Text file listing video paths for batch `auto` |
| `--skip-steps <steps>` | Skip steps in `auto` (comma-separated: `download,translate,sync,mix,embed`) |
| `--sync-shift <ms>` | Constant shift in ms applied after `ffsubsync` in `auto` mode (e.g. `-2000`). Persist via `AUTO_SYNC_SHIFT` config. |
| `--max-parallel <n>` | Max parallel translation chunks (default: 3 LLM, 8 google) |
| `--resume` | Resume batch from previous state (skip files already completed in that language) |
| `--keep-files` | Keep the subtitle files `auto` creates (by default they are removed once embedded; files that were already there are never removed) |
| `--verbose` | Show debug output |
| `--quiet` | Suppress informational messages |

```bash
# Auto-select first subtitle match
subtool get -q "Inception" -l fr --auto

# Dry-run: see what would be downloaded
subtool get -q "Inception" -l fr --dry-run

# JSON output for scripting
subtool search -q "Inception" -l fr --json

# Verbose debug output
subtool get -q "Inception" -l fr --verbose
```

`get`, `search`, `batch`, `scan` and `auto` exit with 1 when nothing was found, when a source could not be reached (said as such, never as "no subtitles"), or when one of the files failed. `batch` looks for every episode up to `--max-ep`: one missing before the last one found is a failure, those missing after it are taken for the end of the season. `auto` also exits with 1 when a mix that was asked for could not be made or embedded. `search --json` prints `[]` and exits 0 when there is no match.

## Configuration

```bash
subtool config                    # Open the config in $EDITOR (nano or vim by default)
subtool config set key value      # Set a config value
subtool config get key            # Get a config value
subtool providers                 # List AI providers and models
subtool sources                   # List subtitle sources
subtool check                     # Diagnostic: deps, config
```

subtool works out of the box — no API keys needed for downloading or translating subtitles. The default translation provider is Google Translate via `translate-shell`.

Configuration is stored in `~/.config/subtool/config` (API keys are sent to `curl` on its standard input, never as arguments, and are not shown in error messages):

```
# Default language (so you don't need -l every time)
DEFAULT_LANG="fr"

# Optional API keys for AI translation providers
OPENAI_API_KEY="..."
ANTHROPIC_API_KEY="..."
MISTRAL_API_KEY="..."
GEMINI_API_KEY="..."
ZAI_API_KEY="..."

# Transcription settings
DEFAULT_TRANSCRIBE_PROVIDER=""   # whisper (default) or openai-api
WHISPER_MODEL=""                 # tiny, base, small (default), medium, large
OPENAI_WHISPER_API_KEY=""        # separate key for transcription (falls back to OPENAI_API_KEY)

# Translation tuning
TRANSLATE_CHUNK_SIZE=""          # lines per chunk (default: 80 google, 500 LLM)
MAX_TOKENS=""                    # max output tokens for LLM (default: auto per provider)

# Auto-sync tuning
AUTO_SYNC_SHIFT=""               # constant shift in ms applied after ffsubsync in auto (e.g., -2000)
```

## Fixing a constant desync in `auto`

`ffsubsync` aligns speech activity, but some subtitle sources carry a systematic
offset (e.g., a German SRT made for a slightly different cut). When `ffsubsync`
reports ~0ms offset but your eyes see a constant drift, set a post-sync shift:

```bash
# One-shot for a single run
subtool auto ~/Movies/MyShow -l fr --sync-shift -2000

# Or persist it for this machine
subtool config set AUTO_SYNC_SHIFT -2000
subtool auto ~/Movies/MyShow -l fr
```

The shift is applied *after* `ffsubsync`, so you keep VAD-based correction when
it works and add the constant correction ffsubsync couldn't detect.

Running `auto` again is safe: it replaces the track it embedded before instead of
adding another, applies a shift once (a new value replaces the old one, `0` undoes
it), and never changes a subtitle file that was already there: when it has to write
one of the same name, the new one gets a number (`movie.mix-2.srt`). A negative shift
that would start a cue before 0 keeps a copy of the original subtitle in
`~/.config/subtool/unshifted/`, so that it can be undone.

## Smart Query Parsing

subtool auto-detects the type of query:

| Input | Mode | Parsed |
|---|---|---|
| `Die Discounter S01E03` | Episode | Season 1, Episode 3 |
| `Die Discounter S01` | Season | Season 1 (batch) |
| `Breaking Bad S05E14-E16` | Range | Season 5, Episodes 14-16 |
| `Die Discounter 1x05` | Episode | Season 1, Episode 5 |
| `Die Discounter saison 2` | Season | Season 2 |
| `Inception 2010` | Film | Year 2010 |
| `tt16463942 S01E01` | Episode | IMDb ID + S01E01 |
| `Parasite` | Film | Title search |

## Folder Scan

The `scan` command recursively finds video files in a directory and auto-downloads subtitles for each one, placing `.srt` files next to the videos.

```
~/Movies/Die.Discounter/
├── S1/
│   ├── Die Discounter S01E01-Der Anfang vom Ende [x8kvivs].mp4
│   ├── Die Discounter S01E01-Der Anfang vom Ende [x8kvivs].fr.srt  ← downloaded
│   ├── Die Discounter S01E02-Große Frauen [...].mp4
│   └── Die Discounter S01E02-Große Frauen [...].fr.srt             ← downloaded
├── S2/
│   └── ...
```

**How it works:**

1. Finds all video files (`.mp4`, `.mkv`, `.avi`, etc.) recursively
2. Parses each filename to extract title, season, and episode (`S01E03`, `1x05`, dots/spaces)
3. Searches all configured sources for matching subtitles
4. Saves the `.srt` next to the video with the same base name
5. Skips videos that already have a subtitle file

**Options:**

| Flag | Description |
|---|---|
| `-l / --lang <code>` | Target language (or set `DEFAULT_LANG` in config) |
| `-q / --query <title>` | Override the parsed title for all files |
| `-i / --imdb <id>` | Use an IMDb ID for more accurate results |
| `--force-translate` | If not found in target language, try fallback languages + AI translation |
| `--dry-run` | Preview what would be downloaded without actually downloading |
| `--sources` | Choose subtitle sources (default: `opensubtitles-org`) |
| `--fallback-langs` | Languages to try for fallback translation (default: `en,de,es,pt`) |

**Tips:**

- Use `--dry-run` first to verify filename parsing is correct
- Pass `-q "Show Name"` when filenames are messy or inconsistent
- Pass `-i tt1234567` for the best search accuracy (especially for non-English titles)
- Combine `--force-translate -p openai` to translate from any available language using AI
- Re-run the same command safely — already downloaded subtitles are skipped

## License

[MIT](LICENSE)
