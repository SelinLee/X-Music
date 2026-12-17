import 'dart:math';

import '../../data/models.dart';

enum Evidence { chorus, repeat, audio }

/// 全曲毫秒坐标。仅展示时转换成试听片段内的坐标。
typedef Highlight = ({int start, int end, Evidence source});

List<Highlight> visibleHighlights(List<Highlight> ranges, int offset, int length) {
  if (length <= 0) return const [];
  return [
    for (final h in ranges)
      if (h.end > offset && h.start < offset + length)
        (start: max(0, h.start - offset), end: min(length, h.end - offset), source: h.source),
  ];
}

bool overlaps(Highlight a, Highlight b) => a.start < b.end && b.start < a.end;

List<Highlight> analyzeLyrics(Lyrics lyrics, int duration) {
  if (lyrics.lines.length > 1500) return const [];
  final lines = lyrics.lines.where((l) =>
      !l.start.isNegative && l.end > l.start && l.start.inMilliseconds < duration).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  final tagged = <Highlight>[];
  int? start;
  var end = 0;
  void finish() {
    final s = start;
    if (s != null && end - s >= 6000) {
      tagged.add((start: s, end: end, source: Evidence.chorus));
    }
    start = null;
    end = 0;
  }

  for (final line in lines) {
    final t = line.start.inMilliseconds;
    if (line.songPart?.trim().toLowerCase() != 'chorus') {
      end = min(end, t);
      finish();
      continue;
    }
    if (t > end + 6000) finish();
    start ??= t;
    end = max(end, min(duration, line.end.inMilliseconds));
  }
  finish();
  if (tagged.isNotEmpty) return tagged;

  final punctuation = RegExp(r'[^\p{L}\p{N}\p{M}]', unicode: true);
  final credit = RegExp(r'^(作词|作曲|编曲|制作人|混音|演唱|词|曲|producer|lyrics)\s*[:：]', caseSensitive: false);
  final texts = [
    for (final line in lines)
      credit.hasMatch(line.text.trim()) ? '' : line.text.toLowerCase().replaceAll(punctuation, ''),
  ];
  // 按相同的行间距扫描，每条对角线只走一次，保留最长连续匹配。
  final candidates = <Highlight>[];
  for (var gap = 3; gap <= lines.length - 3; gap++) {
    var count = 0;
    for (var i = 0; i + gap < lines.length; i++) {
      final j = i + gap;
      if (texts[i].length < 2 || texts[i] != texts[j]) {
        count = 0;
        continue;
      }
      if (count > 0 && [i, j].any((k) => lines[k].start - lines[k - 1].start >
          const Duration(seconds: 12))) {
        count = 0;
      }
      count++;
      if (count < 3) continue;
      final a = i - count + 1;
      final b = a + gap;
      if (lines[b].start - lines[a].start < const Duration(seconds: 20) ||
          lines[i].end > lines[b].start) {
        continue;
      }
      if (count < min(8, gap) && j + 1 < lines.length && texts[i + 1].length >= 2 &&
          texts[i + 1] == texts[j + 1] && [i, j].every((k) =>
              lines[k + 1].start - lines[k].start <= const Duration(seconds: 12)) &&
          lines[i + 1].end <= lines[b].start) {
        continue;
      }
      if (texts.getRange(a, i + 1).toSet().length >= 3) {
        for (final k in [a, b]) {
          final s = lines[k].start.inMilliseconds;
          final last = lines[k + count - 1];
          final e = min(duration, min(last.end.inMilliseconds, last.start.inMilliseconds + 10000));
          if (e - s >= 6000) candidates.add((start: s, end: e, source: Evidence.repeat));
        }
      }
      count = 0;
      if (candidates.length >= 500) break;
    }
    if (candidates.length >= 500) break;
  }
  candidates.sort((a, b) => (b.end - b.start).compareTo(a.end - a.start));
  final result = <Highlight>[];
  for (final h in candidates) {
    if (!result.any((r) => overlaps(h, r))) result.add(h);
    if (result.length == 5) break;
  }
  return result..sort((a, b) => a.start.compareTo(b.start));
}

/// 每秒的均方能量。比较持续响度与前八秒的增幅，忽略静音、平坦动态和瞬时峰值。
List<Highlight> analyzeEnergy(List<double> power) {
  if (power.length < 35 || power.any((p) => !p.isFinite || p < 0)) return const [];
  final db = power.map((p) => 10 * log(max(p, 1e-9)) / ln10).toList();
  final sorted = [...db]..sort();
  final high = sorted[sorted.length * 9 ~/ 10];
  final low = sorted[sorted.length ~/ 5];
  if (high < -50 || high - low < 4) return const [];
  double mean(int a, int b) => db.getRange(a, b).reduce((x, y) => x + y) / (b - a);
  final windows = <({int t, double score})>[];
  for (var t = 8; t + 18 <= db.length; t++) {
    final level = mean(t, t + 18);
    final lift = level - mean(t - 8, t);
    if (level >= high - 3 && lift >= 3) {
      windows.add((t: t, score: level + min(12.0, lift) * 0.35));
    }
  }
  windows.sort((a, b) => b.score.compareTo(a.score));
  final result = <Highlight>[];
  for (final w in windows) {
    final h = (start: w.t * 1000, end: (w.t + 18) * 1000, source: Evidence.audio);
    if (result.every((r) => (r.start - h.start).abs() >= 30000)) result.add(h);
    if (result.length == 2) break;
  }
  return result;
}
