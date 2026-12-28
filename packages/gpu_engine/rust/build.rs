//! Fetches the one DXC the engine compiles DX12 shaders with, checks it
//! against the pin below, and puts dxcompiler.dll where the engine's tests
//! and the build hook take it (gpu-engine-feasibility-Q4 · Q5, 유저
//! 2026-11-05: 「DXC 로 바꾼다」 · 「GitHub 릴리스 zip 을 받는다」).
//!
//! ⛔No other source and no fallback: not the build machine's Windows SDK
//! copy, whose version moves with every SDK update (관제 2026-11-05), and a
//! missing or mismatched file fails the build rather than leaving the
//! engine on FXC.
//!
//! It also hands the build hook FFmpeg's libraries, which the video crate's
//! build.rs fetches (`ffmpeg_for_the_hook`), and says how a Mac's engine is
//! bound to CoreAudio (`core_audio_as_the_mac_has_it`).

use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

use sha2::{Digest, Sha256};

/// DirectXShaderCompiler v1.9.2609, the latest stable release on
/// 2026-11-05. From v1.8.2505 dxcompiler.dll validates inside itself and
/// never looks for a dxil.dll (that release's notes), so none is shipped
/// and none on the PC can change what it does.
const ZIP_URL: &str = "https://github.com/microsoft/DirectXShaderCompiler/releases/download/v1.9.2609/dxc_2026_09_29.zip";
/// GitHub's digest of that asset (32,287,592 bytes).
const ZIP_SHA256: &str = "ad31b1fc8443175d204f77a611fdb3ef2ec42759bdc2f1167368de24a4a7e7f1";
/// The dxcompiler.dll in it for each Windows architecture the engine
/// builds for — Microsoft-signed, version 1.9.2609.5. The zip ships it
/// beside the three licence texts below, which the app shows with it.
const DLLS: [(&str, &str, &str); 2] = [
    (
        "x86_64",
        "bin/x64/dxcompiler.dll",
        "0689e2fee0a1c9df8662a59680469f24e2a3ad7ce6bbbcc9284f7a83172bfc59",
    ),
    (
        "aarch64",
        "bin/arm64/dxcompiler.dll",
        "ec234595c270a908da183eb04f1f5a1a667d3ce81e69f5bc55370503dab48373",
    ),
];

/// Every licence text the zip ships, each with the digest of its text
/// with the carriage returns taken out — the bytes git keeps of a text
/// file. Which file each one covers the zip does not say (nor do the
/// release's notes), so the app's About ▸ licenses shows all three
/// (assets/licenses/LICENSE-DXC-*.txt, held to these digests by
/// test/every_dll_the_engine_ships_is_noticed_test.dart): a zip pinned
/// above with other texts fails here until they are shown.
///
/// The DLL itself is read as under the LLVM licence, as Microsoft labels
/// its NuGet package of it, and the Microsoft terms as the closed-source
/// `dxil.dll`'s, which the app does not ship: the three texts are its
/// notice, and no one is asked to agree to the terms (유저 2026-11-07,
/// gpu-engine-feasibility-Q6).
const LICENCES: [(&str, &str); 3] = [
    ("LICENSE-LLVM.txt", "b2551288a0381a79527d63c1590ae8bac98de4dafa1afd0702625d6e82524b85"),
    ("LICENCE-MIT.txt", "fd532481d828e13a0b13ccb598e02338a3617740675a862ee6bdc1541b68e93d"),
    ("LICENSE-MS.txt", "e249948c6c7b0007e90638ad749d0e89c84634dcc8c28436a52b8b2dbce4a31e"),
];

/// Where the build hook asks for a copy (hook/build.dart).
const HOOK_DIR: &str = "GPU_ENGINE_DXC_OUT";

fn digest(bytes: &[u8]) -> String {
    Sha256::digest(bytes).iter().map(|byte| format!("{byte:02x}")).collect()
}

fn sha256(path: &Path) -> Option<String> {
    Some(digest(&fs::read(path).ok()?))
}

fn check(path: &Path, pinned: &str) {
    let found = sha256(path);
    assert_eq!(found.as_deref(), Some(pinned), "{} is not the pinned file", path.display());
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

/// curl and tar as Windows 10 and later ship them: a shell's PATH may put
/// another tar first (Git Bash's GNU tar), which cannot read a zip.
fn windows_tool(name: &str) -> Command {
    let root = env::var("SystemRoot").expect("SystemRoot");
    Command::new(Path::new(&root).join("System32").join(name))
}

/// The zip, kept once for this user outside every checkout and target
/// folder: each target folder fetched its own 32 MB — every lane's
/// worktree, whose build hook builds into its own, and every CI job (관제
/// 2026-11-07, gpu-engine-skeleton) — and the pin says whether it is the
/// one, wherever it lies.
fn cached_zip() -> PathBuf {
    let local = env::var("LOCALAPPDATA").expect("LOCALAPPDATA");
    Path::new(&local).join("anicel-build").join("dxc").join(format!("{ZIP_SHA256}.zip"))
}

/// The pinned zip at `zip`, fetched there unless it already is. A fetch
/// lands beside it under this process's name first, so a build reading
/// `zip` never sees half of one.
fn fetched(zip: &Path) {
    if sha256(zip).as_deref() == Some(ZIP_SHA256) {
        return;
    }
    fs::create_dir_all(zip.parent().unwrap()).expect("make the DXC cache's folder");
    let part = zip.with_extension(format!("part-{}", std::process::id()));
    run(windows_tool("curl.exe").args(["-sSfL", "--retry", "3", "-o"]).arg(&part).arg(ZIP_URL));
    check(&part, ZIP_SHA256);
    if fs::rename(&part, zip).is_err() {
        // Another build's fetch got there first and is being read.
        check(zip, ZIP_SHA256);
        let _ = fs::remove_file(&part);
    }
}

/// Where the build hook asks for FFmpeg's libraries (hook/build.dart).
const FFMPEG_HOOK_DIR: &str = "GPU_ENGINE_FFMPEG_OUT";

/// FFmpeg's libraries for the target — fetched and checked by the video
/// crate's build.rs, which names them in its `links` metadata, and none for
/// a target it pins none for — copied where the hook asks, which ships
/// them beside the engine (card a-prores-mov-does-not-open-on-windows).
fn ffmpeg_for_the_hook() {
    println!("cargo:rerun-if-env-changed={FFMPEG_HOOK_DIR}");
    let (Some(from), Some(names), Some(to)) = (
        env::var_os("DEP_ANICEL_FFMPEG_DIR"),
        env::var("DEP_ANICEL_FFMPEG_LIBRARIES").ok(),
        env::var_os(FFMPEG_HOOK_DIR),
    ) else {
        return;
    };
    let (from, to) = (PathBuf::from(from), PathBuf::from(to));
    fs::create_dir_all(&to).expect("make the hook's FFmpeg folder");
    for name in names.split(',') {
        let copy = to.join(name);
        fs::copy(from.join(name), &copy).expect("copy an FFmpeg library for the hook");
        println!("cargo:rerun-if-changed={}", copy.display());
    }
}

/// CoreAudio bound weakly on a Mac, so the engine opens on one that has not
/// all of it. cpal's recording of what the speakers play calls
/// AudioHardwareCreateProcessTap, which came with macOS 14.2; bound as every
/// other symbol is, it is looked for as the library opens, and a Mac before
/// that opened no engine — the public 1.0.0 with it (검증/맥 2026-12-29,
/// card the-mac-app-says-macos-12-and-three-of-its-libraries-say-13).
///
/// ⛔It makes an absent call open, not run: cpal makes it only for an input
/// stream on a device with no input, and native/audio_device asks a device
/// for its input's own config first, which such a device refuses.
/// tool/apple_opens_on_its_oldest.sh asks the built apps for the next one.
fn core_audio_as_the_mac_has_it() {
    if env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        println!("cargo:rustc-cdylib-link-arg=-Wl,-weak_framework,CoreAudio");
    }
}

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    println!("cargo:rerun-if-env-changed={HOOK_DIR}");
    ffmpeg_for_the_hook();
    core_audio_as_the_mac_has_it();
    if env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("windows") {
        return;
    }
    let arch = env::var("CARGO_CFG_TARGET_ARCH").expect("CARGO_CFG_TARGET_ARCH");
    let (_, member, pinned) = DLLS
        .iter()
        .find(|(dll_arch, ..)| *dll_arch == arch)
        .unwrap_or_else(|| panic!("no dxcompiler.dll is pinned for {arch}"));
    let out = PathBuf::from(env::var("OUT_DIR").expect("OUT_DIR"));
    let dll = out.join("dxcompiler.dll");
    if sha256(&dll).as_deref() != Some(pinned) {
        let zip = cached_zip();
        fetched(&zip);
        let licences = LICENCES.iter().map(|(name, _)| name);
        run(windows_tool("tar.exe").arg("-xf").arg(&zip).arg("-C").arg(&out).arg(member).args(licences));
        fs::rename(out.join(member), &dll).expect("move dxcompiler.dll out of the zip's folders");
        check(&dll, pinned);
        for (name, text) in LICENCES {
            check_text(&out.join(name), text);
        }
    }
    println!("cargo:rerun-if-changed={}", dll.display());
    println!("cargo:rustc-env=GPU_ENGINE_DXC={}", dll.display());
    if let Ok(dir) = env::var(HOOK_DIR) {
        let copy = PathBuf::from(dir).join("dxcompiler.dll");
        fs::create_dir_all(copy.parent().unwrap()).expect("make the hook's folder");
        fs::copy(&dll, &copy).expect("copy dxcompiler.dll for the hook");
        println!("cargo:rerun-if-changed={}", copy.display());
    }
}
