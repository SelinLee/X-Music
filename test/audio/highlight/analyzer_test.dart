import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:netease_client/audio/highlight/alignment.dart';
import 'package:netease_client/audio/highlight/analyzer.dart';
import 'package:netease_client/audio/highlight/highlight_service.dart';
import 'package:netease_client/audio/highlight/structure.dart';
import 'package:netease_client/data/models.dart';
import 'package:netease_client/data/track_cache.dart';

LyricLine line(int t, String text, [String? tag, int length = 4]) {
  final start = Duration(seconds: t);
  final end = Duration(seconds: t + length);
  return LyricLine(start: start, end: end, words: [LyricWord(text, start, end)], songPart: tag);
}

Lyrics lyrics(List<LyricLine> lines) =>
    Lyrics(lines: lines, source: LyricSource.netease, wordSynced: false);

void main() {
  test('tags survive serialization, merge overlaps, skip pre-chorus and clip ends', () {
    final input = lyrics([
      line(-5, '', 'Chorus', 10),
      line(0, '', 'PreChorus', 10),
      line(10, '', ' cHoRuS '),
      line(13, '', 'Chorus'),
      line(35, '', 'Chorus', 10),
      line(50, '', 'Chorus', -1),
    ]);
    expect(analyzeLyrics(Lyrics.fromJson(input.toJson())!, 42000), [
      (start: 10000, end: 17000, source: Evidence.chorus),
      (start: 35000, end: 42000, source: Evidence.chorus),
    ]);
  });

  test('multilingual repeat requires independent occurrences and varied lines', () {
    final lines = [
      line(0, 'Hello, WORLD!'), line(4, '雨の日'), line(8, '天亮了'),
      line(30, 'hello world'), line(34, '雨の日。'), line(38, '天亮了！'),
    ];
    expect(analyzeLyrics(lyrics(lines), 60000).map((h) => h.start), [0, 30000]);
    expect(analyzeLyrics(lyrics(lines.take(3).toList()), 60000), isEmpty);
    expect(analyzeLyrics(lyrics(List.generate(12, (i) => line(i * 4, '啦啦'))), 60000), isEmpty);
    expect(analyzeLyrics(Lyrics.empty, 0), isEmpty);
  });

  test('cache distinguishes lyric changes for the same song', () async {
    final cache = DataCache();
    final service = HighlightService(cache);
    final input = lyrics([line(12, 'hello', 'Chorus', 10)]);
    final first = await service.lyrics('1', 60000, input);
    expect(first.single.start, 12000);
    expect(await service.lyrics('1', 60000, input), first);
    expect(await service.lyrics('1', 60000, lyrics([line(0, 'verse')])), isEmpty);
  });

  test('silence, unchanging spectra and incomplete frames produce no highlights', () {
    final input = Float32List(240 * featureStride);
    expect(analyzeStructure(input), isEmpty);
    for (var i = 0; i < input.length; i += featureStride) {
      input[i] = 0.1;
      input[i + 8] = 0.2;
    }
    expect(analyzeStructure(input), isEmpty);
    expect(analyzeStructure(Float32List(240 * featureStride - 1)), isEmpty);
    input[3] = double.nan;
    expect(analyzeStructure(input), isEmpty);
  });

  test('Foote separates adjacent repeating sections at constant energy', () {
    final input = Float32List(320 * featureStride);
    for (var i = 0; i < 320; i++) {
      final offset = i * featureStride;
      input[offset] = 0.1;
      final band = [2, 18, 35, 2][i ~/ 80];
      input[offset + band + i % 2] = 0.3;
    }
    final ranges = analyzeStructure(input);
    expect(ranges, hasLength(2));
    expect(ranges.first.start, closeTo(20000, 500));
    expect(ranges.first.end, ranges.last.start);
    expect(ranges.last.end, closeTo(60000, 500));
  });

  test('repeated pickup retains the second ending and aligns a shared boundary', () {
    const audio = [
      (start: 1000, end: 19800, source: Evidence.audio),
      (start: 19800, end: 36000, source: Evidence.audio),
      (start: 40000, end: 52000, source: Evidence.audio),
    ];
    final input = lyrics([
      line(20, 'first phrase'), line(23, 'second phrase'), line(26, 'first ending'),
      line(30, 'First phrase!'), line(33, 'second phrase'), line(36, 'other ending'),
    ]);
    final aligned = alignHighlights(audio, input);
    expect(aligned.first.end, 20000);
    expect(aligned[1].start, 20000);
    expect(aligned[1].end, 40000);
    expect(alignHighlights(audio, Lyrics.empty), audio);
    expect(audio[1].end, 36000);
  });

  test('shift from short pickups to sustained lines can refine a long segment', () {
    const audio = [(start: 12000, end: 35000, source: Evidence.audio)];
    final input = lyrics([
      for (final t in [12, 14, 16]) line(t, '短句'),
      for (final t in [18, 22, 26, 30]) line(t, '这是一句长句'),
    ]);
    expect(alignHighlights(audio, input).single.start, 18000);
    final steady = lyrics([for (var t = 12; t <= 30; t += 2) line(t, '短句')]);
    expect(alignHighlights(audio, steady), audio);
  });

  test('trial intersection uses clip coordinates', () {
    const ranges = [
      (start: 1000, end: 12000, source: Evidence.chorus),
      (start: 17000, end: 25000, source: Evidence.repeat),
    ];
    expect(visibleHighlights(ranges, 10000, 10000), [
      (start: 0, end: 2000, source: Evidence.chorus),
      (start: 7000, end: 10000, source: Evidence.repeat),
    ]);
    expect(visibleHighlights(ranges, 25000, 10000), isEmpty);
    expect(visibleHighlights(ranges, 0, 0), isEmpty);
  });
}
