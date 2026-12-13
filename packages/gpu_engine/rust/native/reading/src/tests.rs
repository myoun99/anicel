use super::*;

/// The dictionary is one for the process, and the tests run at once: each
/// that reads or lets it go takes this first, so a let-go is not read
/// again by another between its two looks.
static ONE_AT_A_TIME: Mutex<()> = Mutex::new(());

fn alone() -> std::sync::MutexGuard<'static, ()> {
    ONE_AT_A_TIME.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn read(line: &str) -> String {
    draft(line)
        .into_iter()
        .map(|word| match word.reading {
            Some(reading) => format!("{}[{}]", word.surface, reading),
            None => word.surface,
        })
        .collect()
}

#[test]
fn a_line_is_cut_into_words_and_its_kanji_read_in_hiragana() {
    let _alone = alone();
    assert_eq!(read("今日は良い天気ですね"), "今日[きょう]は良い[よい]天気[てんき]ですね");
    assert_eq!(read("扉を開けろ"), "扉[とびら]を開けろ[あけろ]");
}

#[test]
fn a_word_with_no_kanji_is_written_as_it_is() {
    let _alone = alone();
    let words = draft("カメラはもうまわってる!");
    assert!(words.iter().all(|word| word.reading.is_none()), "{words:?}");
}

#[test]
fn it_is_a_draft_a_hand_puts_right() {
    let _alone = alone();
    // IPADIC's own readings, wrong for these — what the hand corrects.
    assert_eq!(read("一人"), "一[いち]人[にん]");
}

#[test]
fn the_words_put_together_are_the_line() {
    let _alone = alone();
    // 🗣️F-707 (유저 2026-12-14): the spaces and the breaks a line is
    // written with too, where the segmenter gives no token for them.
    for line in [
        "二十歳の誕生日に東京へ行った。",
        "今日は 良い天気",
        "今日は  良い",
        " 今日は良い天気 ",
        "今日は\n良い天気",
        "今日は\u{3000}良い天気",
        "カメラ、 回せ!",
    ] {
        assert_eq!(draft(line).into_iter().map(|w| w.surface).collect::<String>(), line);
    }
}

#[test]
fn a_space_leaves_the_words_around_it_read_as_without_it() {
    let _alone = alone();
    assert_eq!(read("今日は 良い天気"), "今日[きょう]は 良い[よい]天気[てんき]");
    assert_eq!(read("今日は\n良い天気"), "今日[きょう]は\n良い[よい]天気[てんき]");
}

#[test]
fn an_empty_line_has_no_words() {
    let _alone = alone();
    assert!(draft("").is_empty());
}

#[test]
fn the_dictionary_is_let_go_and_read_again() {
    let _alone = alone();
    draft("猫");
    assert!(is_held());
    release();
    assert!(!is_held());
    assert_eq!(read("猫"), "猫[ねこ]");
}

#[test]
fn katakana_moves_to_hiragana_and_the_long_mark_stays() {
    assert_eq!(hiragana("キョウ"), "きょう");
    assert_eq!(hiragana("ラーメン"), "らーめん");
    assert_eq!(hiragana("ヴ"), "ゔ");
}

#[test]
fn the_c_door_says_each_word_and_its_reading() {
    let _alone = alone();
    let line = "猫を見た";
    let mut out = vec![0u8; 256];
    // SAFETY: both buffers live, of their lengths.
    let size = unsafe {
        qa_reading_draft(line.as_ptr(), line.len() as i64, out.as_mut_ptr(), out.len() as i64)
    };
    let said = std::str::from_utf8(&out[..size as usize]).unwrap();
    assert_eq!(said, "猫\u{1F}ねこ\u{1E}を\u{1F}\u{1E}見\u{1F}み\u{1E}た\u{1F}\u{1E}");
    // SAFETY: a null out asks the size only.
    let asked = unsafe {
        qa_reading_draft(line.as_ptr(), line.len() as i64, std::ptr::null_mut(), 0)
    };
    assert_eq!(asked, size);
}
