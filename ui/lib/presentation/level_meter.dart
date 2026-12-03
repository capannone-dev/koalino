// The microphone level meter on computers (#226): a row of bars that follow the loudness of what
// the recording hears, about 15 times a second, holding the loudest for a second. Loudness at the
// top (clipping) shows in the error colour. It reads the core only while it is on screen and the
// recording runs.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:note_taker_ui/infrastructure/input_level.dart';
import 'package:note_taker_ui/l10n/l10n.dart';

/// How often the meter reads the level.
const Duration levelMeterInterval = Duration(milliseconds: 66);

/// How long the loudest recent level stays marked.
const Duration _peakHold = Duration(seconds: 1);

/// From this level the sound is clipping.
const double _clippingLevel = 0.98;

/// Bars of the microphone level.
final class LevelMeter extends StatefulWidget {
  /// Creates the meter.
  ///
  /// Inputs: `active`, whether to read (a running, unpaused recording); `read`, the level's
  /// source (the core by default; tests pass their own); the number of `bars`.
  /// Outputs: The meter. Side effects: Reads the level on a timer while active.
  const LevelMeter(
      {required this.active,
      this.read = readInputLevel,
      this.bars = 8,
      super.key});

  final bool active;
  final InputLevelReader read;
  final int bars;

  @override
  State<LevelMeter> createState() => _LevelMeterState();
}

final class _LevelMeterState extends State<LevelMeter> {
  Timer? _timer;
  double _level = 0;
  double _peak = 0;
  DateTime _peakAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(LevelMeter oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  /// Reads while active. Side effects: Starts or cancels the timer.
  void _follow() {
    if (widget.active && _timer == null) {
      _timer = Timer.periodic(levelMeterInterval, (_) => _read());
    } else if (!widget.active) {
      _timer?.cancel();
      _timer = null;
      _level = 0;
      _peak = 0;
    }
  }

  void _read() {
    final double level = widget.read().clamp(0, 1).toDouble();
    final DateTime now = DateTime.now();
    setState(() {
      _level = level;
      if (level >= _peak || now.difference(_peakAt) > _peakHold) {
        _peak = level;
        _peakAt = now;
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final int bars = widget.bars;
    final int lit = litBars(_level, bars);
    final int peakBar = (_peak * bars).ceil() - 1;
    final bool clipping = _peak >= _clippingLevel;
    return Semantics(
      label: l10n.microphoneLevel,
      value: '${(_level * 100).round()}%',
      child: Tooltip(
        message: l10n.microphoneLevel,
        child: SizedBox(
          height: 20,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (int bar = 0; bar < bars; bar++)
                Container(
                  key: ValueKey<String>('level-bar-$bar'),
                  width: 4,
                  height: 6 + 14 * (bar + 1) / bars,
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(1),
                    color: bar < lit || bar == peakBar
                        ? (clipping && bar >= bars - 2
                            ? colors.error
                            : colors.primary)
                        : colors.outlineVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// How many of `bars` bars are lit at `level`, for tests and the meter.
///
/// Inputs: A level of 0–1 and the bar count. Outputs: 0–bars. Side effects: None.
int litBars(double level, int bars) => (level.clamp(0, 1) * bars).ceil();
