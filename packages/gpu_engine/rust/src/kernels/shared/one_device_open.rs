//! One place each the crate asks a driver for its adapters and for a
//! device, and within the wait limit (card
//! the-ui-isolate-still-waits-for-the-gpu-in-places E1 · E3, 관제
//! 2026-11-25: the engine's open stood with no end where every wait for the
//! GPU fails by name at `WAIT_LIMIT`; an open's own is `open_limit`). The wait is the driver's own call —
//! wgpu 30.0.1 lists the adapters inside `Instance::enumerate_adapters` and
//! opens the device inside `Adapter::request_device`, each handing back a
//! future that is ready already — so no test of behaviour holds it open
//! without a driver that never answers: this one reads the sources
//! (🗣️관제 2026-11-14 08:14: what a test could not pin, a scan pins).

use super::source_scan::sources;

/// Each ask of a driver at the engine's open: what it calls, spelled in two
/// halves so this file is not one, the file that is its home, and the ask
/// whole there — on a thread of its own, waited for till the limit
/// (`answered_within`).
const ASKS: [(&str, &str, &str); 2] = [
    (
        concat!("enumerate", "_adapters("),
        "platform/mod.rs",
        concat!(
            "answered_within(open_limit(), move || {\n        pollster::block_on(asked.",
            "enumerate",
            "_adapters("
        ),
    ),
    (
        concat!("request", "_device("),
        "device.rs",
        concat!(
            "answered_within(open_limit(), move || {\n            pollster::block_on(asked.",
            "request",
            "_device("
        ),
    ),
];

const FIX: &str = "a driver is asked for its adapters in platform/mod.rs alone and for a device \
                   in device.rs alone, each through `answered_within` at `open_limit`: a driver \
                   that never answers holds the call itself, with no end, where the open is to \
                   fail by name (`answered_within` has why)";

#[test]
fn a_driver_is_asked_at_the_open_in_one_place_each_and_within_the_limit() {
    let sources = sources();
    for (ask, home, within) in ASKS {
        let asking: Vec<_> =
            sources.iter().filter(|(_, text)| text.contains(ask)).map(|(file, _)| file.as_str()).collect();
        assert_eq!(asking, [home], "{ask}: {FIX}");
        let text = &sources[home];
        assert_eq!((text.matches(ask).count(), text.matches(within).count()), (1, 1), "{home}: {FIX}");
    }
}
