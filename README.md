# Anicel

![Anicel: a cut being drawn, with its layers and frames below](docs/anicel.webp)

**Hand-drawn animation, from storyboard to compositing, in one file.**

No more timesheets by hand: change a drawing and the timesheet records it on
the spot. Cuts of different sizes in one project. Storyboard and key animation
in one program. The same file opens on Windows, macOS, iPad, iPhone, Android
and Linux — free, with no account, and it works offline.

[Website](https://myoun99.github.io/anicel-site/) — in English, 日本語, 한국어,
Français and 中文.

## Get it

| | |
| --- | --- |
| iPad · iPhone | App Store |
| Mac | Mac App Store, or a .zip |
| Windows | [Microsoft Store](https://apps.microsoft.com/detail/9N23RV5H7F6S), or a .zip |
| Android | an .apk, or the Google Play test |
| Linux | a .tar.gz |

Every way in is on the website's [download section](https://myoun99.github.io/anicel-site/#download).

## Learn it

- The guide: [English](https://myoun99.github.io/anicel-site/guide/#/en/) ·
  [日本語](https://myoun99.github.io/anicel-site/guide/#/ja/) ·
  [한국어](https://myoun99.github.io/anicel-site/guide/#/ko/) ·
  [Français](https://myoun99.github.io/anicel-site/guide/#/fr/) ·
  [中文](https://myoun99.github.io/anicel-site/guide/#/zhHans/)
- [What's new](https://myoun99.github.io/anicel-site/updates.html), build by build

## Tell us

Use **Send Feedback** in the app (⚙ Settings), or the forms under
[Send feedback](https://myoun99.github.io/anicel-site/#feedback) on the
website. Issues are off on this repository.

## Make FX plugins

New effects can be added as plug-ins: one WGSL compute shader and what it says
of itself, packed into an `.anifx`, run on the GPU of every device Anicel runs
on. The SDK — the `anicel-fx` command that checks and packs a plug-in, seven
examples and the spec — is [myoun99/anicel-fx-sdk](https://github.com/myoun99/anicel-fx-sdk),
under the MIT license; the guide's [Making FX plugins](https://myoun99.github.io/anicel-site/guide/#/en/fx-plugins)
walks through it.

## License

**License: all rights reserved.** This repository is public so the source
can be read and so CI can build it on every platform — that is not a
grant of rights. See [LICENSE](LICENSE) and [THIRD_PARTY.md](THIRD_PARTY.md).
The FX plugin SDK is a separate repository under its own MIT license.

## Color space

Anicel's working color space is **sRGB** — every brush, fill and
composite treats its 8-bit RGBA bytes as sRGB, matching the drawing
stage of professional 2D pipelines (TVPaint/CSP); delivery color
conversion (Rec.709, DCI-P3, ACES) belongs to the downstream
compositing step. Exported PNG sequences are tagged with the standard
`sRGB`/`gAMA`/`cHRM` chunks so other tools interpret the colors
identically instead of guessing.
