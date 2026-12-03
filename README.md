# transcriber

CLI tool for macOS that uses Apple's `SFSpeechRecognizer` to transcribe speech to text.
Results are written to standard output as newline-delimited JSON (JSONL).

An updated fork of [dtinth/transcribe](https://github.com/dtinth/transcribe)

![Example screenshot](example.png)

![image](https://github.com/dtinth/transcribe/assets/193136/c1cd073b-fd3c-4829-84ff-a2df39d194a6)

Input can be either:
- an **audio file** via `-i <path>` (decoded automatically by macOS), or
- **raw PCM audio via stdin** (16-bit signed integer, 16 kHz, mono).

> The original only supports **macOS 13.0+**; this fork expands support back to **macOS 10.15 (Catalina)**,
> covering 10.15–12.x as well as newer releases. It remains fully backwards compatible with the
> original stdin-pipe usage.


**Is this redundant?**
Lowkey. I realised this as I was preparing to push my changes.

[Katip](https://github.com/i-celeste-aurora/katip) is a GUI app
that transcribes voice recordings entirely on-device, avoiding the 1-minute server limit altogether.

If a GUI works for you, use Katip. This fork remains useful if you want a **scriptable CLI with JSON
> output**, stdin streaming, online recognition, or support for older macOS versions.

## Requirements

- **macOS 10.15 (Catalina) or later**: Intel and Apple Silicon (universal binary available).
- **Dictation enabled** in System Preferences → Keyboard → Dictation (enabling Siri is the easiest way).
- For `--local-only`: the language's offline model must be downloaded
  (Catalina: Keyboard → Dictation → Language → Customize; Big Sur+: Accessibility → Voice Control → Customize).
- Automatic punctuation is enabled on **macOS 13+** when built with Xcode 14.1+; older systems simply skip it.

## Installation (prebuilt binaries)

Download the latest zip from the [Releases page](../../releases):

| Asset | For |
|---|---|
| `transcriber-universal.zip` | **Recommended**; it runs on both Intel and Apple Silicon |
| `transcriber-x86_64.zip` | Intel Macs only |
| `transcriber-arm64.zip` | Apple Silicon Macs only |

```bash
unzip transcriber-universal.zip
sudo cp transcriber /usr/local/bin/
sudo chmod +x /usr/local/bin/transcriber

# The binaries are unsigned, so macOS Gatekeeper quarantines them.
# Remove the quarantine attribute or the binary will be blocked:
sudo xattr -d com.apple.quarantine /usr/local/bin/transcriber
```

(If `xattr` reports "No such xattr", the file isn't quarantined and you're good.)

## Usage

Running `transcriber` with no arguments (in a terminal) or with `--help` prints the help menu,
including the locales available on **your** machine:

```
transcriber - macOS Speech-to-Text CLI

Usage:
  transcriber -i <audio_file> [options]
  rec ... | transcriber [options]

Options:
  -i, --input <path>     Path to audio file (WAV, MP3, M4A, FLAC, AIFF)
  -l, --language <code>  Language code (e.g., en-US, th-TH)
  -f, --final            Output only the final transcription result
  --local-only           Require on-device recognition (fails if not supported/downloaded)
  -h, --help             Show this help menu

Notes:
  • Online transcription is generally more accurate than local/on-device.
  • Online dictation has a strict 1-minute limit.
    Files longer than 1 minute will only have their first minute transcribed.

Supported Locales (Online):
  ar-SA, ca-ES, cs-CZ, da-DK, de-AT, de-CH
  ... (full list printed by --help; varies with your installed Dictation languages)

Supported Locales (Offline / --local-only):
  en-GB
```

### Examples

```bash
# Transcribe a file (streaming partial results, then the final one)
transcriber -i ~/Downloads/interview.mp3

# Prints fully transcribed chunks only when the file is done (no partials)
transcriber -i ~/Downloads/interview.mp3 --final

# Another language (flag, or the legacy positional argument)
transcriber -i audio.wav --language th-TH
transcriber -i audio.wav th

# On-device only
transcriber -i audio.wav --local-only

# Original stdin usage
rec -b 16 -c 1 -t raw -e signed-integer - rate 16000 | ./transcriber
rec -b 16 -c 1 -t raw -e signed-integer - rate 16000 | ./transcriber th
```

**Streaming vs final:** by default, each partial result contains the *entire text so far* and
replaces the previous one. Make sure not to concatenate partials. Use `--final` (`-f`) if you only want to skip partials.

## Output format

- **stdout is pure JSONL**: one JSON object per line, for both results *and* errors.
- **stderr is diagnostics only**: warnings (e.g. the 1-minute notice, in yellow) and Apple framework
  logs. Never `JSON.parse` stderr.
- **Exit codes:** `0` on success (and for `--help`), `1` on any error.

Result:

```json
{"text":"This is test audio","segments":[[0,4,0.90299999713897705,0.54000000000000004,0.23999999999999999],[5,2,0.91500002145767212,0.78000000000000003,0.089999999999999969],[8,4,0.85799998044967651,0.87,0.35999999999999999],[13,5,0.56800001859664917,1.23,0.44999999999999996]],"isFinal":true}
```

Each segment is a compact 5-number tuple:

| Index | Field | Meaning |
|---|---|---|
| 0 | `location` | Starting character index of the word in `text` |
| 1 | `length` | Number of characters |
| 2 | `confidence` | Recognizer confidence, 0.0–1.0 |
| 3 | `timestamp` | Seconds from the start of the audio |
| 4 | `duration` | Seconds the word took to speak |

⚠️ In **partial** results, `confidence` may be `0` and timestamps/durations may be placeholders
(even negative). Only trust segment timing when `isFinal` is `true`.

Error (also on stdout, exit code 1):

```json
{"error":true,"domain":"SFSpeechRecognizer","code":400,"message":"Unable to create a SpeechRecognizer object for locale 'xx-XX'.","hint":"The language code is unsupported. Run with --help to see available locales.","supportedLocales":["ar-SA","ca-ES","..."]}
```

Unsupported-locale errors include a `supportedLocales` array. Known Apple error codes
(`kAFAssistantErrorDomain`, `kLSRErrorDomain`, `AVFoundationErrorDomain`) are mapped to actionable hints.

### TypeScript types

`types.ts` contains ready-to-use definitions.

## Limitations

- **1-minute limit (online):** Apple's server-based recognition only transcribes the first ~60 seconds.
  For files longer than that, a yellow warning is printed to stderr and transcription proceeds anyway.
  Use `--local-only` (or Katip) for longer recordings.
- **On-device accuracy** is generally lower than online recognition, and offline models must be
  downloaded per language. Offline availability varies by machine and macOS version.
- **Local files only**: `-i` accepts file paths, not `http(s)://` URLs.
- stdin mode cannot know the stream length, so no duration warning is emitted there.

## Audio format compatibility

File input is decoded by macOS CoreAudio.
Rule of thumb: *if QuickTime Player can play it, transcriber can transcribe it.*

| Format | Extensions | Supported | Notes |
|---|---|---|---|
| WAV | `.wav` | ✅ | Linear PCM, μ-law, a-law |
| AIFF / AIFC | `.aif`, `.aiff`, `.aifc` | ✅ | |
| M4A | `.m4a` | ✅ | AAC and Apple Lossless (ALAC) |
| MP3 | `.mp3` | ✅ | |
| CAF | `.caf` | ✅ | Apple's Core Audio Format container |
| FLAC | `.flac` | ✅ | Native since macOS 10.13 |
| OGG / Vorbis | `.ogg` | ❌ | Convert first |
| Opus | `.opus` | ❌ | Convert first |
| WMA | `.wma` | ❌ | Convert first |
| WebM audio | `.webm` | ❌ | Convert first |

The CLI will not convert unsupported formats for you. Convert them yourself first, e.g.:

```bash
ffmpeg -i input.ogg input.wav
# or pipe raw PCM straight in:
ffmpeg -i input.ogg -f s16le -acodec pcm_s16le -ar 16000 -ac 1 - | transcriber
```

## Changes from the original

| Original (`dtinth/transcribe`) | This fork |
|---|---|
| macOS 13.0+ only | macOS 10.15+ (punctuation auto-enabled on 13+) |
| stdin raw PCM only | stdin **plus** `-i` file input |
| Hardcoded `en-US` default | System dictation locale as default |
| `TRANSCRIBE_ON_DEVICE_ONLY=1` env var | `--local-only` flag (**env var removed**) |
| Streaming results only | Streaming **plus** `--final` mode |
| `fatalError` crashes | Structured JSON errors on stdout, exit code 1, actionable hints |
| No help menu | `--help` / auto-help listing online & offline locales |
| No published binaries | CI-built Intel / Apple Silicon / universal releases |

The legacy positional language argument (`transcriber th`) still works.

## Building from source

Use **Xcode 16.4 or older** because newer toolchains drop the macOS 10.15 deployment target.
CI builds on the `macos-15` runner with Xcode 16.4.

**Recommended (Xcode project):** this bundles `Info.plist` with the binary, which macOS requires
for the speech-recognition permission prompt:

```bash
xcodebuild -project transcribe.xcodeproj -scheme transcribe -configuration Release build
```

**Plain `swiftc`** (quick, but see caveat below):

```bash
# Intel (Catalina 10.15+)
swiftc -target x86_64-apple-macos10.15 -o transcriber-x86_64 transcribe/main.swift
# Apple Silicon (Big Sur 11.0+)
swiftc -target arm64-apple-macos11.0 -o transcriber-arm64 transcribe/main.swift
# Universal
lipo -create -output transcriber transcriber-x86_64 transcriber-arm64
```

⚠️ A bare `swiftc` binary has **no bundled `Info.plist`**, so `SFSpeechRecognizer.requestAuthorization`
may be denied and the tool exits with an authorization error. Prefer the Xcode build or the release
binaries (both are built via `xcodebuild`, which copies `Info.plist` into the product).

Releases are automated: pushing a `v*` tag builds all three binaries and attaches them to a GitHub
Release (see `.github/workflows/build-and-release.yml`).

## Ideas / roadmap

- An HTTP server mode streaming server-sent events, so other apps can integrate (carried over from
  the original repo's ideas). I'm open to building this.

## Credits

- Original tool: [dtinth/transcribe](https://github.com/dtinth/transcribe) by Thai Pangsakulyanont.
  Note: the upstream repository does not include a license file.
