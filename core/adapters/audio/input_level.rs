//! The recording's input level, for the level meter on computers (#226).
//!
//! The loudness of the last ~100 ms of captured audio, as the RMS level on a 0–1 scale from
//! −60 dBFS (0) to 0 dBFS (1), where a full-scale sine is 0 dBFS. It is kept in an atomic so the
//! app reads it about 15 times a second without taking the runtime's lock, and so a long stop
//! never delays it. Only this number leaves the recorder: samples are never kept or logged.

use std::sync::atomic::{AtomicU32, Ordering};

/// The level reported when no recording is active.
pub const NO_RECORDING: f32 = -1.0;

/// How many samples the level is measured over: 100 ms of 16 kHz audio.
pub const LEVEL_WINDOW_SAMPLES: usize = 1_600;

/// The quietest level shown, in dBFS; anything quieter reads 0.
const FLOOR_DBFS: f64 = -60.0;

/// The level of the last `LEVEL_WINDOW_SAMPLES` samples of `blocks` (16 kHz mono PCM16, oldest
/// first).
///
/// Inputs: The blocks just captured. Outputs: 0–1 (0 for silence or no audio).
/// Side effects: None.
pub fn level_of_tail(blocks: &[Vec<i16>]) -> f32 {
    let mut sum_of_squares = 0.0_f64;
    let mut counted = 0_usize;
    'blocks: for block in blocks.iter().rev() {
        for sample in block.iter().rev() {
            if counted == LEVEL_WINDOW_SAMPLES {
                break 'blocks;
            }
            let value = f64::from(*sample) / f64::from(i16::MAX);
            sum_of_squares += value * value;
            counted += 1;
        }
    }
    if counted == 0 || sum_of_squares == 0.0 {
        return 0.0;
    }
    let rms = (sum_of_squares / counted as f64).sqrt();
    // A full-scale sine has an RMS of 1/√2; it is the 0 dBFS reference.
    let dbfs = 20.0 * (rms * std::f64::consts::SQRT_2).log10();
    (((dbfs - FLOOR_DBFS) / -FLOOR_DBFS).clamp(0.0, 1.0)) as f32
}

/// The level shared between the recorder, which writes it, and the app, which reads it.
#[derive(Debug)]
pub struct InputLevel {
    /// The level's `f32` bits.
    bits: AtomicU32,
    /// Whether the recording is paused, so audio does not move the meter.
    paused: AtomicU32,
}

impl Default for InputLevel {
    fn default() -> Self {
        Self::new()
    }
}

impl InputLevel {
    /// A level with no recording.
    ///
    /// Outputs: The level. Side effects: None.
    pub const fn new() -> Self {
        Self {
            bits: AtomicU32::new(NO_RECORDING.to_bits()),
            paused: AtomicU32::new(0),
        }
    }

    /// The current level: 0–1, 0 while paused, or `NO_RECORDING`.
    ///
    /// Outputs: The level. Side effects: None.
    pub fn get(&self) -> f32 {
        f32::from_bits(self.bits.load(Ordering::Relaxed))
    }

    fn set(&self, level: f32) {
        self.bits.store(level.to_bits(), Ordering::Relaxed);
    }

    /// A recording started or resumed. Side effects: The level reads 0 until audio comes.
    pub fn started(&self) {
        self.paused.store(0, Ordering::Relaxed);
        self.set(0.0);
    }

    /// The recording paused. Side effects: The level reads 0 until it resumes.
    pub fn paused(&self) {
        self.paused.store(1, Ordering::Relaxed);
        self.set(0.0);
    }

    /// The recording stopped. Side effects: The level reads `NO_RECORDING`.
    pub fn stopped(&self) {
        self.paused.store(0, Ordering::Relaxed);
        self.set(NO_RECORDING);
    }

    /// Captured audio arrived. Inputs: The blocks (only scanned). Side effects: Updates the
    /// level, unless no recording runs or it is paused.
    pub fn heard(&self, blocks: &[Vec<i16>]) {
        if self.paused.load(Ordering::Relaxed) != 0 || self.get() < 0.0 {
            return;
        }
        if blocks.iter().all(Vec::is_empty) {
            return;
        }
        self.set(level_of_tail(blocks));
    }
}
