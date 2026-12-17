import 'dart:math';

import '../../data/models.dart';
import 'analyzer.dart';

/// 只校正全曲坐标。音频结果独立缓存，换歌词时重新对齐，不使用用户的显示偏移。
List<Highlight> alignHighlights(List<Highlight> audio, Lyrics lyrics) {
  if (audio.isEmpty || lyrics.lines.length < 2 || lyrics.lines.length > 1500) return audio;
  final lines = lyrics.lines.where((l) => !l.start.isNegative && l.end > l.start).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  final times = [for (final l in lines) l.start.inMilliseconds];
  final punctuation = RegExp(r'[^\p{L}\p{N}\p{M}]', unicode: true);
  final words = [for (final l in lines) l.text.toLowerCase().replaceAll(punctuation, '')];

  int snap(int t) {
    var best = t;
    var distance = 751;
    for (final time in times) {
      if ((time - t).abs() < distance) {
        best = time;
        distance = (time - t).abs();
      }
    }
    return best;
  }

  // 短句密集的铺垫切换到较长乐句：三句间距中值和字数都明显增加才移动起点。
  int cadenceStart(int a, int b) {
    if (b - a < 20000) return a;
    int period(int i) => ([
      for (var k = i; k < i + 3; k++) times[k + 1] - times[k],
    ]..sort())[1];
    for (var i = 3; i + 3 < times.length; i++) {
      if (times[i] < a + 2000 || times[i] > min(a + 10000, b - 10000)) continue;
      final before = period(i - 3), after = period(i);
      if (before < 900 || after < before * 1.65 || after > 6000) continue;
      final short = words.getRange(i - 3, i).map((w) => w.length).reduce(max);
      final long = words.getRange(i, i + 3).map((w) => w.length).reduce(min);
      if (short >= 2 && long >= short * 1.5 && times[i + 3] <= b) return times[i];
    }
    return a;
  }

  final result = <Highlight>[];
  for (var k = 0; k < audio.length; k++) {
    final h = audio[k];
    final next = k + 1 < audio.length ? snap(audio[k + 1].start) : null;
    final a = cadenceStart(snap(h.start), h.end);
    var b = snap(h.end);
    // 两次相同开头、不同收尾的乐句，避免截断第二次的最后一行。
    final i = times.indexOf(a);
    if (i >= 0 && i + 1 < times.length && words[i].length >= 4 &&
        words[i + 1].length >= 4 && words[i] != words[i + 1]) {
      for (var j = i + 2; j + 1 < times.length && times[j] < b; j++) {
        final span = times[j] - a;
        if (span < 6000 || span > 24000 || words[i] != words[j] ||
            words[i + 1] != words[j + 1]) {
          continue;
        }
        if ((times[j + 1] - times[i + 1] - span).abs() > 800) continue;
        final predicted = times[j] + span;
        if (next != null && next > b && next - b <= 5000 && (next - predicted).abs() <= 1200) {
          b = next;
        }
        break;
      }
    }
    if (b - a < 6000 || (result.isNotEmpty && a < result.last.end)) return audio;
    result.add((start: a, end: b, source: h.source));
  }
  return result;
}
