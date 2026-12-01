use std::path::PathBuf;

use fx_wgsl::Frame;

use crate::{DESCRIPTION, SOURCE, check, pack, zip};

/// This crate's folder in the checkout the test runs in, read when it runs
/// (gpu_engine's kernels/shared/one_checkout.rs).
fn crate_dir() -> PathBuf {
    PathBuf::from(std::env::var("CARGO_MANIFEST_DIR").expect("cargo runs the test"))
}

/// The SDK's examples, each a plugin's folder.
fn examples() -> Vec<PathBuf> {
    let folder = crate_dir().join("examples");
    let mut found: Vec<PathBuf> = std::fs::read_dir(&folder)
        .expect("the examples")
        .map(|entry| entry.expect("an example").path())
        .collect();
    found.sort();
    found
}

fn example(name: &str) -> PathBuf {
    crate_dir().join("examples").join(name)
}

/// The packed Shadow the app's own test opens (test/services/fx_plugins/
/// an_sdk_example_opens_as_the_app_reads_it_test.dart): what the command
/// packs is what the app reads.
const SHADOW_FILE: &str = "../../../../../test/fixtures/fx/shadow.anifx";

#[test]
fn every_example_is_checked_clean_and_says_what_it_is() {
    let names: Vec<_> = examples().iter().map(|e| e.file_name().unwrap().to_string_lossy().into_owned()).collect();
    assert_eq!(names, ["blur", "invert", "layer", "shadow"]);
    for folder in examples() {
        check(&folder).unwrap_or_else(|why| panic!("{why}"));
        assert!(folder.join(DESCRIPTION).is_file(), "{}", folder.display());
        // As git hands it to every checkout (.gitattributes): packed with
        // CRLF, an example parts from the file the app's test opens.
        for file in [SOURCE, DESCRIPTION] {
            let path = folder.join(file);
            let bytes = std::fs::read(&path).unwrap_or_else(|error| panic!("{}: {error}", path.display()));
            assert!(!bytes.contains(&b'\r'), "{}: CRLF — .gitattributes keeps the examples LF", path.display());
        }
    }
}

#[test]
fn a_refusal_is_the_apps_own_at_its_place_in_the_file() {
    let room = room("refused");
    let source = "fn anicel_reach() -> u32 {\n  return 0u;\n}\n\n@compute @workgroup_size(8, 8)\nfn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {\n  let half = 0.5;\n}\n";
    std::fs::write(room.join(SOURCE), source).unwrap();
    let refusal = fx_wgsl::open(source).err().expect("a float is refused");
    assert_ne!(refusal.line, 0, "the check names the place");
    let said = check(&room).expect_err("refused");
    assert_eq!(said, format!("{}:{}:{}: {}", room.join(SOURCE).display(), refusal.line, refusal.column, refusal.why));
}

#[test]
fn a_shader_the_check_refuses_is_not_packed() {
    let room = room("unpacked");
    std::fs::write(room.join(SOURCE), "fn anicel_reach() -> f32 { return 0.5; }\n").unwrap();
    std::fs::copy(example("invert").join(DESCRIPTION), room.join(DESCRIPTION)).unwrap();
    assert_eq!(pack(&room).err(), check(&room).err(), "refused in the check's words");
    assert!(pack(&room).is_err());
}

#[test]
fn a_folder_without_its_description_is_not_packed() {
    let room = room("undescribed");
    std::fs::copy(example("invert").join(SOURCE), room.join(SOURCE)).unwrap();
    let said = pack(&room).expect_err("no description");
    assert!(said.starts_with(&room.join(DESCRIPTION).display().to_string()), "{said}");
}

/// Packed, the SDK's Shadow is the file the app's test opens, byte for
/// byte. When the example changes, pack it again:
/// `cargo run -p anicel-fx -- pack native/anicel_fx/examples/shadow
/// ../../../test/fixtures/fx/shadow.anifx`, in packages/gpu_engine/rust.
#[test]
fn the_packed_shadow_is_the_file_the_app_opens() {
    let file = crate_dir().join(SHADOW_FILE);
    let kept = std::fs::read(&file).unwrap_or_else(|error| panic!("{}: {error}", file.display()));
    assert!(pack(&example("shadow")).unwrap() == kept, "pack the example again (this test says how)");
}

#[test]
fn a_zip_is_its_entries_stored_with_their_checksums() {
    let bytes = zip(&[("a.txt", b"hi"), ("b", b"")]);
    // An entry: its header, its name, its bytes as they are.
    assert_eq!(&bytes[0..4], &[0x50, 0x4b, 0x03, 0x04]);
    assert_eq!(u16::from_le_bytes([bytes[8], bytes[9]]), 0, "stored");
    assert_eq!(u32::from_le_bytes(bytes[14..18].try_into().unwrap()), crc32fast::hash(b"hi"));
    assert_eq!(&bytes[30..35], b"a.txt");
    assert_eq!(&bytes[35..37], b"hi");
    // The directory's end: two entries, where the directory starts.
    let end = bytes.len() - 22;
    assert_eq!(&bytes[end..end + 4], &[0x50, 0x4b, 0x05, 0x06]);
    assert_eq!(u16::from_le_bytes([bytes[end + 10], bytes[end + 11]]), 2);
    let start = u32::from_le_bytes(bytes[end + 16..end + 20].try_into().unwrap()) as usize;
    assert_eq!(&bytes[start..start + 4], &[0x50, 0x4b, 0x01, 0x02]);
    assert_eq!(zip(&[("a.txt", b"hi"), ("b", b"")]), bytes, "no clock in it");
}

/// The Shadow example run as the app's CPU runs it: an opaque red pixel
/// at (0, 0), moved 2 across and 1 down in black at 0.6.
#[test]
fn the_shadow_draws_the_picture_over_its_moved_alpha() {
    let source = check(&example("shadow")).unwrap();
    let kernel = fx_wgsl::open(&source).unwrap();
    let mut input = vec![0u32; 16];
    input[0] = 0xff00_00ff;
    let black = (0.6f64 * 65535.0).round() as i32;
    let values = [[2 << 16, 0, 0, 0], [1 << 16, 0, 0, 0], [0, 0, 0, black]];
    let frame = |scale_q16: i32| Frame {
        out_origin: [0, 0],
        out_size: [4, 4],
        in_origin: [0, 0],
        in_size: [4, 4],
        frame: 0,
        time_q16: 0,
        rate_q16: 24 << 16,
        scale_q16,
        fuel: 1 << 20,
        input: &input,
        rows: &[],
        values: &values,
    };
    let mut output = vec![0u32; 16];
    kernel.render(&frame(1 << 16), &mut output).unwrap();
    let mut drawn = vec![0u32; 16];
    drawn[0] = 0xff00_00ff;
    // 0.6 of 255 is 153: the shadow's alpha where the picture's was 255.
    drawn[4 + 2] = 153 << 24;
    assert_eq!(output, drawn);
    assert_eq!(kernel.reach(&frame(1 << 16)), Ok(2), "as far as it moves");
    assert_eq!(kernel.reach(&frame(1 << 15)), Ok(1), "in output pixels: half the canvas's at half its scale");
}

/// A folder of this test's own, empty.
fn room(name: &str) -> PathBuf {
    let room = std::env::temp_dir().join(format!("anicel_fx_{name}_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&room);
    std::fs::create_dir_all(&room).unwrap();
    room
}
