//! Compiles the encoder half of libwebp 1.6.0 (libwebp/, BSD 3-clause) for
//! the lossy WebP the export writes (유저 12-10, I-214-Q2 = 1: 「libwebp 를
//! 엔진에 넣는다」) — the one C the engine compiles.
//!
//! ⛔Not ported to Rust as the engine's other codecs were: a VP8 encoder is
//! the larger part of libwebp, and no Rust encoder of lossy WebP exists to
//! answer for it (I-214-Q2's why). The source is libwebp's own, as its
//! release tarball has it (libwebp/README.anicel.md) — `src/enc`,
//! `src/dsp` without the MIPS ones, `src/utils`, `sharpyuv`, and the
//! decoder's headers the encoder includes.
//!
//! Each target's own C compiler: a Windows build's MSVC, Xcode's clang, the
//! NDK's clang that the build hook hands over (native_toolchain_rust's
//! `CC_<target>`), a Linux runner's. The SIMD files compile for what the
//! target has without a flag (SSE2 on x86-64, NEON on arm64; SSE4.1 and
//! AVX2 where the compiler takes them unasked) and to nothing elsewhere —
//! libwebp picks among them as it runs (src/dsp/cpu.c).

use std::env;
use std::fs;
use std::path::{Path, PathBuf};

/// The folders whose C files make the encoder.
const FOLDERS: [&str; 4] = ["src/enc", "src/dsp", "src/utils", "sharpyuv"];

fn main() {
    let root = Path::new("libwebp");
    println!("cargo::rerun-if-changed=build.rs");
    println!("cargo::rerun-if-changed={}", root.display());
    let mut build = cc::Build::new();
    build.include(root).warnings(false).out_dir(objects_folder());
    for folder in FOLDERS {
        let mut files: Vec<_> = fs::read_dir(root.join(folder))
            .unwrap_or_else(|error| panic!("{folder}: {error}"))
            .map(|entry| entry.expect("a file of libwebp").path())
            .filter(|path| path.extension().is_some_and(|extension| extension == "c"))
            .collect();
        files.sort();
        build.files(files);
    }
    build.compile("webp_anicel");
}

/// OUT_DIR as the folder it is, past any link on its way — where the
/// objects are compiled to. The engine's build hook builds through a
/// junction in the checkout's `.dart_tool` (hook/target_link.dart), and in
/// a lane's worktree that path runs past the 259 characters cl.exe opens a
/// file by: libwebp's longest object came to 260 there and cl.exe failed
/// (저장, the Surface, 2026-12-10). The folder behind it is the trunk's
/// hook folder, a short way off — the way link.exe is held to as well
/// (`whyTheLinkCannotReach`).
fn objects_folder() -> PathBuf {
    let out = PathBuf::from(env::var_os("OUT_DIR").expect("cargo sets OUT_DIR"));
    let Ok(real) = fs::canonicalize(&out) else {
        return out;
    };
    // Windows answers its verbatim form (\?\C:\…); the drive's own path
    // is the one every compiler takes.
    match real.to_str().and_then(|path| path.strip_prefix(r"\?\")) {
        Some(path) if path.as_bytes().get(1) == Some(&b':') => PathBuf::from(path),
        _ => real,
    }
}
