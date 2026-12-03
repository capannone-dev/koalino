//! Specifies the recording's input level for the desktop level meter (#226): the loudness of the
//! last ~100 ms on a 0–1 scale from −60 to 0 dBFS (a full-scale sine is 0 dBFS), 0 while paused,
//! −1 with no recording.

use super::input_level::{InputLevel, LEVEL_WINDOW_SAMPLES, NO_RECORDING, level_of_tail};

/// `count` samples of a sine at `amplitude` (of full scale), 440 Hz at 16 kHz.
fn sine(amplitude: f64, count: usize) -> Vec<i16> {
    (0..count)
        .map(|index| {
            let phase = 2.0 * std::f64::consts::PI * 440.0 * index as f64 / 16_000.0;
            (phase.sin() * amplitude * f64::from(i16::MAX)).round() as i16
        })
        .collect()
}

#[test]
fn silence_reads_zero() {
    assert_eq!(level_of_tail(&[vec![0; 3_200]]), 0.0);
}

#[test]
fn a_full_scale_sine_reads_about_one() {
    let level = level_of_tail(&[sine(1.0, 3_200)]);
    assert!((level - 1.0).abs() < 0.01, "{level}");
}

#[test]
fn a_sine_at_minus_20_dbfs_reads_about_two_thirds() {
    let level = level_of_tail(&[sine(0.1, 3_200)]);
    assert!((level - 2.0 / 3.0).abs() < 0.01, "{level}");
}

#[test]
fn only_the_last_window_counts_across_blocks() {
    // Loud audio long ago, then a window of silence split over two blocks.
    let blocks = vec![
        sine(1.0, 8_000),
        vec![0; LEVEL_WINDOW_SAMPLES / 2],
        vec![0; LEVEL_WINDOW_SAMPLES / 2],
    ];
    assert_eq!(level_of_tail(&blocks), 0.0);
}

#[test]
fn no_audio_leaves_nothing_to_measure() {
    assert_eq!(level_of_tail(&[]), 0.0);
}

#[test]
fn the_shared_level_says_no_recording_paused_and_heard() {
    let level = InputLevel::new();
    assert_eq!(level.get(), NO_RECORDING);
    level.started();
    assert_eq!(level.get(), 0.0);
    level.heard(&[sine(1.0, 3_200)]);
    assert!(level.get() > 0.9);
    level.paused();
    assert_eq!(level.get(), 0.0);
    level.heard(&[sine(1.0, 3_200)]);
    assert_eq!(
        level.get(),
        0.0,
        "audio while paused does not move the meter"
    );
    level.started();
    level.stopped();
    assert_eq!(level.get(), NO_RECORDING);
}
