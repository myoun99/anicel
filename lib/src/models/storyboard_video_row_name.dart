/// The name of a track's V row — its label, the chip it shows picked up
/// (I-39), the sheet's group, what the open door calls a track of a kind
/// this build has no word for — by its place among the tracks: the first
/// is Cut, and a film has one track (전제 8); one past it is numbered.
/// 🗣️F-491 (유저 2026-10-27): 「콘티패널의 비디오행, 이름 Cut으로 변경」.
/// ↩️Video from F-322 (유저 2026-10-09: 「V행 이제 이름 V1행이아니라
/// Video나 Cut으로 하고싶음. Video로하자」), and V1, V2, … before that.
/// ↩️It lived in the storyboard panel till the open door's notice named a
/// track by it (저장 2026-12-11).
String storyboardVideoRowName(int index) =>
    index == 0 ? 'Cut' : 'Cut ${index + 1}';
