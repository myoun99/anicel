//! The words a body puts on a buffer in the turn of what it encodes:
//! written on a chunk the CPU has mapped, and copied from there by the very
//! encoder whose passes read them ([`Recording::puts`], [`Encoding::puts`]).
//!
//! 🚨WHY NOT A WRITE OF THE QUEUE'S, NOR A BUFFER MADE FILLED (card
//! a-stroke-trails-three-times-tvpaints, 브러시/렌더링 2026-12-24): a write
//! runs at the head of the next submit, so a body that writes sends what the
//! bodies before it left encoded first, and one that comes after cannot join
//! it — a stroke's step went to the GPU in three submits. And for each write,
//! as for each buffer made filled, wgpu makes a staging buffer in the
//! device's memory and lets it go. 🔬The engine's thread sampled over two
//! thousand steps of a stroke, the main PC at work beside it: a pile 1.7 ms,
//! 42 % of it its submit and 24 % its write; a compose 0.7 ms, 47 % of it the
//! buffer of its plan. The step whole took it 3.9 ms, and 2.9 so (thirteen
//! runs of six hundred steps, by turns).
//!
//! [`Encoding::puts`]: crate::device::Encoding::puts

use std::sync::{Arc, Mutex, PoisonError};

use crate::device::{Engine, Submission};
use crate::kernels::shared::{Encoded, Held};
use crate::submits::now_micros;

/// The bytes of a chunk: the words of a stroke's step over a cut of sixty
/// rows are a small part of it.
const CHUNK: u64 = 256 << 10;

/// The chunks kept: one a submit, for a GPU as far behind as the screen's
/// pictures let it be.
const KEPT: usize = 4;

/// The chunks no encoder has, each the CPU's to write.
#[derive(Clone, Default)]
pub(crate) struct Uploads(Arc<Mutex<Vec<wgpu::Buffer>>>);

impl Uploads {
    /// What `went` leaves to do, done: it is in the submission `till`.
    pub(crate) fn gone(&self, went: Went, till: Option<&Submission>) {
        self.come_back(went.chunks);
        for ask in went.asks {
            ask(till.cloned());
        }
    }

    /// A chunk of `bytes` at least, the CPU's to write: a kept one, or one
    /// made — as long as is asked, where that is past [`CHUNK`].
    fn chunk(&self, device: &wgpu::Device, bytes: u64) -> wgpu::Buffer {
        let mut kept = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        let serves = if bytes <= CHUNK { kept.pop() } else { None };
        serves.unwrap_or_else(|| {
            device.create_buffer(&wgpu::BufferDescriptor {
                label: Some("uploads"),
                size: bytes.max(CHUNK),
                usage: wgpu::BufferUsages::MAP_WRITE | wgpu::BufferUsages::COPY_SRC,
                mapped_at_creation: true,
            })
        })
    }

    /// `went`, copied from by what was just submitted: each kept again once
    /// the GPU has read it — but one longer than a chunk, and those past
    /// [`KEPT`]. ⛔Asked behind the submit: the device refuses a submit that
    /// copies from a buffer asked to be mapped.
    pub(crate) fn come_back(&self, went: Vec<wgpu::Buffer>) {
        for chunk in went.into_iter().filter(|chunk| chunk.size() == CHUNK) {
            let (kept, its) = (self.0.clone(), chunk.clone());
            chunk.map_async(wgpu::MapMode::Write, .., move |mapped| {
                let mut kept = kept.lock().unwrap_or_else(PoisonError::into_inner);
                if mapped.is_ok() && kept.len() < KEPT {
                    kept.push(its);
                }
            });
        }
    }
}

/// What asks for the poll of what a submission holds, once it has gone.
pub(crate) type AsksOfIt = Box<dyn FnOnce(Option<Submission>) + Send>;

/// An encoder, and the chunks what it puts goes up through.
pub(crate) struct Recording {
    /// Behind it, what `held` holds ([`Self::encoder`]).
    encoder: wgpu::CommandEncoder,
    held: Held,
    /// The last is written from `used` on.
    chunks: Vec<wgpu::Buffer>,
    used: u64,
    /// Who is to be told once the GPU is through with what is encoded here
    /// ([`Queue::asked_of_the_open`](crate::device::Queue)).
    asks: Vec<AsksOfIt>,
    /// When it was begun, on the submits' clock ([`now_micros`]).
    begun: i64,
}

/// What a [`Recording`] submitted leaves to do: its chunks to ask back
/// ([`Uploads::come_back`]), and the polls asked of it.
#[derive(Default)]
pub(crate) struct Went {
    pub(crate) chunks: Vec<wgpu::Buffer>,
    pub(crate) asks: Vec<AsksOfIt>,
}

impl From<wgpu::CommandEncoder> for Recording {
    fn from(encoder: wgpu::CommandEncoder) -> Self {
        Self { encoder, held: Held::default(), chunks: Vec::new(), used: 0, asks: Vec::new(), begun: now_micros() }
    }
}

impl Recording {
    pub(crate) fn new(device: &wgpu::Device) -> Self {
        device.create_command_encoder(&wgpu::CommandEncoderDescriptor::default()).into()
    }

    /// The encoder, for what is no dispatch: what was held goes ahead of it.
    pub(crate) fn encoder(&mut self) -> &mut wgpu::CommandEncoder {
        self.held.go_on(&mut self.encoder);
        &mut self.encoder
    }

    /// `dispatches` behind all it has, in one pass with the dispatches they
    /// follow ([`Held`]).
    pub(crate) fn computes(&mut self, engine: &Engine, dispatches: &[Encoded]) {
        self.held.holds(engine, &mut self.encoder, dispatches);
    }

    /// Whether a dispatch it holds reads or writes `buffer`: what is put
    /// there goes behind them, and parts them from what comes after.
    pub(crate) fn binds(&self, buffer: &wgpu::Buffer) -> bool {
        self.held.binds(buffer)
    }

    /// `bytes` — a whole number of words — on `onto` from its byte `at` for
    /// what is encoded after this: what was encoded before reads what was
    /// there. A device that is gone maps nothing, and nothing is written,
    /// as [`Engine::filled`](crate::device::Engine::filled) has it.
    pub(crate) fn puts(
        &mut self,
        (device, uploads): (&wgpu::Device, &Uploads),
        (onto, at): (&wgpu::Buffer, u64),
        bytes: &[u8],
    ) {
        let length = bytes.len() as u64;
        if length == 0 {
            return;
        }
        let chunk = match self.chunks.last() {
            Some(chunk) if self.used + length <= chunk.size() => chunk,
            _ => {
                self.used = 0;
                self.chunks.push(uploads.chunk(device, length));
                &self.chunks[self.chunks.len() - 1]
            }
        };
        if let Ok(mut mapped) = chunk.get_mapped_range_mut(self.used..self.used + length) {
            mapped.slice(..).copy_from_slice(bytes);
        }
        if self.held.binds(onto) {
            self.held.go_on(&mut self.encoder);
        }
        self.encoder.copy_buffer_to_buffer(chunk, self.used, onto, at, length);
        self.used = (self.used + length).next_multiple_of(wgpu::MAP_ALIGNMENT);
    }

    /// Has `ask` told of the submission this goes in.
    pub(crate) fn asked(&mut self, ask: AsksOfIt) {
        self.asks.push(ask);
    }

    /// How long ago it was begun, in microseconds, and how many are to be
    /// told of it.
    pub(crate) fn stands(&self) -> (i64, usize) {
        ((now_micros() - self.begun).max(0), self.asks.len())
    }

    /// Its commands, to submit, and what is left to do once they are: the
    /// chunks they copy from are the device's till then.
    pub(crate) fn finish(mut self) -> (wgpu::CommandBuffer, Went) {
        self.held.go_on(&mut self.encoder);
        for chunk in &self.chunks {
            chunk.unmap();
        }
        (self.encoder.finish(), Went { chunks: self.chunks, asks: self.asks })
    }
}

#[cfg(test)]
mod tests {
    use std::time::{Duration, Instant};

    use super::{CHUNK, KEPT, Recording, Uploads};
    use crate::device::{Encoding, Engine, Sent};
    use crate::testing::a_device_of_its_own;

    impl Uploads {
        /// How many chunks no encoder has.
        fn kept(&self) -> usize {
            self.0.lock().expect("the chunks").len()
        }
    }

    fn made(engine: &Engine, size: u64) -> wgpu::Buffer {
        engine.device().create_buffer(&wgpu::BufferDescriptor {
            label: Some("put on"),
            size,
            usage: wgpu::BufferUsages::COPY_SRC | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        })
    }

    fn submitted(engine: &Engine) -> u64 {
        engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number)
    }

    /// The GPU done, and what it had read come back.
    fn through(engine: &Engine) {
        engine.wait().expect("the GPU done");
    }

    // What reads a buffer reads what was put on it before that, not after:
    // a kept plan is put on by each body in turn.
    #[test]
    fn what_is_put_is_read_from_its_turn_on() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let (plan, first, second) = (made(engine, 8), made(engine, 8), made(engine, 8));
        let before = submitted(engine);
        let mut encoding = Encoding::new(engine);
        encoding.puts(&plan, 0, &[1, 2, 3, 4, 5, 6, 7, 8]);
        encoding.encoder().copy_buffer_to_buffer(&plan, 0, &first, 0, 8);
        encoding.puts(&plan, 4, &[9; 4]);
        encoding.puts(&plan, 0, &[]);
        encoding.encoder().copy_buffer_to_buffer(&plan, 0, &second, 0, 8);
        encoding.submit();
        assert_eq!(submitted(engine) - before, 1, "one submit");
        assert_eq!(engine.read_buffer(&first).expect("a read"), [1, 2, 3, 4, 5, 6, 7, 8]);
        assert_eq!(engine.read_buffer(&second).expect("a read"), [1, 2, 3, 4, 9, 9, 9, 9]);
    }

    // A chunk is written again only once the GPU has read it, and one serves
    // submit after submit where it is through with each.
    #[test]
    fn a_chunk_comes_back_once_it_is_read_and_is_written_again() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let uploads = &engine.queue.uploads;
        assert_eq!(uploads.kept(), 0);
        for round in 0..3u8 {
            let onto = made(engine, 4);
            let mut encoding = Encoding::new(engine);
            encoding.puts(&onto, 0, &[round; 4]);
            assert_eq!(uploads.kept(), 0, "round {round}: it is the encoder's");
            encoding.submit();
            through(engine);
            assert_eq!(uploads.kept(), 1, "round {round}: back, and no other made");
            assert_eq!(engine.read_buffer(&onto).expect("a read"), [round; 4]);
        }
        // Encoders open at once have a chunk each, and no more are kept
        // than [`KEPT`].
        let ontos: Vec<_> = (0..KEPT + 2).map(|_| made(engine, 4)).collect();
        let recordings: Vec<_> = ontos
            .iter()
            .zip(0u8..)
            .map(|(onto, round)| {
                let mut recording = Recording::new(&engine.device());
                recording.puts((&engine.device(), uploads), (onto, 0), &[round; 4]);
                recording
            })
            .collect();
        for recording in recordings {
            let (commands, went) = recording.finish();
            engine.queue.submit([commands]);
            uploads.gone(went, None);
        }
        through(engine);
        assert_eq!(uploads.kept(), KEPT);
        for (onto, round) in ontos.iter().zip(0u8..) {
            assert_eq!(engine.read_buffer(onto).expect("a read"), [round; 4]);
        }
    }

    // What one chunk has no room for goes on another, and what no chunk has
    // on one made for it, which is not kept.
    #[test]
    fn what_a_chunk_has_no_room_for_is_put_whole() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let uploads = &engine.queue.uploads;
        let whole = |length: u64, seed: u32| -> Vec<u8> {
            (0..length as u32 / 4).flat_map(|word| (word * 31 + seed).to_le_bytes()).collect()
        };
        let lengths = [CHUNK - 16, 4, 4, 12, CHUNK, CHUNK + 4, 4];
        let ontos = lengths.map(|length| made(engine, length));
        let mut encoding = Encoding::new(engine);
        for ((onto, length), seed) in ontos.iter().zip(lengths).zip(0..) {
            encoding.puts(onto, 0, &whole(length, seed));
        }
        encoding.submit();
        for ((onto, length), seed) in ontos.iter().zip(lengths).zip(0..) {
            assert!(engine.read_buffer(onto).expect("a read") == whole(length, seed), "{length} bytes");
        }
        through(engine);
        assert_eq!(uploads.kept(), 4, "four chunks");
        let kept: Vec<_> = uploads.0.lock().expect("the chunks").iter().map(|chunk| chunk.size()).collect();
        assert_eq!(kept, [CHUNK; 4], "and the longer one let go");
        // And none kept is taken for one it does not fit.
        let long = whole(CHUNK + 4, 9);
        let mut encoding = Encoding::new(engine);
        encoding.puts(&ontos[5], 0, &long);
        encoding.submit();
        assert!(engine.read_buffer(&ontos[5]).expect("a read") == long);
    }

    // The bodies handed over unwaited put what they read in their turns on
    // one encoder: one submit, where a write of the queue's in each had made
    // it as many.
    #[test]
    fn bodies_that_put_on_one_buffer_in_turn_share_one_submit() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let plan = made(engine, 4);
        let outs = [made(engine, 4), made(engine, 4), made(engine, 4)];
        let before = submitted(engine);
        let (go, wait) = std::sync::mpsc::channel::<()>();
        engine.posted(move || wait.recv().ok());
        for (out, body) in outs.iter().zip(1u8..) {
            let (its, plan, out) = (Sent(engine.clone()), plan.clone(), out.clone());
            engine.posted(move || {
                let engine = its.taken();
                let mut encoding = Encoding::new(&engine);
                encoding.puts(&plan, 0, &[body; 4]);
                encoding.encoder().copy_buffer_to_buffer(&plan, 0, &out, 0, 4);
                Some(())
            });
        }
        go.send(()).expect("the hold waits");
        let asked_by = Instant::now() + Duration::from_secs(5);
        while submitted(engine) == before && Instant::now() < asked_by {
            std::thread::sleep(Duration::from_millis(5));
        }
        through(engine);
        assert_eq!(submitted(engine) - before, 1);
        for (out, body) in outs.iter().zip(1u8..) {
            assert_eq!(engine.read_buffer(out).expect("a read"), [body; 4]);
        }
        assert_eq!(engine.queue.uploads.kept(), 1, "and one chunk");
        // Left open, and taken along by what is submitted next.
        let (its, onto) = (Sent(engine.clone()), plan.clone());
        engine.posted(move || {
            let engine = its.taken();
            Encoding::new(&engine).puts(&onto, 0, &[9; 4]);
            engine.queue.submit([]);
            Some(())
        });
        through(engine);
        assert_eq!(engine.read_buffer(&plan).expect("a read"), [9; 4]);
        assert_eq!(engine.queue.uploads.kept(), 1, "the chunk back from that too");
    }

    // A device that is gone maps nothing: what is put on it is written
    // nowhere, and nothing panics.
    #[test]
    fn what_is_put_on_a_device_that_is_gone_panics_nowhere() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let onto = made(engine, 4);
        let put = || {
            let mut encoding = Encoding::new(engine);
            encoding.puts(&onto, 0, &[7; 4]);
            encoding.submit();
        };
        put();
        through(engine);
        engine.device().destroy();
        put();
        put();
        assert_eq!(engine.wait(), None);
    }
}
