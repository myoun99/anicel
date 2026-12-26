//! No uniform holds an array of structs (캔버스 베이스 2026-12-26). The
//! Galaxy Tab's Adreno reads one picked by a number it works out as nothing
//! but zeroes: of two such picks in a kernel the second (📏메인PC 검증,
//! what-another-row-tells-joins-the-fx-list — the levels of a blur, each
//! told in one of six, came out [0, 0] wide from the second on), and both
//! where each field is read by itself. The same bytes as an array of vectors
//! read right. No other device shows it and CI has none of those, so this
//! reads the source: a uniform's array is of numbers or vectors, put together
//! into a struct by the kernel.

use super::source_scan::files_where;

/// What the declaration of `name` holds in `text`: from its brace to the one
/// that closes it.
fn holds<'a>(text: &'a str, name: &str) -> Option<&'a str> {
    let opens = text.find(&format!("struct {name} {{"))?;
    let body = &text[opens..];
    body.find('}').map(|closes| &body[..closes])
}

/// Whether a uniform of `text`, or a struct one holds, has an array of
/// structs — of those `text` declares.
fn keeps_structs_by_number(text: &str) -> bool {
    let named: Vec<&str> = text
        .split("struct ")
        .skip(1)
        .filter_map(|after| after.split_once(" {").map(|(name, _)| name))
        .collect();
    let uniforms = text.split("var<uniform>").skip(1).filter_map(|after| {
        let kind = after.split_once(':')?.1;
        kind.split_once(';').map(|(kind, _)| kind)
    });
    let mut looked: Vec<String> = uniforms.map(str::to_owned).collect();
    while let Some(kind) = looked.pop() {
        if named.iter().any(|name| kind.contains(&format!("array<{name},"))) {
            return true;
        }
        for name in &named {
            if kind.contains(&format!(": {name},")) || kind.trim() == *name {
                looked.extend(holds(text, name).map(str::to_owned));
            }
        }
    }
    false
}

#[test]
fn no_uniform_holds_structs_picked_by_number() {
    let found = files_where("wgsl", keeps_structs_by_number);
    assert!(found.is_empty(), "keep them as vectors, and put a struct together of those: {found:?}");
}

/// It sees one, whether the uniform is the array, holds it, or holds what
/// holds it — and passes over vectors, and structs in a storage buffer.
#[test]
fn it_tells_a_uniform_s_structs_from_all_else() {
    let level = "struct Level {\n  size: vec2<u32>,\n}\n";
    let told = |rest: &str| keeps_structs_by_number(&format!("{level}{rest}"));
    assert!(told("var<uniform> levels: array<Level, 6>;"));
    assert!(told("struct Pass {\n  at: array<Level, 6>,\n}\nvar<uniform> pass_: Pass;"));
    assert!(told("struct In {\n  at: array<Level, 6>,\n}\nstruct Pass {\n  held: In,\n}\nvar<uniform> pass_: Pass;"));
    assert!(!told("struct Pass {\n  at: array<vec4<u32>, 6>,\n  one: Level,\n}\nvar<uniform> pass_: Pass;"));
    assert!(!told("struct Pass {\n  at: array<Level, 6>,\n}\nvar<storage, read> pass_: Pass;"));
}
