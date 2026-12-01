//! anicel-fx check <folder>
//!   Checks <folder>/plugin.wgsl as Anicel does, and says why not where
//!   it would refuse it: file:line:column: reason.
//! anicel-fx pack <folder> [<file.anifx>]
//!   Checks it, then packs plugin.wgsl and plugin.json into <file.anifx> —
//!   by default <folder's name>.anifx here.
//!
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 PARK GUNWOO — this folder's LICENSE.

use std::path::{Path, PathBuf};
use std::process::ExitCode;

const USAGE: &str = "usage: anicel-fx check <folder>\n       anicel-fx pack <folder> [<file.anifx>]";

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let said = match args.iter().map(String::as_str).collect::<Vec<_>>()[..] {
        ["check", folder] => anicel_fx::check(Path::new(folder)).map(|_| format!("{folder}: ok")),
        ["pack", folder] => packed(Path::new(folder), &named_for(Path::new(folder))),
        ["pack", folder, file] => packed(Path::new(folder), Path::new(file)),
        _ => {
            eprintln!("{USAGE}");
            return ExitCode::from(2);
        }
    };
    match said {
        Ok(line) => {
            println!("{line}");
            ExitCode::SUCCESS
        }
        Err(why) => {
            eprintln!("{why}");
            ExitCode::FAILURE
        }
    }
}

/// `folder` packed into `file`.
fn packed(folder: &Path, file: &Path) -> Result<String, String> {
    let bytes = anicel_fx::pack(folder)?;
    std::fs::write(file, bytes).map_err(|error| format!("{}: {error}", file.display()))?;
    Ok(format!("{}", file.display()))
}

/// `<folder's name>.anifx`, here.
fn named_for(folder: &Path) -> PathBuf {
    let whole = std::path::absolute(folder).unwrap_or_else(|_| folder.to_path_buf());
    let name = whole.file_name().map_or("plugin".into(), |name| name.to_string_lossy());
    PathBuf::from(format!("{name}.anifx"))
}
