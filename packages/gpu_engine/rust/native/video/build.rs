//! Fetches FFmpeg's ProRes decoder as the app bundles it — libavutil and
//! libavcodec built for the app with that one decoder, LGPL 2.1+ (관제
//! 2026-12-10, card a-prores-mov-does-not-open-on-windows), published with
//! their source on the app's GitHub release `ffmpeg-9.1-r2` (-Q4 = app-tag)
//! — checks each file against its pin, and puts the target's two where this
//! crate's tests load them (`decode/prores/library.rs`) and where the
//! engine's build takes them for the build hook (`links`: the engine's
//! build.rs reads `DEP_ANICEL_FFMPEG_DIR` and `DEP_ANICEL_FFMPEG_LIBRARIES`).
//!
//! A target they were not built for gets none, and its reader leaves every
//! ProRes movie to the OS: Windows on x64 and on arm64, and Android on arm64,
//! have them. ↩️r1 had no Windows on arm64 (r2, 관제 2026-12-10: MSVC's x64 →
//! arm64 cross build, with no assembly — FFmpeg has no arm64 ProRes DSP).
//!
//! ⚠️The engine's build.rs fetches DXC the same way. Two fetchers — a third
//! is the time to make them one.

use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

use sha2::{Digest, Sha256};

const ZIP_URL: &str = "https://github.com/myoun99/anicel/releases/download/ffmpeg-9.1-r2/anicel-ffmpeg-9.1-prores-r2.zip";
/// The zip's digest (1,834,406 bytes).
const ZIP_SHA256: &str = "224a7c454ace97b605b642beeefa6cc7c0ac9b13281324f78afd2ac6fa93850e";

/// Each target's two libraries in the zip, by the folder they lie in, each
/// with its digest — libavutil first, which libavcodec needs.
const LIBRARIES: [(&str, &str, &str, [(&str, &str); 2]); 3] = [
    (
        "windows",
        "x86_64",
        "windows-x64",
        [
            ("avutil_anicel-61.dll", "596d3e22828222801c0db4e9116d8d3f6e5dd145276aedd3fb6f43abc8e78248"),
            ("avcodec_anicel-63.dll", "ccef79e93d9fd3342fb791eb3d645ab8d305e900de0a2886212e4ba211d69ea4"),
        ],
    ),
    (
        "windows",
        "aarch64",
        "windows-arm64",
        [
            ("avutil_anicel-61.dll", "bb06a18a6fe33a09a03265a002b0867444e8f66586bf42ca0ade9c0f2ae5db8b"),
            ("avcodec_anicel-63.dll", "6345c2be4a2a5325e41b66930882afc87ac02c760adcdfbae014674260c80d1f"),
        ],
    ),
    (
        "android",
        "aarch64",
        "android-arm64",
        [
            ("libavutil_anicel.so", "83646388cc59f302f10f82da889e45320d18be7741d0b9d16248eb1be3a33dcb"),
            ("libavcodec_anicel.so", "6311ffa801e6ce8fb4ffa477173c05e303f880b2e439e323004b8ccf8d84a7f4"),
        ],
    ),
];

/// The licence text the zip ships, with the digest of its text with the
/// carriage returns taken out — the bytes git keeps of a text file. The app
/// shows it (assets/licenses/LICENSE-FFmpeg-LGPL-2.1.txt, held to this
/// digest by test/every_dll_the_engine_ships_is_noticed_test.dart).
const LICENCE: (&str, &str) = ("COPYING.LGPLv2.1", "246041b6ecf9bc32d718a62c57877c78b5eb397b6467e74ed7ae2626ab189c30");

fn digest(bytes: &[u8]) -> String {
    Sha256::digest(bytes).iter().map(|byte| format!("{byte:02x}")).collect()
}

fn sha256(path: &Path) -> Option<String> {
    Some(digest(&fs::read(path).ok()?))
}

fn check(path: &Path, pinned: &str) {
    assert_eq!(sha256(path).as_deref(), Some(pinned), "{} is not the pinned file", path.display());
}

fn check_text(path: &Path, pinned: &str) {
    let bytes = fs::read(path).unwrap_or_else(|error| panic!("{}: {error}", path.display()));
    let text: Vec<u8> = bytes.into_iter().filter(|&byte| byte != b'\r').collect();
    assert_eq!(digest(&text), pinned, "{} is not the pinned licence text", path.display());
}

fn run(command: &mut Command) {
    let status = command.status().unwrap_or_else(|error| panic!("{command:?}: {error}"));
    assert!(status.success(), "{command:?}: {status}");
}

/// curl as the host has it: Windows 10's own on Windows — a shell's PATH
/// may put another first — and the PATH's elsewhere (an Android build on a
/// Linux runner).
fn curl() -> Command {
    if cfg!(windows) { windows_tool("curl.exe") } else { Command::new("curl") }
}

fn windows_tool(name: &str) -> Command {
    let root = env::var("SystemRoot").expect("SystemRoot");
    Command::new(Path::new(&root).join("System32").join(name))
}

/// `members` of `zip` into `folder`, each by its path in the zip: Windows'
/// own tar reads a zip (Git Bash's GNU tar cannot), and elsewhere unzip.
fn extract(zip: &Path, members: &[String], folder: &Path) {
    if cfg!(windows) {
        run(windows_tool("tar.exe").arg("-xf").arg(zip).arg("-C").arg(folder).args(members));
    } else {
        run(Command::new("unzip").args(["-o", "-q"]).arg(zip).args(members).arg("-d").arg(folder));
    }
}

/// The zip, kept once for this user outside every checkout and target
/// folder, as DXC's is: the pin says whether it is the one, wherever it
/// lies.
fn cached_zip() -> PathBuf {
    let home = if cfg!(windows) {
        PathBuf::from(env::var("LOCALAPPDATA").expect("LOCALAPPDATA"))
    } else {
        env::var_os("XDG_CACHE_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from(env::var("HOME").expect("HOME")).join(".cache"))
    };
    home.join("anicel-build").join("ffmpeg").join(format!("{ZIP_SHA256}.zip"))
}

/// The pinned zip at `zip`, fetched there unless it already is — beside it
/// under this process's name first, so a build reading `zip` never sees
/// half of one.
fn fetched(zip: &Path) {
    if sha256(zip).as_deref() == Some(ZIP_SHA256) {
        return;
    }
    fs::create_dir_all(zip.parent().unwrap()).expect("make the FFmpeg cache's folder");
    let part = zip.with_extension(format!("part-{}", std::process::id()));
    run(curl().args(["-sSfL", "--retry", "3", "-o"]).arg(&part).arg(ZIP_URL));
    check(&part, ZIP_SHA256);
    if fs::rename(&part, zip).is_err() {
        // Another build's fetch got there first and is being read.
        check(zip, ZIP_SHA256);
        let _ = fs::remove_file(&part);
    }
}

fn main() {
    println!("cargo::rerun-if-changed=build.rs");
    println!("cargo::rustc-check-cfg=cfg(ffmpeg)");
    let os = env::var("CARGO_CFG_TARGET_OS").expect("CARGO_CFG_TARGET_OS");
    let arch = env::var("CARGO_CFG_TARGET_ARCH").expect("CARGO_CFG_TARGET_ARCH");
    let Some((.., folder, files)) = LIBRARIES.iter().find(|(o, a, ..)| *o == os && *a == arch) else { return };
    let out = PathBuf::from(env::var("OUT_DIR").expect("OUT_DIR")).join("ffmpeg");
    let pinned = |(file, sha): &(&str, &str)| sha256(&out.join(file)).as_deref() == Some(*sha);
    if !files.iter().all(pinned) {
        let zip = cached_zip();
        fetched(&zip);
        fs::create_dir_all(&out).expect("make the FFmpeg folder");
        let members: Vec<String> =
            files.iter().map(|(file, _)| format!("{folder}/{file}")).chain([LICENCE.0.to_owned()]).collect();
        extract(&zip, &members, &out);
        for (file, sha) in files {
            let _ = fs::remove_file(out.join(file));
            fs::rename(out.join(folder).join(file), out.join(file)).expect("move a library out of the zip's folders");
            check(&out.join(file), sha);
        }
        let _ = fs::remove_dir(out.join(folder));
        check_text(&out.join(LICENCE.0), LICENCE.1);
    }
    for (file, _) in files {
        println!("cargo::rerun-if-changed={}", out.join(file).display());
    }
    println!("cargo::rustc-cfg=ffmpeg");
    println!("cargo::rustc-env=VIDEO_FFMPEG={}", out.display());
    println!("cargo::metadata=dir={}", out.display());
    let names: Vec<&str> = files.iter().map(|(file, _)| *file).collect();
    println!("cargo::metadata=libraries={}", names.join(","));
}
