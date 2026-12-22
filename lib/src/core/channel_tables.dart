/// EACH CHANNEL THROUGH A TABLE OF ITS OWN — a colour effect whose every
/// channel is answered by that channel alone, After Effects' Levels the
/// first of them.
///
/// 🚨INTEGERS ALONE FROM THE TABLES ON, STEP FOR STEP WITH THE ENGINE'S
/// `tables.wgsl`: the engine reads them over a picture and this over the
/// eyedropper's one pixel, from the same [ChannelTables.words], and the two
/// give the same number (the_engine_lays_levels_as_the_eyedropper_reads_them_test).
library;

import 'dart:typed_data';

import 'alike_maths.dart';

/// One channel's levels, each a share of all there is, 0…1: what is in from
/// [inputBlack] to [inputWhite] spread over all of it, bent by [gamma], and
/// put from [outputBlack] to [outputWhite].
///
/// 🔬Read off After Effects 2027 (관제 2026-12-22, 32,768 colours through
/// six cases, on the-fx-list-grows-on-its-laid-floor): 2.2 of 65535 apart at
/// most, an input turned over and a half-clear colour too.
final class ChannelLevels {
  const ChannelLevels({
    this.inputBlack = 0,
    this.inputWhite = 1,
    this.gamma = 1,
    this.outputBlack = 0,
    this.outputWhite = 1,
  });

  final double inputBlack;
  final double inputWhite;
  final double gamma;
  final double outputBlack;
  final double outputWhite;

  /// What [value] comes out as, 0…1 both.
  double of(double value) {
    final way = inputWhite - inputBlack;
    final share = way == 0
        ? (value < inputBlack ? 0.0 : 1.0)
        : ((value - inputBlack) / way).clamp(0.0, 1.0);
    return outputBlack + _bent(share) * (outputWhite - outputBlack);
  }

  /// [share] to the power of one over [gamma] — of none, nothing but the
  /// whole.
  double _bent(double share) => switch (share) {
    0 || 1 => share,
    _ when gamma == 1 => share,
    _ when gamma <= 0 => 0,
    _ => alikeExp(alikeLog(share) / gamma),
  };
}

/// Red's, green's, blue's and the alpha's tables, as the engine reads them.
final class ChannelTables {
  ChannelTables._(this.words);

  /// After Effects' Levels: [all]'s over red, green and blue, and each
  /// channel's own.
  factory ChannelTables.levels({
    required ChannelLevels all,
    required ChannelLevels red,
    required ChannelLevels green,
    required ChannelLevels blue,
    required ChannelLevels alpha,
  }) {
    double Function(double) past(ChannelLevels own) =>
        (value) => own.of(all.of(value));
    return ChannelTables._of([past(red), past(green), past(blue), alpha.of]);
  }

  factory ChannelTables._of(List<double Function(double value)> channels) {
    final words = Uint32List(channels.length * _tableWords);
    for (final (table, channel) in channels.indexed) {
      for (var at = 0; at < 256; at += 1) {
        final out = (channel(at / 255) * _whole).round().clamp(0, _whole);
        words[table * _tableWords + (at >> 1)] |= out << ((at & 1) * 16);
      }
    }
    return ChannelTables._(words);
  }

  static const int _whole = 65535;
  static const int _tableWords = 128;

  /// The four as `tables.wgsl` reads them (its head has the layout).
  final Uint32List words;

  /// Whether every byte comes out as it went in.
  bool get changesNothing {
    for (var at = 0; at < words.length; at += 1) {
      final under = (at % _tableWords) * 2 * 257;
      if (words[at] != under | ((under + 257) << 16)) {
        return false;
      }
    }
    return true;
  }

  /// Whether what is clear comes out showing.
  bool get showsTheClear => _entry(3, 0) > 0;

  /// One straight pixel through the four, each channel 0…65535 — a clear
  /// one as the black it is.
  ({int red, int green, int blue, int alpha}) through(
    int red,
    int green,
    int blue,
    int alpha,
  ) {
    int colour(int table, int value) => _through(table, alpha == 0 ? 0 : value);
    return (
      red: colour(0, red),
      green: colour(1, green),
      blue: colour(2, blue),
      alpha: _through(3, alpha),
    );
  }

  int _entry(int table, int at) =>
      (words[table * _tableWords + (at >> 1)] >> ((at & 1) * 16)) & 0xffff;

  int _through(int table, int value) {
    final at = value ~/ 257;
    final past = value - at * 257;
    if (past == 0) {
      return _entry(table, at);
    }
    final under = _entry(table, at) * (257 - past);
    return (under + _entry(table, at + 1) * past + 128) ~/ 257;
  }
}
