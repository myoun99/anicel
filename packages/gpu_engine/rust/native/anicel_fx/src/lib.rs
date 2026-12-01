//! The `anicel-fx` command's work: a plugin's folder checked by what
//! Anicel itself reads a plugin with (fx_wgsl — the same refusal, in the
//! same words), and packed into the `.anifx` Anicel opens.
//!
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 PARK GUNWOO — this folder's LICENSE.
//!
//! 🗣️유저 fx-plugin-sdk-publish-Q10 (2026-12-02, 「2번으로 가자」): the
//! SDK's check and pack are Rust a maker builds, on the source the app
//! checks with. ⛔The description (plugin.json) is checked by the app
//! alone, when the file is opened: its law is the app's
//! (lib/src/models/fx_plugin_description.dart), and a second reading of it
//! here would be a copy that parts from it.

// The checkout this crate is built from, different in each: a build that
// another checkout left in the shared target folder is built again here,
// never run as this one's (gpu_engine's kernels/shared/one_checkout.rs).
const _CHECKOUT: Option<&str> = option_env!("QA_CHECKOUT");

use std::path::Path;

/// Where an `.anifx` keeps the plugin's WGSL, and the folder it is packed
/// from (fx_plugin_bundle.dart, which reads both names).
pub const SOURCE: &str = "plugin.wgsl";

/// Where an `.anifx` keeps what the plugin says of itself.
pub const DESCRIPTION: &str = "plugin.json";

/// The plugin's WGSL in `folder`, checked: its text, or what the command
/// says of it — the app's own refusal, at the line and column it names.
pub fn check(folder: &Path) -> Result<String, String> {
    let path = folder.join(SOURCE);
    let source = text(&path)?;
    match fx_wgsl::open(&source) {
        Ok(_) => Ok(source),
        Err(refusal) if refusal.line == 0 => Err(format!("{}: {refusal}", path.display())),
        Err(refusal) => Err(format!("{}:{refusal}", path.display())),
    }
}

/// `folder` packed as an `.anifx`: its WGSL once [`check`] passes it, and
/// its description as it is.
pub fn pack(folder: &Path) -> Result<Vec<u8>, String> {
    let source = check(folder)?;
    let description = text(&folder.join(DESCRIPTION))?;
    Ok(zip(&[(SOURCE, source.as_bytes()), (DESCRIPTION, description.as_bytes())]))
}

/// A file's text — the app reads both files as UTF-8.
fn text(path: &Path) -> Result<String, String> {
    let bytes = std::fs::read(path).map_err(|error| format!("{}: {error}", path.display()))?;
    String::from_utf8(bytes).map_err(|_| format!("{}: not UTF-8", path.display()))
}

/// A zip of `entries`, each stored as it is: no compression, and the same
/// bytes for the same files on every machine — no clock is written (each
/// entry is dated 1980-01-01, the format's first day).
pub fn zip(entries: &[(&str, &[u8])]) -> Vec<u8> {
    const DATE: u16 = (1 << 5) | 1;
    let mut out = Vec::new();
    let mut central = Vec::new();
    for &(name, data) in entries {
        let offset = out.len() as u32;
        let crc = crc32fast::hash(data);
        let size = data.len() as u32;
        let head = |signature: u32| {
            let mut bytes = signature.to_le_bytes().to_vec();
            if signature == CENTRAL {
                bytes.extend(20u16.to_le_bytes());
            }
            for word in [10u16, 0, 0, 0, DATE] {
                bytes.extend(word.to_le_bytes());
            }
            for word in [crc, size, size] {
                bytes.extend(word.to_le_bytes());
            }
            bytes.extend((name.len() as u16).to_le_bytes());
            bytes.extend(0u16.to_le_bytes());
            bytes
        };
        out.extend(head(LOCAL));
        out.extend(name.as_bytes());
        out.extend(data);
        central.extend(head(CENTRAL));
        for word in [0u16, 0, 0] {
            central.extend(word.to_le_bytes());
        }
        central.extend(0u32.to_le_bytes());
        central.extend(offset.to_le_bytes());
        central.extend(name.as_bytes());
    }
    let start = out.len() as u32;
    let count = entries.len() as u16;
    out.extend(&central);
    out.extend(END.to_le_bytes());
    for word in [0u16, 0, count, count] {
        out.extend(word.to_le_bytes());
    }
    out.extend((central.len() as u32).to_le_bytes());
    out.extend(start.to_le_bytes());
    out.extend(0u16.to_le_bytes());
    out
}

/// The zip format's signatures: an entry's own header, its record in the
/// central directory, and the directory's end.
const LOCAL: u32 = 0x0403_4b50;
const CENTRAL: u32 = 0x0201_4b50;
const END: u32 = 0x0605_4b50;

#[cfg(test)]
mod tests;
