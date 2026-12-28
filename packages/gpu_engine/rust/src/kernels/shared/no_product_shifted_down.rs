//! No shader shifts so many times a thing down by fewer than those are —
//! `(5 * part) >> 1u` (캔버스 베이스 2026-12-29). The Galaxy Tab's Adreno 740
//! shifts the number and not the product: five times it, halved, came out as
//! twice it, and three effects of a noise with other slopes than theirs
//! (📏메인PC 검증, clouds-of-noise-join-the-fx-list: each step of the noise
//! by itself, this one wrong at 16,383 places of 16,384). `light_part`
//! (effects/linear.wgsl) had met it with a share written into it. No other
//! device shows it and CI has none of those, so this reads the source: what
//! is whole of the number is said by itself, and the rest shifted —
//! `2 * part + (part >> 1u)`, the same to the last bit.
//!
//! A number that is a whole one of what the shift takes is right, and so is
//! one below it: that has been read there (`(45426u * on) >> 16u`).

use super::source_scan::files_where;

/// `text` with no comment.
fn code_of(text: &str) -> String {
    let lines = text.lines().map(|line| line.split_once("//").map_or(line, |(code, _)| code));
    lines.collect::<Vec<_>>().join("\n")
}

/// The number a shader's word is, whatever it is told as.
fn number(word: &str) -> Option<u64> {
    word.trim().trim_end_matches(['u', 'i']).parse().ok()
}

/// How far the shift whose right side starts `after` goes, each side of a
/// vector's as its first.
fn how_far(after: &str) -> Option<u64> {
    let after = after.trim_start();
    let first = after.strip_prefix("vec").and_then(|after| after.split_once('(')).map_or(after, |(_, first)| first);
    number(&first[..first.find(|c: char| !c.is_ascii_alphanumeric()).unwrap_or(first.len())])
}

/// What the `)` at the end of `before` closes.
fn closed(before: &str) -> Option<&str> {
    let mut deep = 0;
    for (at, c) in before.char_indices().rev() {
        match c {
            ')' => deep += 1,
            '(' => deep -= 1,
            _ => {}
        }
        if deep == 0 {
            return Some(&before[at + 1..before.len() - 1]);
        }
    }
    None
}

/// How many times the rest `sum` is — the numbers in it, where it is a
/// product and nothing else.
fn times(sum: &str) -> Option<u64> {
    let mut deep = 0;
    let mut parts = vec![String::new()];
    for c in sum.chars() {
        match c {
            '(' | '[' => deep += 1,
            ')' | ']' => deep -= 1,
            '*' if deep == 0 => {
                parts.push(String::new());
                continue;
            }
            '+' | '-' | '/' | '%' | '&' | '|' | '^' | ',' if deep == 0 => return None,
            _ => {}
        }
        parts.last_mut().expect("one at the least").push(c);
    }
    let numbers: Vec<u64> = parts.iter().filter_map(|part| number(part)).collect();
    (!numbers.is_empty() && numbers.len() < parts.len()).then(|| numbers.iter().product())
}

fn shifts_a_product_down(text: &str) -> bool {
    let code = code_of(text);
    code.match_indices(") >> ").any(|(at, shift)| {
        let far = how_far(&code[at + shift.len()..]);
        let times = closed(&code[..=at]).and_then(times);
        far.zip(times).is_some_and(|(far, times)| times >> far != 0 && times % (1 << far) != 0)
    })
}

#[test]
fn no_shader_shifts_a_product_of_a_number_down() {
    let found = files_where("wgsl", shifts_a_product_down);
    assert!(found.is_empty(), "say what is whole of the number by itself, and shift the rest: {found:?}");
}

/// It sees one wherever its number stands, a vector's too, and passes over
/// what an Adreno reads right: a sum rounded, a number the shift takes whole
/// or none of, a product of no number, a comment.
#[test]
fn it_tells_a_shifted_product_from_all_else() {
    for wrong in [
        "let a = (5 * part) >> 1u;",
        "let a = ((part & 7u) * 5u) >> 2u;",
        "let a = (hue + ((rest(hue, 6u) * 21845u) >> 1u)) >> 16u;",
        "let a = (3u * part) >> vec2<u32>(1u);",
        "let a = (part * 3u * other) >> 1u;",
    ] {
        assert!(shifts_a_product_down(wrong), "{wrong}");
    }
    for right in [
        "let a = 2 * part + (part >> 1u);",
        "let a = (5 * part + 1) >> 1u;",
        "let a = (6u * part) >> 1u;",
        "let a = (45426u * part) >> 16u;",
        "let a = (part * share) >> 8u;",
        "let a = (part >> 1u) * 5u;",
        "let a = 1u; // (5 * part) >> 1u",
        "let a = part_of(3u, part) >> 1u;",
    ] {
        assert!(!shifts_a_product_down(right), "{right}");
    }
}
