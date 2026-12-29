//! What goes behind the hand ([`Engine::posted_behind`]): the bodies handed after
//! it go between its pieces, and what it reads outlives it.

use std::sync::atomic::AtomicBool;

use super::*;
use crate::testing::a_device_of_its_own;

/// A submit, as one piece of what goes behind.
fn a_piece(engine: &Engine) {
    engine.queue.submit([]);
    engine.piece_went(1.0);
}

/// Handed the engine to go behind, and what tells how it went.
fn handed(
    engine: &Engine,
    body: impl FnOnce(&Engine) -> Option<()> + Send + 'static,
) -> mpsc::Receiver<Result<(), String>> {
    let (tell, told) = mpsc::channel();
    engine.posted_behind(body, move |went| tell.send(went.map(|_| ())).expect("heard"));
    told
}

fn heard<T>(told: &mpsc::Receiver<T>) -> T {
    told.recv_timeout(WAIT_LIMIT).expect("told")
}

#[test]
fn what_a_hand_asks_for_goes_between_the_pieces() {
    let turn = a_device_of_its_own();
    let engine = turn.engine();
    let gpu = engine.polls_held();
    let (says, said) = mpsc::channel();
    let told = handed(&engine, move |engine| {
        a_piece(engine);
        says.send("one").expect("heard");
        a_piece(engine);
        says.send("two").expect("heard");
        Some(())
    });
    assert_eq!(heard(&said), "one", "one more is handed than the GPU is through with");
    // Run while the GPU is through with nothing: the turn is left.
    assert_eq!(engine.on_thread(|| Some(7)), Some(7));
    assert!(said.try_recv().is_err(), "it waits till the GPU is through with the first");
    assert!(told.try_recv().is_err());
    drop(gpu);
    assert_eq!(heard(&said), "two");
    assert_eq!(heard(&told), Ok(()));
}

#[test]
fn what_is_less_than_a_piece_waits_for_none() {
    let turn = a_device_of_its_own();
    let engine = turn.engine();
    let gpu = engine.polls_held();
    let (says, said) = mpsc::channel();
    let told = handed(&engine, move |engine| {
        for _ in 0..4 {
            engine.queue.submit([]);
            engine.piece_went(A_PIECE / 5.0);
        }
        says.send(()).expect("heard");
        Some(())
    });
    heard(&said);
    drop(gpu);
    assert_eq!(heard(&told), Ok(()));
}

#[test]
fn a_body_in_turn_keeps_its_turn_whatever_it_hands_the_gpu() {
    let turn = a_device_of_its_own();
    let engine = turn.engine();
    let gpu = engine.polls_held();
    assert_eq!(
        engine.on_thread(|| {
            (0..3).for_each(|_| a_piece(&engine));
            Some(goes_behind())
        }),
        Some(false),
    );
    drop(gpu);
}

#[test]
fn one_goes_behind_at_a_time_and_says_why_it_failed() {
    let turn = a_device_of_its_own();
    let engine = turn.engine();
    let gpu = engine.polls_held();
    let (says, said) = mpsc::channel();
    let second = says.clone();
    let first_told = handed(&engine, move |engine| {
        a_piece(engine);
        says.send("first").expect("heard");
        a_piece(engine);
        says.send("first again").expect("heard");
        fail("its own reason")
    });
    let second_told = handed(&engine, move |_| {
        second.send("second").expect("heard");
        Some(())
    });
    assert_eq!(heard(&said), "first");
    assert_eq!(engine.on_thread(|| Some(7)), Some(7));
    assert!(said.try_recv().is_err(), "the second waits for the first's end");
    drop(gpu);
    assert_eq!(heard(&said), "first again");
    assert_eq!(heard(&said), "second");
    assert_eq!(heard(&first_told), Err("a body handed over unwaited failed: its own reason".to_owned()));
    assert_eq!(heard(&second_told), Ok(()), "its own word, not the first's");
}

/// Says when it is dropped.
struct Dropped(Arc<AtomicBool>);

impl Drop for Dropped {
    fn drop(&mut self) {
        self.0.store(true, Ordering::Release);
    }
}

#[test]
fn what_is_let_go_of_meanwhile_is_kept_till_it_is_through() {
    let turn = a_device_of_its_own();
    let engine = turn.engine();
    for waited in [true, false] {
        let gpu = engine.polls_held();
        let gone = Arc::new(AtomicBool::new(false));
        let read = engine.hands(Dropped(gone.clone()));
        let (says, said) = mpsc::channel();
        let seen = gone.clone();
        let told = handed(&engine, move |engine| {
            a_piece(engine);
            says.send(()).expect("heard");
            a_piece(engine);
            seen.load(Ordering::Acquire).then(|| fail::<()>("gone under it")).map_or(Some(()), |none| none)
        });
        heard(&said);
        // SAFETY: handed out above, and let go of once.
        unsafe { if waited { let_go(read) } else { let_go_unwaited(read) } };
        assert_eq!(engine.on_thread(|| Some(7)), Some(7), "in turn behind the free");
        assert!(!gone.load(Ordering::Acquire), "what goes behind may read it yet");
        drop(gpu);
        assert_eq!(heard(&told), Ok(()));
        // The frees are its job's last: one more turn is behind them.
        assert_eq!(engine.on_thread(|| Some(7)), Some(7));
        assert!(gone.load(Ordering::Acquire), "and is gone with it");
    }
}

#[test]
fn what_the_next_may_read_outlasts_the_one_before_it() {
    let turn = a_device_of_its_own();
    let engine = turn.engine();
    let gpu = engine.polls_held();
    let gone = Arc::new(AtomicBool::new(false));
    let read = engine.hands(Dropped(gone.clone()));
    let first = handed(&engine, |engine| {
        a_piece(engine);
        a_piece(engine);
        Some(())
    });
    let seen = gone.clone();
    let next = handed(&engine, move |_| match seen.load(Ordering::Acquire) {
        true => fail("gone under it"),
        false => Some(()),
    });
    // Let go of behind both, and read by the second.
    // SAFETY: handed out above, and let go of once.
    unsafe { let_go(read) };
    drop(gpu);
    assert_eq!(heard(&first), Ok(()));
    assert_eq!(heard(&next), Ok(()));
    assert_eq!(engine.on_thread(|| Some(7)), Some(7));
    assert!(gone.load(Ordering::Acquire), "and is gone with it");
}
