import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/session/cache_budgets.dart';
import 'package:anicel/src/ui/session/movie_allowance.dart';

/// The movies open for reading are a line of the memory allowance (유저
/// 12-10, a-session-opens-at-most-eight-movies-Q2 = 1 — what the limit is
/// counted by left to 저장): a sixteenth of the RAM, two movies at the
/// least and eight at the most, scaled with every other line; one movie
/// however small the allowance; each movie by its size past the 1080p one
/// measured.
void main() {
  const gib = 1 << 30;

  int moviesIn(int bytes) => bytes ~/ movieOpenBytes;

  test('a sixteenth of the RAM, two movies to eight', () {
    int law(int? ram) =>
        CacheBudgetLine.movies.lawFor(physicalMemoryBytes: ram);
    expect(moviesIn(law(null)), 8, reason: 'no engine: the desktop ceiling');
    expect(moviesIn(law(32 * gib)), 8);
    expect(law(4 * gib), 4 * gib ~/ 16);
    expect(moviesIn(law(4 * gib)), 2);
    expect(law(2 * gib), 2 * movieOpenBytes, reason: 'never fewer than two');
    expect(
      CacheBudgets.forDevice(physicalMemoryBytes: 4 * gib).movies,
      law(4 * gib),
    );
  });

  test('one movie under the smallest allowance', () {
    expect(CacheBudgetLine.movies.floor, movieOpenBytes);
    expect(CacheBudgets.floors.movies, movieOpenBytes);
  });

  test('a movie costs the one measured, or its pixels\' share past it', () {
    expect(movieOpenBytesOf(), movieOpenBytes, reason: 'its size not known');
    expect(movieOpenBytesOf(width: 1280, height: 720), movieOpenBytes);
    expect(movieOpenBytesOf(width: 1920, height: 1080), movieOpenBytes);
    expect(movieOpenBytesOf(width: 3840, height: 2160), 4 * movieOpenBytes);
  });
}
