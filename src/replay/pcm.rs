//! Lossless replay audio. Keep callback timing even when the entire packet is
//! zero, and write a snapshot without allocating a clip-sized PCM buffer.
use super::{packet_starts, pcm_peak};
use std::{
    collections::VecDeque,
    io::{self, BufWriter, Write},
    sync::Arc,
    time::{Duration, Instant},
};

#[derive(Clone)]
pub(super) struct Chunk {
    pub end: Instant,
    len: usize,
    data: Option<Arc<[u8]>>,
}

impl Chunk {
    pub fn new(end: Instant, bytes: &[u8]) -> Self {
        // Exact zeros only. A quiet mic, negative zero and even a single
        // nonzero byte are retained verbatim. No gate or format conversion.
        let data = bytes.iter().any(|&b| b != 0).then(|| Arc::from(bytes));
        Self { end, len: bytes.len(), data }
    }
}

#[derive(Default)]
pub(super) struct Ring {
    pub chunks: VecDeque<Chunk>,
    // Count logical bytes, including silent packets, for the same time limits.
    bytes: usize,
}

impl Ring {
    pub fn push(&mut self, chunk: Chunk, max: usize, age: Duration) {
        let now = chunk.end;
        self.bytes += chunk.len;
        self.chunks.push_back(chunk);
        self.prune(now, max, age);
    }

    pub fn prune(&mut self, now: Instant, max: usize, age: Duration) {
        while self.chunks.front().is_some_and(|c| {
            self.bytes > max || now.saturating_duration_since(c.end) > age
        }) {
            self.bytes -= self.chunks.pop_front().unwrap().len;
        }
    }
}

pub(super) struct Snapshot {
    pub automatic: bool,
    pub label: String,
    pub encoding: &'static str,
    pub rate: u32,
    pub channels: u16,
    pub frame_bytes: usize,
    pub start: Instant,
    pub frames: usize,
    pub chunks: Vec<Chunk>,
}

fn write_zeros(out: &mut impl Write, mut count: usize) -> io::Result<()> {
    const SILENCE: &[u8] = &[0; 16384];
    while count != 0 {
        let n = count.min(SILENCE.len());
        out.write_all(&SILENCE[..n])?;
        count -= n;
    }
    Ok(())
}

impl Snapshot {
    pub fn silent(&self) -> bool {
        self.chunks.iter().all(|c| c.data.is_none())
    }

    pub fn write_pcm(&self, output: impl Write, measure_peak: bool) -> io::Result<f32> {
        let mut out = BufWriter::with_capacity(64 * 1024, output);
        let mut packets: Vec<_> = self.chunks.iter().map(|chunk| {
            let offset = if chunk.end >= self.start {
                chunk.end.duration_since(self.start).as_secs_f64()
            } else {
                -self.start.duration_since(chunk.end).as_secs_f64()
            };
            ((offset * f64::from(self.rate)).round() as i64, chunk.len / self.frame_bytes)
        }).collect();
        let starts = packet_starts(&packets, self.rate);
        // Each continuous run ends at its last callback. Runs are ordered by
        // end time, but jitter can push a later run back into an earlier one.
        // Clip earlier writes from the right so the later samples still win.
        let mut limit = self.frames as i64;
        for ((_, count), &first) in packets.iter_mut().zip(&starts).rev() {
            *count = (*count).min((limit - first).max(0) as usize);
            limit = limit.min(first);
        }

        let mut written = 0;
        let mut peak = 0.0f32;
        for ((chunk, first), (_, count)) in self.chunks.iter().zip(starts).zip(packets) {
            let Some(data) = &chunk.data else { continue };
            let src = (-first).max(0) as usize;
            if src >= count { continue; }
            let dst = first.max(0) as usize;
            write_zeros(&mut out, (dst - written) * self.frame_bytes)?;
            let samples = &data[src * self.frame_bytes..count * self.frame_bytes];
            if measure_peak { peak = peak.max(pcm_peak(samples)); }
            out.write_all(samples)?;
            written = dst + count - src;
        }
        write_zeros(&mut out, (self.frames - written) * self.frame_bytes)?;
        out.flush()?;
        Ok(peak)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn clip(rate: u32, frames: usize, frame_bytes: usize) -> Snapshot {
        Snapshot {
            automatic: false, label: "test".into(), encoding: "f32le", rate,
            channels: 2, frame_bytes, start: Instant::now(), frames, chunks: Vec::new(),
        }
    }

    #[test]
    fn silent_packets_keep_time_limits_and_quiet_audio() {
        let mut ring = Ring::default();
        let now = Instant::now();
        let age = Duration::from_secs(1);
        let mut bytes = [0u8; 3840];
        for i in 0..100 {
            ring.push(Chunk::new(now + Duration::from_millis(i * 10), &bytes), 50 * bytes.len(), age);
        }
        assert_eq!(ring.chunks.len(), 50);
        assert_eq!(ring.bytes, 50 * bytes.len());
        assert!(ring.chunks.iter().all(|c| c.data.is_none()));
        bytes[3839] = 1;
        ring.push(Chunk::new(now + age, &bytes), 50 * bytes.len(), age);
        assert_eq!(ring.chunks.back().unwrap().data.as_deref(), Some(bytes.as_slice()));
        ring.prune(now + age + age, usize::MAX, age);
        assert_eq!(ring.chunks.len(), 1);
    }

    #[test]
    fn streamed_pcm_matches_the_original_layout() {
        // Exercise silence, scheduler jitter, both boundaries, and a resumed
        // process whose first samples overlap the preceding run.
        for frame_bytes in [2, 4, 8, 24] {
            for offsets in [
                vec![], vec![2, 6, 10, 24, 28, 100], vec![6, 10, 21, 22, 23, 24, 25, 47],
                vec![1, 15, 15, 15, 16, 17, 18, 19, 32, 36, 39, 43],
            ] {
                let mut s = clip(64, 40, frame_bytes);
                let packets: Vec<_> = offsets.iter().map(|&n| (n, 4)).collect();
                let mut expected = vec![0u8; s.frames * frame_bytes];
                for (i, first) in packet_starts(&packets, s.rate).into_iter().enumerate() {
                    let bytes = vec![if i % 3 == 1 { 0 } else { i as u8 + 1 }; 4 * frame_bytes];
                    let end = s.start + Duration::from_secs_f64(offsets[i] as f64 / 64.0);
                    s.chunks.push(Chunk::new(end, &bytes));
                    let src = (-first).max(0) as usize;
                    let dst = first.max(0) as usize;
                    if src >= 4 || dst >= s.frames { continue; }
                    let n = (4 - src).min(s.frames - dst) * frame_bytes;
                    expected[dst*frame_bytes..dst*frame_bytes+n]
                        .copy_from_slice(&bytes[src*frame_bytes..src*frame_bytes+n]);
                }
                let mut actual = Vec::new();
                let peak = s.write_pcm(&mut actual, frame_bytes == 8).unwrap();
                assert_eq!(expected, actual);
                if frame_bytes == 8 { assert_eq!(peak, pcm_peak(&expected)); }
            }
        }
    }

    #[test]
    fn twenty_minute_silence_has_bounded_writes_and_propagates_errors() {
        #[derive(Default)]
        struct Sink { bytes: usize, largest: usize, fail: bool }
        impl Write for Sink {
            fn write(&mut self, data: &[u8]) -> io::Result<usize> {
                if self.fail { return Err(io::Error::other("disk full")); }
                self.largest = self.largest.max(data.len());
                self.bytes += data.len();
                Ok(data.len())
            }
            fn flush(&mut self) -> io::Result<()> { Ok(()) }
        }
        let s = clip(48000, 1200 * 48000, 8);
        assert!(s.silent());
        let mut sink = Sink::default();
        assert_eq!(s.write_pcm(&mut sink, true).unwrap(), 0.0);
        assert_eq!(sink.bytes, 460_800_000);
        assert!(sink.largest <= 64 * 1024);
        sink.fail = true;
        assert!(s.write_pcm(&mut sink, false).is_err());
    }
}
