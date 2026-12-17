import 'package:flutter_test/flutter_test.dart';
import 'package:netease_client/audio/highlight/analyzer.dart';
import 'package:netease_client/audio/highlight/highlight_service.dart';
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

  test('power needs a sustained lift', () {
    expect(analyzeEnergy(List.filled(90, 0.0)), isEmpty);
    expect(analyzeEnergy(List.filled(90, 0.1)), isEmpty);
    expect(analyzeEnergy(List.generate(90, (i) => i >= 20 && i < 38 ? 0.1 : 0.001))
        .single.start, 20000);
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
