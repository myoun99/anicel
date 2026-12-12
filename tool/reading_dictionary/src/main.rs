//! Bakes the dictionary native/reading carries (I-217): IPADIC's source,
//! slimmed to what a reading needs, built by lindera-dictionary and packed
//! into ONE zstd frame the crate includes.
//!
//!   cargo run --release -- <mecab-ipadic-2.7.0-20250920 dir> <work dir>
//!       <packages/gpu_engine/rust/native/reading/dictionary/ipadic.zst>
//!
//! 🗣️I-217-Q1 (유저 2026-12-12 「앱이 초안 + 손으로 고침」) and the download
//! allowed in chat the same day (「내려받아도되」): the source is
//! lindera.dev's mecab-ipadic-2.7.0-20250920.tar.gz, sha256
//! a7ba9f645ffe7094e56ae1c4a81d100df8fbb1e28bbe1792622e9728e162db3d (the pin
//! lindera-ipadic 7.4.1's build script holds), extracted by hand. ⛔No build
//! fetches it: 관제 2026-12-12 06:37 — a build that downloads stands still
//! when the site is down, and on every other machine it downloads unasked.
//! So the dictionary is baked here once and the result is kept in the
//! repository; lindera-ipadic's `embed-ipadic` is not used (its published
//! crate fetches a prebuilt zip from GitHub, which was not what was allowed).
//!
//! SLIM: a row keeps its surface, its two context ids, its cost and its
//! reading; the other details are written `*`. Segmenting reads the ids and
//! the costs alone, so the words cut and their readings are the original
//! dictionary's — measured over five lines, the same (2026-12-12) — and the
//! dictionary is 28.4 MB instead of 47.5 MB.

use std::fs;
use std::path::Path;

use lindera_dictionary::builder::DictionaryBuilder;
use lindera_dictionary::dictionary::metadata::Metadata;

/// The files a built dictionary is, in the order they are packed.
const FILES: [&str; 9] = [
    "char_def.bin",
    "matrix.mtx",
    "dict.trie",
    "dict.valsidx",
    "dict.vals",
    "dict.wordsidx",
    "dict.words",
    "unk.bin",
    "metadata.json",
];

/// The index of a row's reading among its 13 fields.
const READING: usize = 11;

fn slim(source: &Path, into: &Path) {
    fs::create_dir_all(into).unwrap();
    for entry in fs::read_dir(source).unwrap() {
        let path = entry.unwrap().path();
        let name = path.file_name().unwrap();
        if path.extension().is_some_and(|e| e == "csv") {
            let text = fs::read_to_string(&path).unwrap();
            let rows: Vec<String> = text
                .split('\n')
                .map(|row| {
                    let fields: Vec<&str> = row.split(',').collect();
                    if fields.len() != 13 {
                        assert!(row.trim().is_empty(), "a row of {} fields", fields.len());
                        return row.to_string();
                    }
                    let mut kept = fields[..4].to_vec();
                    kept.extend(["*"; 7]);
                    kept.extend([fields[READING], "*"]);
                    kept.join(",")
                })
                .collect();
            fs::write(into.join(name), rows.join("\n")).unwrap();
        } else if path.is_file() {
            fs::copy(&path, into.join(name)).unwrap();
        }
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let (source, work, out) = (Path::new(&args[1]), Path::new(&args[2]), Path::new(&args[3]));
    let (slimmed, built) = (work.join("slim"), work.join("built"));
    slim(source, &slimmed);
    let metadata = include_bytes!("../ipadic_metadata.json");
    DictionaryBuilder::new(Metadata::load(metadata).unwrap())
        .build_dictionary(&slimmed, &built)
        .unwrap();
    let mut packed = Vec::new();
    for name in FILES {
        let bytes = fs::read(built.join(name)).unwrap();
        packed.push(name.len() as u8);
        packed.extend(name.as_bytes());
        packed.extend((bytes.len() as u32).to_le_bytes());
        packed.extend(bytes);
    }
    let bound = compress::qa_zstd_compress_bound(packed.len() as i64) as usize;
    let mut frame = vec![0u8; bound];
    let size = compress::compress(&mut frame, &packed).unwrap();
    frame.truncate(size);
    fs::write(out, &frame).unwrap();
    println!("packed {} B, zstd {} B -> {}", packed.len(), frame.len(), out.display());
}
