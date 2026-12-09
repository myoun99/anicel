//! The app's Dart tests open the fx SDK's plugins from a copy the app keeps
//! (test/fixtures/fx/sdk) — Dart reads no crate. The copy is the SDK's
//! sources at the tag the engine takes (Cargo.toml), byte for byte and
//! nothing else, and the Shadow the app's test opens
//! (test/fixtures/fx/shadow.anifx) is what that tag's `anicel-fx pack`
//! makes of its example.
//!
//! 🗣️유저 2026-12-09 the-fx-sdk-zip-has-no-public-path-Q1 「C」: the SDK's
//! repository owns its source; the app takes it pinned, so a copy of it here
//! is held to the pin, never edited.
//!
//! When the tag moves, write them again — in packages/gpu_engine/rust:
//! `FX_SDK_COPY=write bash ../../../tool/cargo_turn.sh test -p gpu_engine --lib sdk_copy`.

use std::path::{Path, PathBuf};

use fx_wgsl::sources::{EXAMPLES, FIXTURES, SHADOW};

/// The app's fx test fixtures, in the checkout that runs the test
/// (kernels/shared/one_checkout.rs).
fn fx_fixtures() -> PathBuf {
    let dir = std::env::var("CARGO_MANIFEST_DIR").expect("cargo runs the test");
    PathBuf::from(dir).join("../../../test/fixtures/fx")
}

/// The copy's every file as the tag has it: its path under the copy, and
/// its bytes.
fn the_sdks_sources() -> Vec<(String, Vec<u8>)> {
    let mut files = Vec::new();
    for example in EXAMPLES {
        for (file, text) in [(anicel_fx::SOURCE, example.wgsl), (anicel_fx::DESCRIPTION, example.json)] {
            files.push((format!("examples/{}/{file}", example.name), text.as_bytes().to_vec()));
        }
    }
    for (name, wgsl) in FIXTURES {
        files.push((format!("fixtures/{name}.wgsl"), wgsl.as_bytes().to_vec()));
    }
    files.sort();
    files
}

/// The tag's Shadow, packed by the tag's own command from a folder of its
/// two files.
fn the_sdks_shadow() -> Vec<u8> {
    let room = std::env::temp_dir().join(format!("anicel_fx_sdk_copy_{}", std::process::id()));
    std::fs::create_dir_all(&room).unwrap_or_else(|error| panic!("{}: {error}", room.display()));
    for (file, text) in [(anicel_fx::SOURCE, SHADOW.wgsl), (anicel_fx::DESCRIPTION, SHADOW.json)] {
        std::fs::write(room.join(file), text).unwrap_or_else(|error| panic!("{file}: {error}"));
    }
    let packed = anicel_fx::pack(&room).unwrap_or_else(|why| panic!("{why}"));
    let _ = std::fs::remove_dir_all(&room);
    packed
}

/// Every file under `folder`, by its path under it with `/` between.
fn files_under(folder: &Path) -> Vec<String> {
    let mut found = Vec::new();
    let mut folders = vec![folder.to_path_buf()];
    while let Some(here) = folders.pop() {
        for entry in std::fs::read_dir(&here).unwrap_or_else(|error| panic!("{}: {error}", here.display())) {
            let path = entry.expect("a listed entry").path();
            if path.is_dir() {
                folders.push(path);
            } else {
                let under = path.strip_prefix(folder).expect("listed under it");
                found.push(under.components().map(|c| c.as_os_str().to_string_lossy()).collect::<Vec<_>>().join("/"));
            }
        }
    }
    found.sort();
    found
}

/// The copy, written again from the tag — what this file's head says to run
/// when the tag moves.
fn write_them_again(root: &Path, sources: &[(String, Vec<u8>)]) {
    let copy = root.join("sdk");
    if copy.is_dir() {
        std::fs::remove_dir_all(&copy).unwrap_or_else(|error| panic!("{}: {error}", copy.display()));
    }
    for (path, bytes) in sources {
        let file = copy.join(path);
        std::fs::create_dir_all(file.parent().expect("under the copy")).expect("the copy's folder");
        std::fs::write(&file, bytes).unwrap_or_else(|error| panic!("{}: {error}", file.display()));
    }
}

#[test]
fn the_apps_copy_of_the_sdk_is_its_sources_at_the_tag() {
    let root = fx_fixtures();
    let sources = the_sdks_sources();
    if std::env::var("FX_SDK_COPY").as_deref() == Ok("write") {
        write_them_again(&root, &sources);
    }
    let names: Vec<_> = sources.iter().map(|(path, _)| path.clone()).collect();
    assert!(names.contains(&"examples/shadow/plugin.wgsl".to_owned()), "LIVENESS — {names:?}");
    let copy = root.join("sdk");
    assert_eq!(files_under(&copy), names, "write the copy again (this file's head says how)");
    for (path, bytes) in &sources {
        let file = copy.join(path);
        let kept = std::fs::read(&file).unwrap_or_else(|error| panic!("{}: {error}", file.display()));
        assert!(&kept == bytes, "{path} is not the tag's — write the copy again (this file's head says how)");
    }
}

#[test]
fn the_shadow_the_apps_test_opens_is_the_tags_pack_of_its_example() {
    let file = fx_fixtures().join("shadow.anifx");
    if std::env::var("FX_SDK_COPY").as_deref() == Ok("write") {
        std::fs::write(&file, the_sdks_shadow()).unwrap_or_else(|error| panic!("{}: {error}", file.display()));
    }
    let kept = std::fs::read(&file).unwrap_or_else(|error| panic!("{}: {error}", file.display()));
    assert!(kept == the_sdks_shadow(), "pack it again (this file's head says how)");
}
