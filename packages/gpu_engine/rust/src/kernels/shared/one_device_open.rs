//! One place the crate asks a driver for a device, and within the wait
//! limit (card the-ui-isolate-still-waits-for-the-gpu-in-places, 관제
//! 2026-11-25 11:2x: the engine's open stood with no end where every wait
//! for the GPU fails by name at `WAIT_LIMIT`). The wait is the driver's own
//! call — wgpu 30.0.1 opens the device inside `Adapter::request_device`
//! and hands back a future that is ready already — so no test of behaviour
//! holds it open without a driver that never answers: this one reads the
//! sources (🗣️관제 2026-11-14 08:14: what a test could not pin, a scan pins).

use super::source_scan::sources;

/// What asks a driver for a device. Spelled in two halves, so this file is
/// not one.
const ASK: &str = concat!("request", "_device(");

/// Where the engine opens its device.
const HOME: &str = "device.rs";

/// The ask, whole: on a thread of its own, waited for till the limit
/// (`answered_within`).
const WITHIN: &str = concat!(
    "answered_within(WAIT_LIMIT, move || {\n            pollster::block_on(asked.",
    "request",
    "_device("
);

const FIX: &str = "a device is asked of its driver in device.rs alone, through `answered_within` \
                   at `WAIT_LIMIT`: a driver that never answers holds the call itself, with no \
                   end, where the open is to fail by name (`answered_within` has why)";

#[test]
fn a_device_is_asked_of_its_driver_in_one_place_and_within_the_limit() {
    let sources = sources();
    let asking: Vec<_> = sources.iter().filter(|(_, text)| text.contains(ASK)).map(|(file, _)| file.as_str()).collect();
    assert_eq!(asking, [HOME], "{FIX}");
    let home = &sources[HOME];
    assert_eq!((home.matches(ASK).count(), home.matches(WITHIN).count()), (1, 1), "{HOME}: {FIX}");
}
