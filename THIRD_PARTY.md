# Third-party components

Anicel itself is **all rights reserved** (see `LICENSE`). The
components listed here are other people's work and keep their own
licenses — those licenses govern those components, not this project.

## Dart / Flutter packages

Declared in `pubspec.yaml` and resolved by `pub`. They are NOT vendored
into this repository; each package carries its own license in the pub
cache, and `flutter pub deps` lists the full set. The Flutter SDK and
Dart SDK are licensed by Google under the BSD 3-Clause license.

The Windows (x64) and Android builds ship Flutter's engine with changes
of Anicel's own, kept as patches in `tool/flutter_engine`. Flutter's
license stands for the engine as before, and the app shows it in its
About ▸ licenses screen.

## Rust crates (the GPU engine)

Declared in `packages/gpu_engine/rust`'s manifests and resolved into its
`Cargo.lock`; they are NOT vendored (but Symphonia's four, below) — cargo
fetches each from crates.io. Every registry crate the engine's library
carries on a target of its `rust-toolchain.toml` is listed, under the
licence text it ships, in `assets/licenses/rust_crates.json`, and the
app's About ▸ licenses screen shows that list. `tool/crate_notices.dart`
writes it from the lock — run it again when the lock changes;
`test/every_crate_the_engine_ships_is_noticed_test.dart` turns red until
then. A crate that ships no licence file is listed under the Apache-2.0
text of a crate declaring the same licence; one under a licence that
offers no Apache-2.0 stops the tool for a person to look at.

## Vendored native sources

### Symphonia (four crates, modified)

The Rust audio decoders of the engine's audio crate
(`packages/gpu_engine/rust/native/audio`): `symphonia-core`,
`symphonia-codec-aac`, `symphonia-bundle-mp3` and `symphonia-codec-vorbis`
**0.6.1**, as published on crates.io from
`github.com/pdeljanov/Symphonia` commit
`ee35874b571a35a9a6e15d3bc9a3aaf8f11fbeee` (each folder's
`.cargo_vcs_info.json`). Vendored at `packages/gpu_engine/rust/vendor/` and
used through the workspace's `[patch.crates-io]`; symphonia's other crates
come from crates.io unmodified. **Mozilla Public License 2.0** — the text
is each folder's `LICENSE`.

**Modified** (유저 native-to-rust-Q14, 2026-11-07), so that a sound decodes
to the same samples on every device: fifteen source files call the `libm`
crate where they called Rust's float methods (`sin` · `cos` · `tan` ·
`powf` · `exp` · `atan`, which use the device's maths library); the four
`lib.rs` read `QA_CHECKOUT` as every crate of the workspace does; the four
`Cargo.toml` depend on `libm`. Each modified source file says so under its
MPL header. As MPL-2.0 asks, the source of these files is offered with the
app: it is this repository, which the release links to (유저 Q14).

Not in a shipped binary yet — the audio crate is linked into the engine in
the connection round. That round adds an MPL-2.0 entry to the app's
About ▸ licenses screen, saying where the source is.

### RNNoise (ported to Rust)

The voice-take denoiser of the engine's `audio_denoise` crate
(`packages/gpu_engine/rust/native/audio_denoise`): RNNoise **v0.1.1**
(`github.com/xiph/rnnoise`, commit
`6cbfd53eb348a8d394e0757b4025c6ded34eb2b6`) — its frame analysis, its
network and its built-in model, ported line for line, so it is RNNoise's
work in another language. **BSD-3-Clause** (Mozilla, Jean-Marc Valin,
Xiph.Org Foundation, Mark Borgerding) — the text is the crate's `COPYING`,
and `PROVENANCE.md` beside it says what was and was not ported. The
license asks binary distributions to reproduce the notice: the app's
About ▸ licenses screen shows `assets/licenses/LICENSE-RNNoise.txt`, a copy
of `COPYING`. Until the connection round (2026-11-08) it was vendored as C
under `packages/qa_native/src/third_party/rnnoise/`, which shipped without
that entry.

### Zstandard (ported to Rust)

The engine's compressor (`packages/gpu_engine/rust/native/compress`) is a
port of zstd **1.5.6** (`github.com/facebook/zstd`, tag `v1.5.6`, commit
`794ea1b`) — its level-9 compressor and its decoder, writing the frames
the C wrote byte for byte. **BSD 3-Clause** — the text is the crate's
`LICENSE`, bundled at `assets/licenses/LICENSE-zstd.txt` and shown in the
app's About ▸ licenses screen (a binary must reproduce the notice). Until
the connection round (2026-11-08) the C amalgamation it was ported from
was vendored at `packages/qa_native/src/third_party/zstd/`, with the same
`LICENSE`; the crate's `lib.rs` keeps how it was made.

### libwebp (compiled from C)

The lossy WebP encoder of the engine's `image_encode` crate
(`packages/gpu_engine/rust/native/image_encode/libwebp`): libwebp
**1.6.0** (`chromium.googlesource.com/webm/libwebp`), from the release
tarball `libwebp-1.6.0.tar.gz`, SHA-256
`e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564` —
the encoder half unchanged (`src/enc`, `src/dsp` without its MIPS files,
`src/utils`, `src/webp`, `sharpyuv` and the decoder's headers the encoder
includes; `README.anicel.md` beside it says so). The crate's `build.rs`
compiles it with each target's C compiler — the one C the engine compiles
(I-214-Q2 = 1, 유저 2026-12-10). **BSD-3-Clause** (Google) with Google's
**Additional IP Rights Grant (Patents)** — the texts are the folder's
`COPYING` and `PATENTS`, bundled at `assets/licenses/LICENSE-libwebp.txt`
and `assets/licenses/PATENTS-libwebp.txt` and shown in the app's About ▸
licenses screen (a binary must reproduce the notice).

### fdlibm (ported to Dart)

`lib/src/core/alike_maths.dart` is a port of FreeBSD msun's `k_sin.c`,
`k_cos.c`, `e_rem_pio2.c`, `s_sin.c`, `s_cos.c` and `e_exp.c`, by way of
the `libm` crate **0.2.16** the GPU engine calls — a sine, a cosine and an
exponential the same to the last bit on every device. Sun Microsystems'
notices (1993, 2004: "freely granted, provided that this notice is
preserved") head the file, and are bundled at
`assets/licenses/LICENSE-fdlibm.txt` and shown in the app's About ▸
licenses screen.

> When native third-party sources are vendored into `native/` (or into a
> platform plugin package), each one gets an entry here with: what it is,
> where it came from, its version/commit, and its license text or a path
> to it. A component whose license requires a notice in shipped binaries
> must also appear in the app's about/licenses screen.

## Downloaded native binaries

### PDFium

Chromium's PDF rendering engine. Its upstream `LICENSE` carries a
**BSD 3-Clause notice followed by the Apache License 2.0**; the full
text is bundled at `assets/licenses/LICENSE-PDFium.txt` and surfaced in
the app's About ▸ licenses screen (binary redistribution requires the
notice to ship). Not vendored:
the `pdfrx` package's build hook downloads prebuilt binaries at build
time — `pdfium.dll` / `libpdfium.so` / `libpdfium.dylib` from
`github.com/bblanchon/pdfium-binaries` releases (Android, Windows,
Linux, macOS), and an XCFramework from
`github.com/espresso3389/pdfium-xcframework` (iOS/macOS via
CocoaPods/SwiftPM) — and bundles them with the app. The pinned release
tag lives in the `pdfium_dart`/`pdfium_flutter` package versions in
`pubspec.lock`. License text:
<https://pdfium.googlesource.com/pdfium/+/main/LICENSE>. The pdfrx
packages themselves are MIT (covered by the pub-packages section
above).

### DirectX Shader Compiler

Microsoft's shader compiler — `dxcompiler.dll`, which the GPU engine
compiles its DX12 shaders with (gpu-engine-feasibility-Q4 · Q5), ships
beside the engine on Windows (x64 and ARM64). Not vendored: the engine's
`packages/gpu_engine/rust/build.rs` downloads the release zip
`dxc_2026_09_29.zip` (v1.9.2609) from
`github.com/microsoft/DirectXShaderCompiler` releases — the zip's and
each DLL's SHA-256 pinned there — and the build hook bundles the DLL.
The zip ships three licence texts and does not say which file each
covers: **the LLVM Release License (University of Illinois/NCSA), an
MIT License (© Microsoft Corporation) and the Microsoft Software
License Terms for the DirectX Shader Compiler**. All three are bundled
as the zip has them, at `assets/licenses/LICENSE-DXC-LLVM.txt`,
`LICENSE-DXC-MIT.txt` and `LICENSE-DXC-MS.txt`, and surfaced together in
the app's About ▸ licenses screen; `build.rs` pins each text's digest, so
a newer zip with other texts fails the build until they are bundled.
The DLL itself is read as under the LLVM licence, as Microsoft labels its
NuGet package of it, and the Microsoft terms as the closed-source
`dxil.dll`'s, which the app does not ship — so the three texts are its
notice and no agreement to the terms is asked (유저 2026-11-07,
gpu-engine-feasibility-Q6).

### FFmpeg (ProRes decoder)

FFmpeg 9.1's libavcodec and libavutil, built for the app with the ProRes
decoder alone — `avcodec_anicel-63.dll` and `avutil_anicel-61.dll` on
Windows x64 and arm64, `libavcodec_anicel.so` and `libavutil_anicel.so` on Android
arm64 — which the GPU engine loads while the app runs to read Apple ProRes
movies, and which ship beside it. **GNU Lesser General Public License
version 2.1 or later**; no GPL or nonfree part is enabled. Not vendored:
`packages/gpu_engine/rust/native/video/build.rs` downloads
`anicel-ffmpeg-9.1-prores-r2.zip` from the app's own GitHub release
`ffmpeg-9.1-r2` — the zip's and each library's SHA-256 pinned there — and
the build hook bundles the target's two. The same release carries the
unmodified upstream source (`ffmpeg-9.1.tar.xz` with its signature) and the
scripts they were built with. FFmpeg's `COPYING.LGPLv2.1` from the zip is
bundled at `assets/licenses/LICENSE-FFmpeg-LGPL-2.1.txt` (its digest pinned
in `build.rs`) and shown in the app's About ▸ licenses screen after
`assets/licenses/NOTICE-FFmpeg.txt`, which names the release and gives the
Independent JPEG Group's credit for the libjpeg IDCT (`jrevdct.c`) the
decoder is built with.

## Sheet layouts read from other applications

### The XDTS Viewer's timesheets

`lib/src/models/xdts_viewer_sheet.dart` holds the numbers the XDTS Viewer
lays its four timesheets out by — A3 6 seconds, B4 6 seconds, B4 3 seconds
and Ponoc 6 seconds — read off its **v1.3.0** release's
`xdts_viewer_resources/xsheettemplates/*.ini`
(`github.com/opentoonz/xdts_viewer`). The A3 and the B4 3-second sheets'
info boxes are OpenToonz's presets of the same sheets
(`github.com/opentoonz/opentoonz`, `stuff/library/xsheetpdfpresets/`). No
file and no code of either is copied or bundled: the numbers are kept, and
the sheets are drawn by our own code. Both projects are under the **BSD
3-Clause License**:

- XDTS Viewer — Copyright (c) 2023-2026 Shun Iwasawa; Copyright (c) 2026
  the respective contributors.
- OpenToonz — Copyright (c) 2016 - 2026, DWANGO Co., Ltd.; Copyright (c)
  2016 - 2026, the respective contributors.

The sheets are named after the viewer they lay out as (「XDTS Viewer B4
3초」, I-201) to say which sheet each one is. Neither project endorses,
certifies or is affiliated with Anicel.

## Assets

### Bundled fonts (`assets/fonts/`)

Four OFL families ship. Two are **the app's own** (유저 확정 2026-08-28):
BIZ UDPGothic draws Japanese, Latin, French accents and kanji; 나눔고딕 draws
Hangul behind it. The conte PDF embeds the same two into exported files
(2026-09-25; it used to ship M PLUS 1p and IBM Plex Sans KR for that). The
other two draw the Chinese UIs in front of those two — Noto Sans SC the
Simplified one (유저 2026-11-05), Noto Sans TC the Traditional one (유저
2026-12-20, I-230-Q1) — and stand behind them in every other UI and in the
conte and its PDF, for a letter neither has (유저 2026-11-08).

All are licensed under the **SIL Open Font License 1.1** (OFL), obtained
from the Google Fonts collection (`github.com/google/fonts`, `ofl/` tree):

| File | Family | Copyright | Role |
| --- | --- | --- | --- |
| `BIZUDPGothic-Regular.ttf` | BIZ UDPGothic | The BIZ UDGothic Project Authors | 앱 UI · 콘티 PDF |
| `BIZUDPGothic-Bold.ttf` | BIZ UDPGothic | The BIZ UDGothic Project Authors | 앱 UI · 콘티 PDF |
| `NanumGothic-Regular.ttf` | Nanum Gothic | NHN Corporation | 앱 UI · 콘티 PDF |
| `NanumGothic-Bold.ttf` | Nanum Gothic | NHN Corporation | 앱 UI · 콘티 PDF |
| `NotoSansSC-Regular.ttf` | Noto Sans SC | Adobe (Reserved Font Name 'Source') | 중국어(간체) 앱 UI · 콘티 PDF |
| `NotoSansSC-Bold.ttf` | Noto Sans SC | Adobe (Reserved Font Name 'Source') | 중국어(간체) 앱 UI · 콘티 PDF |
| `NotoSansTC-Regular.ttf` | Noto Sans TC | Adobe (Reserved Font Name 'Source') | 중국어(번체) 앱 UI · 콘티 PDF |
| `NotoSansTC-Bold.ttf` | Noto Sans TC | Adobe (Reserved Font Name 'Source') | 중국어(번체) 앱 UI · 콘티 PDF |

**The two `BIZUDPGothic-*.ttf` files are a modified version**: U+007E is taken
out of their cmaps, so that 나눔고딕 draws the keyboard's `~` in the middle of a
line (유저 2026-11-01, F-524-Q1) — the glyphs and every other table are as
obtained. BIZ UDPGothic declares no reserved font name.

`NotoSansSC-Regular.ttf` and `NotoSansSC-Bold.ttf` are Google Fonts' fixed
weights 400 and 700 of the family, as served from `fonts.gstatic.com` (v41),
renamed only; their license text is `OFL-NotoSansSC.txt`, the family's `OFL.txt`.
`NotoSansTC-Regular.ttf` and `NotoSansTC-Bold.ttf` are the same of Noto Sans TC
(v40), under the same copyright and license (`OFL-NotoSansTC.txt`).

`packages/gpu_engine/rust/testdata/NotoSansSC-Variable.ttf` is Google Fonts'
`NotoSansSC[wght].ttf`, renamed only, under the same license. It is the engine's
test fixture for a variable face and is not in the app's bundle.

The OFL permits bundling and embedding; the fonts remain under their own
license, and their reserved font names are not used for any derivative.
License text: <https://openfontlicense.org>.

Beyond those fonts the app ships no third-party artwork, brush files or
sound files. Sample/preset files sourced from other applications must
never be committed or bundled.
