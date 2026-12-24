//! Which picture a movie shows at a time: one law for every reader that
//! walks forward to it — Media Foundation's, MediaCodec's, AVFoundation's.
//!
//! 🚨**THE LAST PICTURE THAT HAS COME, NOT THE NEXT ONE.** A picture stays
//! until the one after it: a screen recording has none while nothing moves,
//! a movie made of a GIF holds each as long as the GIF did. ↩️Each reader
//! walked to the first picture stamped at or after the time asked of it, and
//! took one more every read (🔬2026-12-25, Windows: twenty-four pictures at
//! 24, the ninth held a second — asked in that second it was the tenth after
//! a jump, and played on, the tenth, the eleventh, the twelfth…, running
//! ahead of the sound). Card a-movie-whose-last-picture-is-held-loses-
//! pictures.
//!
//! ⚠️A picture on time is taken as it comes, and none after it is asked for:
//! where each lasts as long as the next, a read is the steps it was.

use super::{PAST_THE_END, Why, sample_due, sample_reaches};

/// What one step of a reader came to.
pub(super) enum Step<P> {
    /// A picture, and its stamp on the reader's clock.
    Picture(i64, P),
    /// None yet: a gap, a change of format, a codec still filling.
    Nothing,
    /// The stream has no more.
    End,
}

/// The pictures a reader has come to since it was last moved.
pub(super) struct Walk<P> {
    /// The latest due by the time last asked for.
    shown: Option<(i64, P)>,
    /// The one after it, pulled and not yet due.
    ahead: Option<(i64, P)>,
    ended: bool,
    /// The movie's last picture's stamp, where the reader's own word that
    /// the stream has ended is not enough.
    last: Option<i64>,
}

impl<P> Walk<P> {
    pub(super) fn new(last: Option<i64>) -> Walk<P> {
        Walk { shown: None, ahead: None, ended: false, last }
    }

    /// Lets every picture go: the reader is moved, and walks from there.
    pub(super) fn restart(&mut self) {
        *self = Walk::new(self.last);
    }

    /// The picture shown at `target`, a `frame` being how long one lasts —
    /// `step` asked for the pictures before it, `steps` times at most.
    ///
    /// ⚠️Asked forward: a time before the last one asked is a
    /// [`restart`](Self::restart)'s.
    pub(super) fn to(
        &mut self,
        target: i64,
        frame: i64,
        steps: usize,
        mut step: impl FnMut() -> Result<Step<P>, Why>,
    ) -> Result<&P, Why> {
        let mut left = steps;
        while !self.come_to(target, frame)? {
            left = left.checked_sub(1).ok_or("no picture reached that frame")?;
            match step()? {
                Step::Picture(stamp, picture) => self.ahead = Some((stamp, picture)),
                Step::Nothing => {}
                Step::End => self.ended = true,
            }
        }
        self.shown.as_ref().map(|(_, picture)| picture).ok_or(PAST_THE_END.into())
    }

    /// Whether `shown` is the picture for `target` — moved on to the one
    /// ahead where that is due. False where another must be pulled to say.
    fn come_to(&mut self, target: i64, frame: i64) -> Result<bool, Why> {
        let on_time = |shown: &Option<(i64, P)>| shown.as_ref().is_some_and(|&(stamp, _)| sample_reaches(stamp, target, frame));
        if on_time(&self.shown) {
            return Ok(true);
        }
        match self.ahead.take() {
            Some(ahead) if self.shown.is_some() && !sample_due(ahead.0, target, frame) => {
                self.ahead = Some(ahead);
                Ok(true)
            }
            // Due — or the first there is, with nothing before it to show.
            Some(ahead) => {
                self.shown = Some(ahead);
                Ok(on_time(&self.shown))
            }
            None if !self.ended => Ok(false),
            // The last picture is held to the movie's end. ⛔Not one before
            // it: a reader that ends short of the last has ended falsely,
            // and is asked again (`reading.rs`).
            None => match (&self.shown, self.last) {
                (Some((stamp, _)), Some(last)) if !sample_reaches(*stamp, last, frame) => Err(PAST_THE_END.into()),
                (Some(_), _) => Ok(true),
                (None, _) => Err(PAST_THE_END.into()),
            },
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A frame's length, and a movie of pictures stamped so: picture `k` is
    /// the k-th of them.
    const FRAME: i64 = 10;

    /// Which picture each of `asked` shows, in frames, and how many steps
    /// each took — by one reader walked on, `None` where the end was said.
    fn walked(stamps: &[i64], last: Option<i64>, asked: impl IntoIterator<Item = i64>) -> Vec<(Option<usize>, usize)> {
        let (mut walk, mut next) = (Walk::new(last), 0);
        asked
            .into_iter()
            .map(|index| {
                let mut steps = 0;
                let picture = walk.to(index * FRAME, FRAME, 100, || {
                    steps += 1;
                    let picture = stamps.get(next).map_or(Step::End, |&stamp| Step::Picture(stamp, next));
                    next += 1;
                    Ok(picture)
                });
                (picture.map_or_else(|why| (why == PAST_THE_END).then_some(None).expect("the end"), |&k| Some(k)), steps)
            })
            .collect()
    }

    /// Which each shows, walked on from the first — held to be what a reader
    /// moved there shows.
    fn shown(stamps: &[i64], count: i64) -> Vec<Option<usize>> {
        let on: Vec<_> = walked(stamps, None, 0..count).into_iter().map(|(picture, _)| picture).collect();
        let after_a_jump: Vec<_> = (0..count).map(|index| walked(stamps, None, [index])[0].0).collect();
        assert_eq!(on, after_a_jump, "played on, and after a jump");
        on
    }

    #[test]
    fn a_picture_a_frame_is_that_frames_and_takes_one_step() {
        assert_eq!(
            walked(&[0, 10, 20, 30], None, 0..4),
            [(Some(0), 1), (Some(1), 1), (Some(2), 1), (Some(3), 1)],
            "none is asked for past the one on time"
        );
        // A tick early or late is on time still.
        assert_eq!(walked(&[1, 9, 21, 29], None, 0..4).iter().map(|read| read.1).sum::<usize>(), 4);
        assert_eq!(shown(&[1, 9, 21, 29], 4), [0, 1, 2, 3].map(Some));
    }

    #[test]
    fn a_picture_stays_until_the_one_after_it() {
        assert_eq!(shown(&[0, 10, 50, 60], 7), [0, 1, 1, 1, 1, 2, 3].map(Some), "held in the middle");
        assert_eq!(shown(&[0, 10], 5), [0, 1, 1, 1, 1].map(Some), "the last, to the movie's end");
        assert_eq!(shown(&[30, 40], 5), [0, 0, 0, 0, 1].map(Some), "the first, where none came before it");
        assert_eq!(shown(&[30, 33, 40], 5), [0, 0, 0, 0, 2].map(Some), "the first on time, and one a hair after it");
        assert_eq!(shown(&[0, 3, 6, 10, 20], 3), [0, 2, 4].map(Some), "more pictures than frames: the first on time");
        assert_eq!(shown(&[-20, -10, 0, 10], 2), [2, 3].map(Some), "those before the movie starts are passed");
    }

    // Media Foundation's reader now and then says 「the end」 of a frame the
    // movie holds (`reading.rs`): what it had come to is not held for it.
    #[test]
    fn an_end_said_before_the_last_picture_is_not_believed() {
        assert_eq!(walked(&[0, 10], Some(30), 0..3).last(), Some(&(None, 1)));
        assert_eq!(walked(&[0, 10, 20, 30], Some(30), 3..6), [(Some(3), 4), (Some(3), 1), (Some(3), 0)], "the end is asked once");
        assert_eq!(walked(&[], None, [0]), [(None, 1)], "no picture at all");
    }

    #[test]
    fn a_reader_moved_lets_its_pictures_go() {
        let mut walk = Walk::new(Some(60));
        let step = |stamp| move || Ok(Step::Picture(stamp, stamp));
        assert_eq!(walk.to(50, FRAME, 9, step(50)).copied().ok(), Some(50), "LIVENESS");
        walk.restart();
        assert_eq!(walk.to(10, FRAME, 9, step(10)).copied().ok(), Some(10));
        let ended = walk.to(20, FRAME, 9, || Ok(Step::End)).copied();
        assert_eq!(ended.err().as_deref(), Some(PAST_THE_END), "and still knows its last");
    }

    #[test]
    fn a_walk_that_comes_to_nothing_ends() {
        let mut walk = Walk::<()>::new(None);
        assert_eq!(walk.to(0, FRAME, 9, || Ok(Step::Nothing)).err().as_deref(), Some("no picture reached that frame"));
        assert_eq!(walk.to(0, FRAME, 9, || Err("it broke".into())).err().as_deref(), Some("it broke"));
    }
}
