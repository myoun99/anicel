//! A dialogue's reading, drafted (I-217): the words a line is cut into, and
//! for each one written with a kanji, how it is read, in hiragana.
//!
//! 🗣️I-217-Q1 (유저 2026-12-12 「앱이 초안 + 손으로 고침」, 「이름은 후리가나
//! 필요없고 대사만」): the timesheet writes a line in kana and the conte
//! sheet in kanji, both from the one SE block — the app drafts the kana and
//! a hand puts right what it got wrong. A DRAFT: IPADIC reads 二十歳
//! にじゅうさい and 一人 いちにん.
//!
//! The dictionary is IPADIC, slimmed and baked by tool/reading_dictionary
//! into ONE zstd frame this crate includes — no build fetches it (관제
//! 2026-12-12 06:37). It is unpacked the first time a line is read and
//! held until [release]: 28 MB while held, 55 ms to load (measured
//! 2026-12-12).

use std::borrow::Cow;
use std::sync::{Arc, Mutex};

use lindera_dictionary::dictionary::Dictionary;
use lindera_dictionary::dictionary::character_definition::CharacterDefinition;
use lindera_dictionary::dictionary::connection_cost_matrix::ConnectionCostMatrix;
use lindera_dictionary::dictionary::metadata::Metadata;
use lindera_dictionary::dictionary::prefix_dictionary::PrefixDictionary;
use lindera_dictionary::dictionary::unknown_dictionary::UnknownDictionary;
use lindera_dictionary::mode::Mode;
use lindera_segmenter::segmenter::Segmenter;

// Read so a build of this crate another checkout left in the shared target
// folder is built again here, never run as this one's (gpu_engine's
// kernels/shared/one_checkout.rs).
const _CHECKOUT: Option<&str> = option_env!("QA_CHECKOUT");

#[cfg(test)]
mod tests;

static BAKED: &[u8] = include_bytes!("../dictionary/ipadic.zst");

/// The segmenter while it is held — none till a line is first read, and
/// none again after [release].
static HELD: Mutex<Option<Arc<Segmenter>>> = Mutex::new(None);

/// The index of a word's reading among its details (IPADIC: the fields
/// after the surface, the ids and the cost).
const READING: usize = 7;

/// One word of a line: what is written, and — where it holds a kanji and
/// the dictionary knows it — how it is read, in hiragana.
#[derive(Debug, PartialEq, Eq)]
pub struct Word {
    pub surface: String,
    pub reading: Option<String>,
}

/// [line] cut into its words, each a kanji's with its reading drafted —
/// and put back together, the line: every character the segmenter passed
/// over is a word of its own, written as it is.
///
/// 🗣️F-707 (유저 2026-12-14): 「se블록 편집창의 읽기, 원본(대사)에서
/// 띄어쓰기 같은거 넣은거 다 동기화되있도록」. The segmenter reads as MeCab
/// does, its lattice passing over the spaces and line breaks, and gives no
/// token for them; a reading put together from the tokens alone lost every
/// one, and the timesheet wrote the line's glyphs out of their places.
/// ⛔Not `keep_whitespace`: it lays whitespace in the lattice, and the
/// words around it can be cut — and read — otherwise.
pub fn draft(line: &str) -> Vec<Word> {
    if line.is_empty() {
        return Vec::new();
    }
    let segmenter = held();
    let mut tokens = segmenter
        .segment(Cow::Borrowed(line))
        .expect("a baked dictionary segments any line");
    let mut words = Vec::with_capacity(tokens.len());
    let mut read_to = 0;
    for token in tokens.iter_mut() {
        if token.byte_start > read_to {
            words.push(as_written(&line[read_to..token.byte_start]));
        }
        read_to = token.byte_end;
        let surface = token.surface.to_string();
        let reading = if surface.chars().any(is_kanji) {
            token
                .details()
                .get(READING)
                .filter(|reading| **reading != "*")
                .map(|reading| hiragana(reading))
        } else {
            None
        };
        words.push(Word { surface, reading });
    }
    if read_to < line.len() {
        words.push(as_written(&line[read_to..]));
    }
    words
}

/// What the segmenter passed over, as a word written as it is.
fn as_written(skipped: &str) -> Word {
    Word {
        surface: skipped.to_string(),
        reading: None,
    }
}

/// Lets the dictionary go — read again from the baked frame the next time
/// a line is drafted.
pub fn release() {
    *HELD.lock().unwrap() = None;
}

/// Whether the dictionary is held now.
pub fn is_held() -> bool {
    HELD.lock().unwrap().is_some()
}

fn held() -> Arc<Segmenter> {
    let mut held = HELD.lock().unwrap();
    held.get_or_insert_with(|| Arc::new(Segmenter::new(Mode::Normal, unpack(), None)))
        .clone()
}

/// The baked frame, unpacked into the dictionary it was built as: each
/// file a name's length, the name, its length (u32, little-endian) and its
/// bytes, in tool/reading_dictionary's order.
fn unpack() -> Dictionary {
    // SAFETY: BAKED is a live static of its own length.
    let size = unsafe { compress::qa_zstd_decompressed_size(BAKED.as_ptr(), BAKED.len() as i64) };
    let mut packed = vec![0u8; usize::try_from(size).expect("the baked frame states its size")];
    compress::decompress(&mut packed, BAKED).expect("the baked frame decodes");
    let mut files = std::collections::HashMap::new();
    let mut at = 0;
    while at < packed.len() {
        let name_length = packed[at] as usize;
        let name = std::str::from_utf8(&packed[at + 1..at + 1 + name_length]).unwrap().to_string();
        at += 1 + name_length;
        let length = u32::from_le_bytes(packed[at..at + 4].try_into().unwrap()) as usize;
        at += 4;
        files.insert(name, packed[at..at + length].to_vec());
        at += length;
    }
    let mut take = |name: &str| files.remove(name).expect(name);
    Dictionary {
        prefix_dictionary: Arc::new(
            PrefixDictionary::load(
                take("dict.trie"),
                take("dict.valsidx"),
                take("dict.vals"),
                take("dict.wordsidx"),
                take("dict.words"),
            )
            .unwrap(),
        ),
        connection_cost_matrix: Arc::new(ConnectionCostMatrix::load(take("matrix.mtx")).unwrap()),
        character_definition: Arc::new(CharacterDefinition::load(&take("char_def.bin")).unwrap()),
        unknown_dictionary: Arc::new(UnknownDictionary::load(&take("unk.bin")).unwrap()),
        metadata: Arc::new(Metadata::load(&take("metadata.json")).unwrap()),
    }
}

/// Whether [c] is a kanji — the CJK ideographs, and the marks written in
/// their place (々 〆 ヶ).
fn is_kanji(c: char) -> bool {
    matches!(c, '\u{4E00}'..='\u{9FFF}' | '\u{3400}'..='\u{4DBF}' | '\u{F900}'..='\u{FAFF}'
        | '\u{20000}'..='\u{2FFFF}' | '々' | '〆' | 'ヶ')
}

/// [katakana] in hiragana: ァ..ヶ moved down by the blocks' distance; the
/// long-vowel mark and anything else as it is.
fn hiragana(katakana: &str) -> String {
    katakana
        .chars()
        .map(|c| match c {
            'ァ'..='ヶ' => char::from_u32(c as u32 - 0x60).unwrap(),
            _ => c,
        })
        .collect()
}

/// [line] (UTF-8, [line_length] bytes) drafted into [out]: each word its
/// surface, U+001F, its reading (empty where it has none), U+001E — the
/// bytes the whole draft takes, whether or not [out_capacity] held them (a
/// caller asks again with room enough), or -1 where [line] is not UTF-8.
///
/// # Safety
/// [line] holds [line_length] bytes; [out] is null or holds [out_capacity].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_reading_draft(
    line: *const u8,
    line_length: i64,
    out: *mut u8,
    out_capacity: i64,
) -> i64 {
    // SAFETY: the caller's contract.
    let bytes = unsafe { std::slice::from_raw_parts(line, line_length.max(0) as usize) };
    let Ok(line) = std::str::from_utf8(bytes) else {
        return -1;
    };
    let mut said = String::new();
    for word in draft(line) {
        said.push_str(&word.surface);
        said.push('\u{1F}');
        said.push_str(word.reading.as_deref().unwrap_or(""));
        said.push('\u{1E}');
    }
    if !out.is_null() && said.len() as i64 <= out_capacity {
        // SAFETY: the caller's contract, and the length just checked.
        unsafe { std::ptr::copy_nonoverlapping(said.as_ptr(), out, said.len()) };
    }
    said.len() as i64
}

/// [release], across the C boundary.
#[unsafe(no_mangle)]
pub extern "C" fn qa_reading_release() {
    release();
}
