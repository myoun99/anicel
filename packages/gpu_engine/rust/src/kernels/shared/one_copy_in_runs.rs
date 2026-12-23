//! One place a kernel encodes a buffer's bytes copied tile after tile
//! (card a-transform-drag-over-folder-rows-draws-a-frame-in-a-third-of-a-
//! second ③, 2026-12-02): `copied`, in `copies.rs`, which encodes those
//! that lie side by side as one. A loop that calls the encoder a tile
//! copies the same bytes — every test of what lands passes it — and pays a
//! call a tile for them, so this one reads the sources: the files that
//! call the encoder's copy themselves are the home and a ledger, each a
//! copy of one buffer's bytes that no tile's follows.

use super::source_scan::{assert_home_and_ledger, files_where};

/// The encoder's copy of a buffer's bytes. Spelled in two halves, so this
/// file is not one.
const CALL: &str = concat!("copy_buffer_", "to_buffer(");

/// Where tiles' copies are encoded.
const HOME: &str = "kernels/shared/copies.rs";

/// The files that call it for one copy, each with what it copies.
const LEDGER: [(&str, &str); 8] = [
    ("clock.rs", "the GPU's two stamps of a submit, to the buffer they are read off"),
    (
        "device.rs",
        "a buffer's bytes whole to the one the CPU maps (`Engine::staged`), and the tests of \
         what a device refuses",
    ),
    ("kernels/composite/mod.rs", "the rows of a mask a pass reads, one copy a pass"),
    ("kernels/dab/mix.rs", "a mixing book grown: the old one whole into the new"),
    ("kernels/mask/runs.rs", "a mask's offsets and its ends, each whole, side by side for one read"),
    (
        "kernels/shared/one_device_turn.rs",
        "the devices' turn's own test: a buffer whole to the one it reads",
    ),
    ("kernels/shared/paged.rs", "the rows of a selection a pass is given, one copy a pass"),
    ("uploads.rs", "the words a body puts on a buffer in its turn, one copy a put, and its tests"),
];

#[test]
fn a_kernel_copies_tile_after_tile_in_one_place() {
    let found = files_where("rs", |text| text.contains(CALL));
    assert_home_and_ledger(found, HOME, &LEDGER, "encode these with `shared::copied`");
}
