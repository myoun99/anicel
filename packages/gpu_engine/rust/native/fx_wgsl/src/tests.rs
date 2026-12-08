use crate::{Cut, Frame, Kernel, PRELUDE, Refusal, open, open_uncut};

const INVERT: &str = include_str!("../../anicel_fx/examples/invert/plugin.wgsl");
const ENDLESS: &str = include_str!("../fixtures/endless.wgsl");
const FLOAT: &str = include_str!("../fixtures/float.wgsl");
const BLUR: &str = include_str!("../../anicel_fx/examples/blur/plugin.wgsl");
const LAYER: &str = include_str!("../../anicel_fx/examples/layer/plugin.wgsl");
const ROW_BLUR: &str = include_str!("../fixtures/row_blur.wgsl");
const HISTOGRAM: &str = include_str!("../fixtures/histogram.wgsl");
const GROUP_SUM: &str = include_str!("../fixtures/group_sum.wgsl");
const MIRROR: &str = include_str!("../fixtures/mirror.wgsl");
const DISPLACE: &str = include_str!("../fixtures/displace.wgsl");
const BESIDE: &str = include_str!("../fixtures/beside.wgsl");

/// What a reach is asked: the values and the moment, no picture.
fn ask(values: &[[i32; 4]], fuel: u32) -> Frame<'_> {
    Frame {
        out_origin: [0, 0],
        out_size: [0, 0],
        in_origin: [0, 0],
        in_size: [0, 0],
        frame: 0,
        time_q16: 0,
        rate_q16: 24 << 16,
        scale_q16: 1 << 16,
        fuel,
        input: &[],
        rows: &[],
        values,
    }
}

/// A run over `size` at canvas (10, 20), its input `reach` wider.
fn picture<'a>(size: [i32; 2], reach: i32, input: &'a [u32], rows: &'a [u32], values: &'a [[i32; 4]]) -> Frame<'a> {
    Frame {
        out_origin: [10, 20],
        out_size: size,
        in_origin: [10 - reach, 20 - reach],
        in_size: [size[0] + 2 * reach, size[1] + 2 * reach],
        input,
        rows,
        ..ask(values, 1_000_000)
    }
}

fn opened(plugin: &str) -> Kernel {
    open(plugin).unwrap_or_else(|refusal| panic!("refused: {refusal}"))
}

fn refusal(plugin: &str) -> Refusal {
    match open(plugin) {
        Ok(_) => panic!("opened:\n{plugin}"),
        Err(refusal) => refusal,
    }
}

/// A plugin of `render_body` and `reach_body`, with `extra` before them.
fn plugin(extra: &str, render_body: &str, reach_body: &str) -> String {
    format!(
        "{extra}\n@compute @workgroup_size(16, 16)\nfn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {{\n{render_body}\n}}\nfn anicel_reach() -> u32 {{\n{reach_body}\n}}\n"
    )
}

fn pixel(r: u32, g: u32, b: u32, a: u32) -> u32 {
    r | g << 8 | b << 16 | a << 24
}

#[test]
fn the_fixtures_open_but_the_float() {
    let fixtures = [
        ("invert", INVERT),
        ("endless", ENDLESS),
        ("blur", BLUR),
        ("layer", LAYER),
        ("row blur", ROW_BLUR),
        ("histogram", HISTOGRAM),
        ("group sum", GROUP_SUM),
        ("mirror", MIRROR),
        ("displace", DISPLACE),
        ("beside", BESIDE),
    ];
    for (name, source) in fixtures {
        open(source).unwrap_or_else(|refusal| panic!("{name}: {refusal}"));
    }
    let refused = refusal(FLOAT);
    assert_eq!(refused.line, 5, "at the f32 line: {refused}");
    assert!(refused.why.contains("float"), "{refused}");
}

#[test]
fn invert_inverts_every_pixel_of_the_output_alone() {
    let kernel = opened(INVERT);
    let input: Vec<u32> = (0..6).map(|i| pixel(i * 40, 255 - i * 30, i * 7, 100 + i)).collect();
    let mut output = vec![7u32; 6];
    kernel.render(&picture([3, 2], 0, &input, &[], &[]), &mut output).expect("not cut");
    let inverted: Vec<u32> = (0..6).map(|i| pixel(255 - i * 40, i * 30, 255 - i * 7, 100 + i)).collect();
    assert_eq!(output, inverted);
}

#[test]
fn a_pixel_past_the_output_is_written_by_no_invocation() {
    // Seventeen wide: the second group's fifteen spare columns run too, and
    // write nothing — the output is exactly the plane.
    let kernel = opened(INVERT);
    let input = vec![pixel(1, 2, 3, 4); 17];
    let mut output = vec![0u32; 17];
    kernel.render(&picture([17, 1], 0, &input, &[], &[]), &mut output).expect("not cut");
    assert_eq!(output, vec![pixel(254, 253, 252, 4); 17]);
}

#[test]
fn the_blur_answers_its_reach_from_its_value() {
    let kernel = opened(BLUR);
    assert_eq!(kernel.reach(&ask(&[[3 << 16, 0, 0, 0]], 1_000_000)), Ok(3));
    assert_eq!(kernel.reach(&ask(&[[100 << 16, 0, 0, 0]], 1_000_000)), Ok(64), "clamped");
    assert_eq!(kernel.reach(&ask(&[], 1_000_000)), Ok(0), "a value past the declared ones is 0");
    // In output pixels, as the SDK's README teaches (fx-plugin-sdk-fixes-
    // before-release, 검증 12-09: the example read canvas pixels as output).
    let reach = |scale_q16: i32, radius: i32| {
        let values = [[radius, 0, 0, 0]];
        kernel.reach(&Frame { scale_q16, ..ask(&values, 1_000_000) })
    };
    assert_eq!(reach(2 << 16, 3 << 16), Ok(6), "twice the canvas's at twice its scale");
    assert_eq!(reach(1 << 15, 3 << 16), Ok(1), "half of 3, cut to whole pixels");
    assert_eq!(reach(4 << 16, 40 << 16), Ok(64), "clamped in output pixels");
    assert_eq!(reach(1 << 16, 3 << 16 | 0xffff), Ok(3), "at scale 1 as before: cut, not rounded");
}

#[test]
fn the_blur_averages_what_its_reach_brings_in() {
    let kernel = opened(BLUR);
    let (size, reach) = ([4, 3], 1);
    let (width, height) = (size[0] + 2 * reach, size[1] + 2 * reach);
    let input: Vec<u32> = (0..width * height).map(|i| pixel((i * 37 % 256) as u32, (i * 11 % 256) as u32, 9, 255)).collect();
    let mut output = vec![0u32; (size[0] * size[1]) as usize];
    let values = [[1 << 16, 0, 0, 0]];
    kernel.render(&picture(size, reach, &input, &[], &values), &mut output).expect("not cut");
    for y in 0..size[1] {
        for x in 0..size[0] {
            let mut sum = [0u32; 4];
            for dy in 0..3 {
                for dx in 0..3 {
                    let word = input[((y + dy) * width + x + dx) as usize];
                    for (channel, total) in sum.iter_mut().enumerate() {
                        *total += (word >> (8 * channel)) & 0xff;
                    }
                }
            }
            let mean = sum.map(|total| (total + 4) / 9);
            assert_eq!(output[(y * size[0] + x) as usize], pixel(mean[0], mean[1], mean[2], mean[3]), "({x}, {y})");
        }
    }
}

#[test]
fn the_layer_reader_reads_the_slot_its_value_names() {
    let kernel = opened(LAYER);
    let input = [pixel(9, 9, 9, 255), 0];
    let rows = [pixel(1, 1, 1, 1), pixel(2, 2, 2, 2), pixel(3, 3, 3, 3), pixel(4, 4, 4, 4)];
    let mut output = [0u32; 2];
    kernel.render(&picture([2, 1], 0, &input, &rows, &[[1, 0, 0, 0]]), &mut output).expect("not cut");
    assert_eq!(output, [pixel(9, 9, 9, 255), pixel(4, 4, 4, 4)], "slot 1's second pixel behind the hole");
    kernel.render(&picture([2, 1], 0, &input, &rows, &[[-1, 0, 0, 0]]), &mut output).expect("not cut");
    assert_eq!(output, [pixel(9, 9, 9, 255), 0], "slot -1 names no layer: transparent");
}

#[test]
fn the_endless_plugin_is_cut_in_its_reach_and_its_render() {
    let kernel = opened(ENDLESS);
    assert_eq!(kernel.reach(&ask(&[], 10_000)), Err(Cut));
    let input = [0u32; 4];
    let mut output = [0u32; 4];
    let frame = Frame { fuel: 10_000, ..picture([2, 2], 0, &input, &[], &[]) };
    assert_eq!(kernel.render(&frame, &mut output), Err(Cut));
}

/// The cost one turn of the counted text's first charge names.
fn first_turn(kernel: &Kernel) -> u32 {
    let turn = *kernel.turns().first().expect("a loop");
    let source = kernel.source();
    assert!(source.contains(&format!("anicel_host_spend({turn}u)")), "the charge it writes:\n{source}");
    turn as u32
}

#[test]
fn a_plugin_is_cut_at_the_one_turn_its_share_runs_out_at() {
    // Ten turns cost ten charges: a share of exactly that ends the loop
    // whole, one less cuts it — the same place on every device, since the
    // cost is read from the source.
    let kernel = opened(&plugin("", "", "var n = 0u;\nfor (var i = 0u; i < 10u; i++) { n += 1u; }\nreturn n;"));
    let turn = first_turn(&kernel);
    assert!(turn > 1, "a turn costs its size, not one: {turn}");
    assert_eq!(kernel.reach(&ask(&[], 10 * turn)), Ok(10));
    assert_eq!(kernel.reach(&ask(&[], 10 * turn - 1)), Err(Cut));
}

#[test]
fn a_kernel_says_each_loops_turn_in_the_order_they_are_written() {
    // A helper's loop, the render's and the reach's — each a size of its
    // own, so the order shows.
    let kernel = opened(&plugin(
        "fn helper(x: u32) -> u32 { var n = x; loop { n += 1u; if n > 9u { break; } } return n; }",
        "var k = 0u;\nfor (var i = 0u; i < 3u; i++) { k += i * 3u + 1u; k ^= i; k = k * 5u + i; }\nanicel_out(k);",
        "var n = 0u;\nwhile n < 2u { n += 1u; }\nreturn helper(n);",
    ));
    let turns = kernel.turns();
    assert_eq!(turns.len(), 3, "{turns:?}");
    let source = kernel.source();
    let mut after = 0;
    for turn in turns {
        let at = source[after..].find(&format!("anicel_host_spend({turn}u)")).unwrap_or_else(|| {
            panic!("{turn} after byte {after}:\n{source}");
        });
        after += at + 1;
    }
}

#[test]
fn every_loop_of_the_plugins_pays_and_the_render_enters_first() {
    let kernel = opened(BLUR);
    let source = kernel.source();
    let plugin_part = &source[..source.len() - PRELUDE.len()];
    assert_eq!(plugin_part.matches("anicel_host_spend(").count(), 2, "the blur's two loops:\n{plugin_part}");
    assert!(
        plugin_part.contains(
            "fn anicel_render(@builtin(global_invocation_id) anicel_host_raw_at: vec3<u32>) { let at = \
             anicel_host_raw_at + vec3<u32>(anicel_host_frame.chunk * vec2<u32>(16u, 16u), 0u); \
             anicel_host_enter(at);"
        ),
        "{plugin_part}"
    );
}

#[test]
fn a_render_reads_its_ids_as_the_whole_run_has_them_in_any_chunk() {
    // The device dispatches a run in chunks, each its first group in the
    // frame: the ids the plugin reads are the undivided run's.
    let ids = "@compute @workgroup_size(4, 2)\nfn anicel_render(@builtin(global_invocation_id) at: vec3<u32>, \
               @builtin(workgroup_id) group: vec3<u32>, @builtin(num_workgroups) groups: vec3<u32>) {\n\
               anicel_out(at.x | (at.y << 8u) | (group.x << 16u) | (group.y << 20u) | (groups.x << 24u) | (groups.y << 28u));\n}\n\
               fn anicel_reach() -> u32 { return 0u; }";
    let kernel = opened(ids);
    let source = kernel.source();
    for (name, taken) in [
        ("at", "anicel_host_raw_at + vec3<u32>(anicel_host_frame.chunk * vec2<u32>(4u, 2u), 0u)"),
        ("group", "anicel_host_raw_group + vec3<u32>(anicel_host_frame.chunk, 0u)"),
        ("groups", "vec3<u32>((vec2<u32>(anicel_host_frame.out_size) + vec2<u32>(3u, 1u)) / vec2<u32>(4u, 2u), 1u)"),
    ] {
        assert!(source.contains(&format!("anicel_host_raw_{name}: vec3<u32>")), "{name} renamed:\n{source}");
        assert!(source.contains(&format!("let {name} = {taken};")), "{name} taken again:\n{source}");
    }
    // Undivided, on the CPU: each pixel its own place, its group and the
    // run's groups — 10 × 5 is 3 groups across and 3 down.
    let input = vec![0u32; 50];
    let frame = Frame { fuel: 10_000, ..picture([10, 5], 0, &input, &[], &[]) };
    let mut output = vec![0u32; 50];
    assert_eq!(kernel.render(&frame, &mut output), Ok(()));
    for (at, &word) in output.iter().enumerate() {
        let (x, y) = (at as u32 % 10, at as u32 / 10);
        assert_eq!(word, x | y << 8 | (x / 4) << 16 | (y / 2) << 20 | 3 << 24 | 3 << 28, "at ({x}, {y})");
    }
}

#[test]
fn a_shift_takes_its_amount_mod_32_as_wgsl_has_it() {
    // naga's SPIR-V and MSL writers hand an amount of 32 or more on as it
    // is; WGSL takes it mod 32, and so does every device then. An amount
    // written by name — a `let`, a `var`, an argument — is taken where it
    // is used: the `let` keeps its value for its other uses.
    let shifts = "fn by_argument(n: u32) -> u32 { return 1u << (n); }\n\
                  @compute @workgroup_size(16, 16)\nfn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {\n\
                  let by = vec2<u32>(33u, 40u) + at.xy;\n\
                  anicel_out((1u << by.x) | (0x80000000u >> (by.y >> (at.x + 1u))) | (vec2<u32>(2u) << by).y);\n}\n\
                  fn anicel_reach() -> u32 {\n\
                  var by = 35u; let far = 34u + by; var v = 1u << by; v <<= far; v |= by_argument(far);\n\
                  return v + far * 1000u;\n}";
    let kernel = opened(shifts);
    let source = kernel.source();
    let plugin_part = &source[..source.len() - PRELUDE.len()];
    assert_eq!(plugin_part.matches(") % 32u)").count(), 7, "every amount it shifts by, nested ones too:\n{plugin_part}");
    assert!(plugin_part.contains("1u << ((by.x) % 32u)"), "{plugin_part}");
    assert!(plugin_part.contains("vec2<u32>(2u) << ((by) % 32u)"), "a vector's amount, by name:\n{plugin_part}");
    assert!(plugin_part.contains("let by = vec2<u32>(33u, 40u) + at.xy;"), "a let as it is written:\n{plugin_part}");
    assert!(plugin_part.contains("1u << (((n) % 32u))"), "an argument, where it is used:\n{plugin_part}");
    // 1 << 35 is 8; 8 << 69 is 256; 1 << 69 is 32; far is 69 still.
    assert_eq!(kernel.reach(&picture([1, 1], 0, &[0], &[], &[])), Ok(256 + 32 + 69_000));
}

#[test]
fn a_call_in_a_loop_costs_what_it_calls() {
    // The same loop, calling a helper of one statement or of ten: only the
    // callee's straight size tells the two turns apart.
    let turn_with = |helper_body: &str| {
        first_turn(&opened(&plugin(
            &format!("fn helper(x: u32) -> u32 {{ {helper_body} }}"),
            "",
            "var n = 0u;\nloop { n += helper(n) & 1u; n += 1u; if n > 3u { break; } }\nreturn n;",
        )))
    };
    let small = turn_with("return x;");
    let big = turn_with("let a = x * 3u; let b = a + 7u; let c = b ^ a; let d = c * c; return d + b;");
    assert!(big >= small + 8, "the callee's straight size is in the turn: {small} -> {big}");
}

#[test]
fn braces_in_comments_do_not_move_a_charge() {
    let kernel = opened(&plugin(
        "",
        "",
        "var n = 0u;\nfor (var i = 0u; i < 3u; i++) /* { */ // {\n{ n += 1u; }\nreturn n;",
    ));
    assert_eq!(kernel.reach(&ask(&[], 1_000_000)), Ok(3));
    assert!(kernel.source().contains("// {\n{ if anicel_host_spend("), "{}", kernel.source());
}

#[test]
fn an_unsigned_pack_is_called_through_the_prelude() {
    // count.rs's 🔧: naga's HLSL leaves the unsigned packs unparenthesized.
    let kernel = opened(&plugin(
        "fn mine(v: vec4<u32>) -> u32 { return 1u ^ pack4xU8(v); }",
        "let v = vec4<u32>(at.xy, 300u, 4u);\nanicel_out(mine(v) ^ pack4xU8Clamp(v) ^ pack4xI8(vec4<i32>(v)));",
        "return 7u ^ pack4xU8(vec4<u32>(u32(anicel_value(0, 0))) >> vec4<u32>(0u, 8u, 16u, 24u));",
    ));
    let plugin_part = kernel.source().split(PRELUDE).next().expect("the plugin comes first");
    assert_eq!(plugin_part.matches("anicel_host_pack4xU8(v)").count(), 1, "{plugin_part}");
    assert_eq!(plugin_part.matches("anicel_host_pack4xU8Clamp(v)").count(), 1, "{plugin_part}");
    assert_eq!(plugin_part.matches("anicel_host_pack4xU8(vec4").count(), 1, "{plugin_part}");
    assert!(plugin_part.contains(" pack4xI8("), "a signed pack is left as written:\n{plugin_part}");
    assert_eq!(kernel.reach(&ask(&[[0x0403_0201, 0, 0, 0]], 1_000)), Ok(7 ^ 0x0403_0201));
}

#[test]
fn the_integers_are_wgsls() {
    // value 0's words are 0, -1, i32::MIN, 33 — known only at run time.
    let kernel = opened(&plugin(
        "",
        "",
        "let zero = anicel_value(0, 0);\nlet minus = anicel_value(0, 1);\nlet low = anicel_value(0, 2);\nlet far = u32(anicel_value(0, 3));\n\
         var table = array<u32, 3>(5u, 6u, 7u);\n\
         let a = (7 / zero == 7) && (7 % zero == 0) && (low / minus == low) && (low % minus == 0);\n\
         let b = (1u << far) == 2u && (-8 >> far) == -4;\n\
         let c = table[u32(minus)] == 7u && table[far] == 7u;\n\
         let d = (low + minus) == 2147483647 && abs(low) == low;\n\
         return u32(a) | u32(b) << 1u | u32(c) << 2u | u32(d) << 3u;",
    ));
    let values = [[0, -1, i32::MIN, 33]];
    assert_eq!(kernel.reach(&ask(&values, 1_000_000)), Ok(0b1111));
}

#[test]
fn the_frame_crosses_member_by_member() {
    // frame.rs's `words` lays the prelude's AnicelFrame out by place, a
    // word a scalar, and both runs read a binding's words in that order:
    // no member may sit past a gap.
    let module = naga::front::wgsl::parse_str(PRELUDE).expect("the prelude parses alone");
    let frame = module.types.iter().find(|(_, ty)| ty.name.as_deref() == Some("AnicelFrame")).expect("the struct");
    let naga::TypeInner::Struct { ref members, span } = frame.1.inner else { panic!("a struct") };
    let names: Vec<_> = members.iter().map(|m| m.name.as_deref().unwrap_or("")).collect();
    assert_eq!(
        names,
        ["out_origin", "out_size", "in_origin", "in_size", "rows", "values", "frame", "time_q16", "rate_q16", "scale_q16", "fuel", "spare", "chunk"]
    );
    let offsets: Vec<_> = members.iter().map(|m| m.offset).collect();
    assert_eq!(offsets, [0, 8, 16, 24, 32, 36, 40, 44, 48, 52, 56, 60, 64]);
    assert_eq!(span, 72);
}

#[test]
fn a_frame_binds_its_words_as_the_prelude_reads_them() {
    let input = [7u32, 8, 9, 10, 11, 12];
    let rows = [1u32; 12];
    let values = [[1, -2, 3, i32::MIN], [5, 6, 7, 8]];
    let frame = Frame {
        out_origin: [-3, 4],
        out_size: [5, 6],
        in_origin: [-7, 8],
        in_size: [3, 2],
        frame: 9,
        time_q16: -10,
        rate_q16: 11,
        scale_q16: 12,
        fuel: 13,
        input: &input,
        rows: &rows,
        values: &values,
    };
    let output = [42u32; 3];
    let word = |name: &str| frame.bound(name, &output).expect(name).into_owned();
    let signed = |words: &[i32]| words.iter().map(|&w| w as u32).collect::<Vec<_>>();
    assert_eq!(word("anicel_host_frame"), signed(&[-3, 4, 5, 6, -7, 8, 3, 2, 2, 2, 9, -10, 11, 12, 13, 0, 0, 0]));
    assert_eq!(word("anicel_host_input"), input);
    assert_eq!(word("anicel_host_rows"), rows);
    assert_eq!(word("anicel_host_values"), signed(&[1, -2, 3, i32::MIN, 5, 6, 7, 8]));
    assert_eq!(word(crate::OUTPUT), output);
    assert_eq!(word(crate::TOLD), [0; crate::TOLD_WORDS], "not cut, and having read nothing");
    assert_eq!(frame.bound("anicel_host_fuel", &output), None, "a private is not bound");
}

#[test]
fn a_kernel_names_the_bindings_its_render_reaches() {
    let bindings = |source: &str| -> Vec<(u32, String, bool, bool)> {
        let kernel = open(source).expect("opens");
        kernel.bindings().iter().map(|b| (b.number, b.name.to_string(), b.uniform, b.written)).collect()
    };
    let frame = (0, "anicel_host_frame".to_string(), true, false);
    let input = (1, "anicel_host_input".to_string(), false, false);
    let output = (2, "anicel_host_output".to_string(), false, true);
    let values = (3, "anicel_host_values".to_string(), false, false);
    let rows = (4, "anicel_host_rows".to_string(), false, false);
    let told = (5, "anicel_host_told".to_string(), false, true);
    // Every render reads the cut as it enters (prelude `anicel_host_enter`).
    assert_eq!(bindings(INVERT), [frame.clone(), input.clone(), output.clone(), told.clone()]);
    assert_eq!(bindings(BLUR), [frame.clone(), input.clone(), output.clone(), values.clone(), told.clone()]);
    assert_eq!(bindings(LAYER), [frame, input, output, values, rows, told]);
}

#[test]
fn the_told_crosses_member_by_member() {
    // frame.rs's TOLD_WORDS, a word a member, in the order both runs read.
    let module = naga::front::wgsl::parse_str(PRELUDE).expect("the prelude parses alone");
    let told = module.types.iter().find(|(_, ty)| ty.name.as_deref() == Some("AnicelTold")).expect("the struct");
    let naga::TypeInner::Struct { ref members, span } = told.1.inner else { panic!("a struct") };
    let names: Vec<_> = members.iter().map(|m| m.name.as_deref().unwrap_or("")).collect();
    assert_eq!(names, ["cut", "far"]);
    assert_eq!(span, 4 * crate::TOLD_WORDS as u32);
}

#[test]
fn a_run_tells_the_farthest_it_asked_a_picture_for() {
    // Across or down, whichever is more, from the pixel that asked — the
    // output is canvas x 10 to 14 and y 20 to 22, and an invocation of its
    // groups past it asks too —, wherever the place lies and for a slot
    // that names no layer: what is asked, not what is found.
    let size = [5, 3];
    let input = canvas(size, |i| i * 0x0102_0304);
    let rows = canvas([size[0], 2 * size[1]], |i| i ^ 0x8000_0000);
    let far = |source: &str, values: &[[i32; 4]]| {
        let mut output = vec![0; 15];
        opened(source).render_far(&picture(size, 0, &input, &rows, values), &mut output).expect("not cut")
    };
    let reading = |body: &str| plugin("", &format!("let here = anicel_here();\n{body}"), "return 0u;");
    assert_eq!(far(INVERT, &[]), 0, "its own pixel");
    assert_eq!(far(BLUR, &[[3 << 16, 0, 0, 0]]), 3, "the blur's radius");
    assert_eq!(far(LAYER, &[[1, 0, 0, 0]]), 0, "its own pixel of a layer");
    assert_eq!(far(MIRROR, &[[30, 0, 0, 0]]), 40, "x 10 reads x 50");
    assert_eq!(far(BESIDE, &[[13, 0, 0, 0], [0, 0, 0, 0], [7, 0, 0, 0]]), 7, "a layer, on one side");
    assert_eq!(far(BESIDE, &[[13, 0, 0, 0], [-1, 0, 0, 0], [7, 0, 0, 0]]), 7, "a slot naming no layer");
    assert_eq!(far(BESIDE, &[[10, 0, 0, 0], [0, 0, 0, 0], [7, 0, 0, 0]]), 0, "no pixel on that side");
    assert_eq!(far(&reading("anicel_out(anicel_in(here.x, here.y + 9));"), &[]), 9, "down");
    assert_eq!(far(&reading("anicel_out(anicel_row(0, here.x - 6, here.y));"), &[]), 6, "a layer, across");
    assert_eq!(far(&reading("anicel_out(7u);"), &[]), 0, "nothing asked");
    let most = far(&reading("anicel_out(anicel_in(-2147483647 - 1, here.y));"), &[]);
    assert_eq!(most, (1 << 31) + 25, "from x 25, the last of a group 16 across, to the least i32, counted whole");
}

#[test]
fn a_plugin_shares_its_group_where_it_keeps_memory_there() {
    let barrier = plugin("", "workgroupBarrier();\nanicel_out(0u);", "return 0u;");
    let plugins = [
        ("invert", INVERT, false),
        ("blur", BLUR, false),
        ("layer", LAYER, false),
        ("mirror", MIRROR, false),
        ("displace", DISPLACE, false),
        ("beside", BESIDE, false),
        ("a barrier alone", &barrier, false),
        ("row blur", ROW_BLUR, true),
        ("histogram", HISTOGRAM, true),
        ("group sum", GROUP_SUM, true),
    ];
    for (name, source, shares) in plugins {
        assert_eq!(opened(source).shares_a_group(), shares, "{name}");
    }
}

#[test]
fn what_the_check_refuses_and_why() {
    let render = "anicel_out(0u);";
    let reach = "return 0u;";
    let with_render_argument = |argument: &str| {
        plugin("", render, reach).replace("at: vec3<u32>) {", &format!("at: vec3<u32>, {argument}) {{"))
    };
    let cases: [(&str, String, &str); 23] = [
        ("a float literal", plugin("", "let x = 1.5;", reach), "no float"),
        ("a float conversion", plugin("", "let x = u32(f32(at.x));", reach), "no float"),
        ("a texture", plugin("@group(1) @binding(0) var picture: texture_2d<u32>;", render, reach), "no texture"),
        ("its own binding", plugin("@group(1) @binding(0) var<storage> extra: array<u32>;", render, reach), "binds nothing"),
        ("another's cell written", plugin("var<workgroup> tile: array<u32, 256>;", "tile[0] = 1u;", reach), "own cell"),
        ("a barrier in a helper", plugin("fn wait() { workgroupBarrier(); }", "wait();", reach), "anicel_render's own"),
        ("an anicel_ name", plugin("fn anicel_mine() -> u32 { return 1u; }", render, reach), "names are the host's"),
        ("the host's spend", plugin("", "let paid = anicel_host_spend(1u);", reach), "`anicel_host_spend` is the host's"),
        ("the host's fuel", plugin("", "anicel_host_fuel = 99u;", reach), "`anicel_host_fuel` is the host's"),
        ("the host's output", plugin("", "anicel_host_output[0] = 1u;", reach), "`anicel_host_output` is the host's"),
        ("an override", plugin("override strength: u32 = 1u;", render, reach), "override"),
        ("a big workgroup", plugin("", render, reach).replace("(16, 16)", "(32, 32)"), "at most 256"),
        ("a deep workgroup", plugin("", render, reach).replace("(16, 16)", "(8, 8, 2)"), "one deep"),
        (
            "no invocation",
            plugin("", render, reach).replace("@builtin(global_invocation_id) at: vec3<u32>", ""),
            "global_invocation_id",
        ),
        // The validator refuses it first (no subgroup capability is granted).
        ("a subgroup size", with_render_argument("@builtin(subgroup_size) s: u32"), "invalid"),
        (
            "builtins in a struct",
            plugin("struct Ids { @builtin(global_invocation_id) at: vec3<u32>, @builtin(local_invocation_index) i: u32 }", render, reach)
                .replace("@builtin(global_invocation_id) at: vec3<u32>) {", "ids: Ids) {"),
            "each its own argument",
        ),
        (
            "no reach",
            format!("@compute @workgroup_size(16, 16)\nfn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {{ {render} }}"),
            "answers its reach",
        ),
        (
            "a reach of i32",
            plugin("", render, "return 0;").replace("fn anicel_reach() -> u32", "fn anicel_reach() -> i32"),
            "answers its reach",
        ),
        ("a float the parser folds", plugin("", "let x = countOneBits(u32(sqrt(4.0)));", reach), "no float"),
        ("a float builtin on an integer", plugin("", "let x = u32(sqrt(4));", reach), "`sqrt`"),
        ("a float builtin past a comment", plugin("", "let x = u32(sqrt /* ( */ (4));", reach), "`sqrt`"),
        ("an exponent", plugin("", "let x = u32(1e3);", reach), "no float"),
        ("a matrix", plugin("const m = mat2x2(1, 0, 0, 1);", render, reach), "`mat2x2`"),
    ];
    for (what, source, why) in cases {
        let refused = refusal(&source);
        assert!(refused.why.contains(why), "{what}: refused for another reason — {refused}\n{source}");
    }
}

#[test]
fn a_refusal_names_the_plugins_line() {
    let refused = refusal(&plugin("", "let x = 1.5;", "return 0u;"));
    assert_eq!((refused.line, refused.why.contains("float")), (4, true), "{refused}");
}

#[test]
fn a_float_in_a_comment_and_a_hex_integer_open() {
    let kernel = opened(&plugin(
        "// halves it: 0.5, 1e3 /* 2.0f */",
        "anicel_out(0xffu); /* 0x1p4 */",
        "return u32(0x1e) + 1u; // 3.5",
    ));
    assert_eq!(kernel.reach(&ask(&[], 1_000)), Ok(31));
}

#[test]
fn a_float_builtins_name_on_a_value_or_an_own_function_opens() {
    // WGSL lets a plugin take the names: `round` here is a number, and
    // `length` the plugin's own, on integers — no float is made.
    let kernel = opened(&plugin(
        "fn length(v: vec2<i32>) -> u32 { return u32(abs(v.x) + abs(v.y)); }",
        "anicel_out(0u);",
        "let round = 2u;\nreturn round + length(vec2<i32>(-3, 4));",
    ));
    assert_eq!(kernel.reach(&ask(&[], 1_000)), Ok(9));
}

#[test]
fn a_read_past_the_input_is_transparent() {
    // Five to the left of a reach of none is off the input: spec 1's
    // `Picture::at` answered None there, and the prelude answers 0.
    let kernel = opened(&plugin(
        "",
        "let here = anicel_here();\nanicel_out(anicel_in(here.x - 5, here.y) | anicel_in(here.x, here.y) << 1u);",
        "return 0u;",
    ));
    let input = [3u32, 5];
    let mut output = [9u32; 2];
    kernel.render(&picture([2, 1], 0, &input, &[], &[]), &mut output).expect("not cut");
    assert_eq!(output, [6, 10]);
}

/// `plugin`'s render, also taking its `local_invocation_index` as `i`.
fn indexed(extra: &str, render_body: &str) -> String {
    plugin(extra, render_body, "return 0u;")
        .replace("at: vec3<u32>) {", "at: vec3<u32>, @builtin(local_invocation_index) i: u32) {")
}

/// A canvas of `size` pixels, pixel `i` the word `word(i)`.
fn canvas(size: [i32; 2], word: impl Fn(u32) -> u32) -> Vec<u32> {
    (0..(size[0] * size[1]) as u32).map(word).collect()
}

#[test]
fn the_row_blur_reads_its_neighbours_after_the_barrier() {
    let kernel = opened(ROW_BLUR);
    let size = [32, 2];
    let input = canvas(size, |i| pixel(i * 7 % 256, i * 13 % 256, 255 - i, 255));
    let mut output = vec![0u32; input.len()];
    kernel.render(&picture(size, 0, &input, &[], &[]), &mut output).expect("not cut");
    for (at, word) in output.iter().enumerate() {
        let (start, i) = (at - at % 16, at % 16);
        let around = [start + i.max(1) - 1, at, start + (i + 1).min(15)];
        let channel = |c: u32| (around.iter().map(|&n| (input[n] >> (8 * c)) & 0xff).sum::<u32>() + 1) / 3;
        assert_eq!(*word, pixel(channel(0), channel(1), channel(2), channel(3)), "pixel {at}");
    }
}

#[test]
fn the_histogram_counts_each_group_from_zero() {
    // Two groups side by side: the second's counts start from zero again
    // (Q6 ⓒ), not from where the first's ended.
    let kernel = opened(HISTOGRAM);
    let size = [16, 8];
    let input = canvas(size, |i| pixel(0, 0, 0, i * 37 % 256));
    let mut output = vec![0u32; input.len()];
    kernel.render(&picture(size, 0, &input, &[], &[]), &mut output).expect("not cut");
    let group = |at: usize| (at % 16) / 8;
    for (at, word) in output.iter().enumerate() {
        let quarter = input[at] >> 30;
        let alike = (0..input.len()).filter(|&n| group(n) == group(at) && input[n] >> 30 == quarter).count();
        assert_eq!(*word, alike as u32, "pixel {at}");
    }
}

#[test]
fn the_group_sum_adds_in_two_steps_a_round() {
    let kernel = opened(GROUP_SUM);
    let size = [8, 16];
    let input = canvas(size, |i| pixel(i * 29 % 256, 1, 2, 3));
    let mut output = vec![0u32; input.len()];
    kernel.render(&picture(size, 0, &input, &[], &[]), &mut output).expect("not cut");
    let sum = |group: usize| input[group * 64..(group + 1) * 64].iter().map(|word| word & 0xff).sum::<u32>();
    assert_eq!(output, (0..input.len()).map(|at| sum(at / 64)).collect::<Vec<_>>());
    assert!(kernel.source().contains("anicel_host_spend_together("), "the round waits at barriers:\n{}", kernel.source());
}

/// `plugin`'s render, also taking its `local_invocation_id` as `lid`.
fn by_axes(extra: &str, render_body: &str) -> String {
    plugin(extra, render_body, "return 0u;")
        .replace("at: vec3<u32>) {", "at: vec3<u32>, @builtin(local_invocation_id) lid: vec3<u32>) {")
}

#[test]
fn a_tile_kept_by_its_axes_flips_each_group() {
    // The own cell by the invocation's place in the group, an axis a level.
    let kernel = opened(&by_axes(
        "var<workgroup> tile: array<array<u32, 16>, 16>;",
        "let here = anicel_here();\ntile[lid.y][lid.x] = anicel_in(here.x, here.y);\nworkgroupBarrier();\n\
         anicel_out(tile[15u - lid.y][lid.x]);",
    ));
    let size = [16, 32];
    let input = canvas(size, |i| i.wrapping_mul(2654435761));
    let mut output = vec![0u32; input.len()];
    kernel.render(&picture(size, 0, &input, &[], &[]), &mut output).expect("not cut");
    for (at, word) in output.iter().enumerate() {
        let (x, y) = (at % 16, at / 16);
        let flipped = (y / 16 * 16 + 15 - y % 16) * 16 + x;
        assert_eq!(*word, input[flipped], "pixel ({x}, {y})");
    }
}

#[test]
fn a_cut_in_a_barriers_loop_takes_the_whole_group_out() {
    // The first loop runs `i` turns, so the later invocations spend their
    // share there; the second waits at a barrier each round, and the whole
    // group leaves it on its first turn once any of it was cut — each pixel
    // says how many rounds it ran. The CPU's run stops, rather than waits,
    // if any invocation meets a barrier the others do not.
    let kernel = opened(&indexed(
        "var<workgroup> cells: array<u32, 256>;",
        "var spent = 0u;\nfor (var k = 0u; k < i; k++) { spent += 1u; }\n\
         var rounds = 0u;\n\
         for (var round = 0u; round < 8u; round++) {\ncells[i] = spent + round;\nworkgroupBarrier();\nrounds += 1u;\n}\n\
         anicel_out(spent << 4u | rounds);",
    ));
    let input = [0u32; 256];
    let mut output = [0u32; 256];
    let frame = picture([16, 16], 0, &input, &[], &[]);
    kernel.render(&frame, &mut output).expect("enough to spend");
    assert_eq!(output.to_vec(), (0..256).map(|i| i << 4 | 8).collect::<Vec<u32>>());
    let short = Frame { fuel: 100 * first_turn(&kernel), ..frame };
    assert_eq!(kernel.render(&short, &mut output), Err(Cut));
    assert!(output.iter().all(|word| word & 15 == 0), "no invocation ran a round: {output:?}");
}

#[test]
fn an_endless_barriers_loop_is_cut_with_its_whole_group() {
    // A group of four, so the many rounds before the cut meet quickly.
    let kernel = opened(&plugin("", "loop {\nworkgroupBarrier();\n}", "return 0u;").replace("(16, 16)", "(2, 2)"));
    let input = [0u32; 4];
    let mut output = [0u32; 4];
    let frame = Frame { fuel: 10_000, ..picture([2, 2], 0, &input, &[], &[]) };
    assert_eq!(kernel.render(&frame, &mut output), Err(Cut));
}

#[test]
fn a_barrier_under_a_uniform_load_opens() {
    // The group's most alpha by a max, and its least, negated, by a min.
    let kernel = opened(&plugin(
        "var<workgroup> most: atomic<u32>;\nvar<workgroup> least: atomic<i32>;",
        "let here = anicel_here();\nlet alpha = anicel_in(here.x, here.y) >> 24u;\n\
         atomicMax(&most, alpha);\natomicMin(&least, -i32(alpha));\nworkgroupBarrier();\n\
         let top = workgroupUniformLoad(&most);\nif (top > 128u) {\nworkgroupBarrier();\n}\n\
         anicel_out(top | u32(-atomicLoad(&least)) << 8u);",
        "return 0u;",
    ));
    let input = canvas([16, 16], |i| pixel(0, 0, 0, i * 3 % 211));
    let mut output = vec![0u32; 256];
    kernel.render(&picture([16, 16], 0, &input, &[], &[]), &mut output).expect("not cut");
    assert_eq!(output, vec![210 | 210 << 8; 256]);
}

#[test]
fn an_own_cell_by_any_mix_of_the_invocations_numbers_opens() {
    // Q9 asks that the index be the invocation's own number alone; how its
    // levels mix the whole index and the axes is the plugin's.
    for (extra, body) in [
        ("var<workgroup> grid: array<array<u32, 8>, 64>;", "grid[i][lid.x] = 1u;"),
        ("var<workgroup> grid: array<array<u32, 8>, 8>;", "grid[lid.x][lid.y] = 1u;"),
    ] {
        let source = by_axes(extra, body).replace("(16, 16)", "(8, 8)");
        opened(&source.replace("at: vec3<u32>,", "at: vec3<u32>, @builtin(local_invocation_index) i: u32,"));
    }
}

#[test]
fn what_the_group_check_refuses_and_why() {
    let tile = "var<workgroup> tile: array<u32, 256>;";
    let count = "var<workgroup> count: atomic<u32>;";
    let cases: [(&str, String, &str); 28] = [
        (
            "an in-place tree sum (Q10)",
            indexed(tile, "tile[i] = 1u;\nworkgroupBarrier();\ntile[i] = tile[i] + tile[min(i + 1u, 255u)];"),
            "not both",
        ),
        ("an exchange (b)", indexed(count, "atomicExchange(&count, 1u);"), "an add, a min or a max"),
        ("an atomic's answer read (b)", indexed(count, "anicel_out(atomicAdd(&count, 1u));"), "is not read"),
        ("an atomic stored (b)", indexed(count, "atomicStore(&count, 1u);"), "alone (Q6"),
        (
            "an atomic read before a barrier (Q8)",
            indexed(count, "atomicAdd(&count, 1u);\nanicel_out(atomicLoad(&count));"),
            "only after a barrier has followed its last write",
        ),
        (
            "an atomic written once read (Q8)",
            indexed(count, "atomicAdd(&count, 1u);\nworkgroupBarrier();\nanicel_out(atomicLoad(&count));\natomicAdd(&count, 1u);"),
            "not written again",
        ),
        ("another's cell written (Q9)", indexed(tile, "tile[255u - i] = 1u;"), "own cell"),
        ("a cell chosen by data (Q9)", indexed(tile, "tile[anicel_in(0, 0) & 255u] = 1u;"), "own cell"),
        ("too few cells for the group", indexed("var<workgroup> tile: array<u32, 16>;", "tile[i] = 1u;"), "own cell"),
        (
            "too few cells for an axis",
            by_axes("var<workgroup> tile: array<array<u32, 16>, 8>;", "tile[lid.y][lid.x] = 1u;"),
            "own cell",
        ),
        ("an axis the group spans left out", by_axes("var<workgroup> tile: array<u32, 16>;", "tile[lid.x] = 1u;"), "own cell"),
        (
            "a neighbour read before the barrier",
            indexed(tile, "tile[i] = 1u;\nanicel_out(tile[min(i + 1u, 255u)]);"),
            "only after a barrier has followed the writes",
        ),
        (
            "a write a break carries out, read past (Q9, Q10)",
            indexed(tile, "loop {\ntile[i] = 1u;\nif (anicel_frame() == 0) { break; }\nworkgroupBarrier();\n}\nanicel_out(tile[min(i + 1u, 255u)]);"),
            "only after a barrier has followed the writes",
        ),
        (
            "a write a continue carries round (Q9, Q10)",
            indexed(
                tile,
                "for (var k = 0u; k < 4u; k++) {\nlet other = tile[min(i + 1u, 255u)];\nworkgroupBarrier();\n\
                 tile[i] = other + k;\nif (k == 2u) { continue; }\nworkgroupBarrier();\n}",
            ),
            "only after a barrier has followed the writes",
        ),
        (
            "a write a switch's break carries out (Q9, Q10)",
            indexed(
                tile,
                "switch (anicel_frame()) {\ncase 0: {\ntile[i] = 1u;\nif (anicel_time() == 0) { break; }\n\
                 workgroupBarrier();\n}\ndefault: {}\n}\nanicel_out(tile[min(i + 1u, 255u)]);",
            ),
            "only after a barrier has followed the writes",
        ),
        (
            "a write a continue in a switch carries round (Q9, Q10)",
            indexed(
                tile,
                "for (var k = 0u; k < 4u; k++) {\nlet other = tile[min(i + 1u, 255u)];\nworkgroupBarrier();\n\
                 tile[i] = other + k;\nswitch (k) {\ncase 2u: { continue; }\ndefault: {}\n}\nworkgroupBarrier();\n}",
            ),
            "only after a barrier has followed the writes",
        ),
        (
            "a barrier's loop left apart (a)",
            indexed("", "for (var k = 0u; k < i; k++) { workgroupBarrier(); }"),
            "left by the whole group at once",
        ),
        (
            "a barrier's loop some continue apart (a)",
            indexed("", "loop {\nif (i == 0u) { continue; }\nworkgroupBarrier();\nbreak;\n}"),
            "left by the whole group at once",
        ),
        (
            "a barrier's loop some return from (a)",
            indexed("", "loop {\nif (i == 0u) { return; }\nworkgroupBarrier();\n}"),
            "left by the whole group at once",
        ),
        (
            "a barrier's loop its break if leaves apart (a)",
            indexed("", "var k = 0u;\nloop {\nworkgroupBarrier();\ncontinuing {\nk += 1u;\nbreak if k > i;\n}\n}"),
            "left by the whole group at once",
        ),
        (
            "a barrier's loop bound by a local holding the index (a)",
            indexed("", "var n = 0u;\nn = i;\nfor (var k = 0u; k < n; k++) { workgroupBarrier(); }"),
            "left by the whole group at once",
        ),
        (
            "a barrier's loop bound by a local a helper wrote (a)",
            indexed(
                "fn write_x(p: ptr<function, u32>) { *p = u32(anicel_here().x); }",
                "var n = 0u;\nwrite_x(&n);\nfor (var k = 0u; k < n; k++) { workgroupBarrier(); }",
            ),
            "left by the whole group at once",
        ),
        (
            "a barrier passed by after a return (a)",
            indexed("", "loop { if (i == 0u) { return; } break; }\nworkgroupBarrier();"),
            "met by the whole group",
        ),
        (
            "shared memory in a helper",
            plugin(&format!("{tile}\nfn put() {{ tile[0] = 1u; }}"), "put();", "return 0u;"),
            "anicel_render's own",
        ),
        (
            "shared memory handed to a helper (naga refuses the pointer)",
            plugin(&format!("{tile}\nfn put(p: ptr<workgroup, array<u32, 256>>) {{ (*p)[0] = 1u; }}"), "put(&tile);", "return 0u;"),
            "'put' is invalid",
        ),
        ("a storage barrier", plugin("", "storageBarrier();", "return 0u;"), "the one barrier"),
        ("too much shared memory", indexed("var<workgroup> big: array<u32, 4096>;", "big[i] = 1u;"), "at most 16368 bytes"),
        (
            // 16356 and 4 bytes fit only unrounded: each rounds up to 16.
            "shared memory rounded up a variable",
            indexed("var<workgroup> big: array<u32, 4089>;\nvar<workgroup> count: atomic<u32>;", "atomicAdd(&count, 1u);"),
            "at most 16368 bytes",
        ),
    ];
    for (what, source, why) in cases {
        let refused = refusal(&source);
        assert!(refused.why.contains(why), "{what}: refused for another reason — {refused}\n{source}");
    }
}

#[test]
fn a_plugin_reads_the_moment_only_where_a_call_of_it_asks_for_it() {
    // card a-plugin-step-is-keyed-by-a-moment-it-may-not-read: a plugin that
    // asks neither the frame's number nor its time draws alike at every frame.
    let alike = [
        ("the invert", INVERT.to_owned()),
        ("the blur, of its value", BLUR.to_owned()),
        (
            "the rate and the scale",
            plugin("", "anicel_out(u32(anicel_rate() + anicel_scale()));", "return 0u;"),
        ),
    ];
    for (what, source) in alike {
        assert!(!opened(&source).reads_the_moment(), "{what}:\n{source}");
    }
    let asked = |helper: &str, render: &str, reach: &str| plugin(helper, render, reach);
    let reading = [
        ("the frame, in the render", asked("", "anicel_out(u32(anicel_frame()));", "return 0u;")),
        ("the time, in the reach", asked("", "anicel_out(0u);", "return u32(anicel_time());")),
        (
            "in a helper",
            asked(
                "fn shade() -> u32 { return u32(anicel_frame()); }",
                "anicel_out(shade());",
                "return 0u;",
            ),
        ),
        (
            "in a block",
            asked("", "{ anicel_out(u32(anicel_frame())); }", "return 0u;"),
        ),
        (
            "under a branch",
            asked("", "if (at.x == 0u) { anicel_out(u32(anicel_time())); }", "return 0u;"),
        ),
        (
            "under the other branch",
            asked(
                "",
                "if (at.x == 0u) { anicel_out(0u); } else { anicel_out(u32(anicel_time())); }",
                "return 0u;",
            ),
        ),
        (
            "in a case",
            asked(
                "",
                "switch (at.y) { case 0u: { anicel_out(u32(anicel_frame())); } default: {} }",
                "return 0u;",
            ),
        ),
        (
            "in a loop",
            asked(
                "",
                "for (var i = 0; i < 2; i++) { anicel_out(u32(anicel_frame() + i)); }",
                "return 0u;",
            ),
        ),
        (
            "in a helper no one calls",
            asked("fn unused() -> i32 { return anicel_time(); }", "anicel_out(0u);", "return 0u;"),
        ),
    ];
    for (what, source) in reading {
        assert!(opened(&source).reads_the_moment(), "{what}:\n{source}");
    }
}

#[test]
fn a_plugin_opened_uncut_gives_the_device_no_charge_and_the_cpu_its_count() {
    // 🗣️-Q18: 「끊지 않음」 — the device runs it as written; the reach, on
    // the CPU, still ends at the share it is given.
    let kernel = open_uncut(ENDLESS).unwrap_or_else(|refusal| panic!("refused: {refusal}"));
    let plugin_part = kernel.source().split(PRELUDE).next().expect("the plugin comes first");
    assert!(!plugin_part.contains("anicel_host_spend"), "no charge for the device:\n{plugin_part}");
    assert!(plugin_part.contains("anicel_host_enter("), "it enters all the same:\n{plugin_part}");
    assert!(!kernel.cut());
    assert!(opened(ENDLESS).cut());
    assert_eq!(kernel.turns(), opened(ENDLESS).turns());
    assert_eq!(kernel.reach(&ask(&[], 1_000)), Err(Cut), "the CPU's module is counted");
}
