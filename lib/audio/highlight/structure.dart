import 'dart:math';
import 'dart:typed_data';

import 'analyzer.dart';

// 每 250 ms：全声道均方能量 + C3 起五个八度的半音幅度。
const featureStride = 61;
const _dimensions = 45;
typedef _Frame = Float64List;

double _dot(_Frame a, _Frame b) {
  var sum = 0.0;
  for (var k = 0; k < a.length; k++) {
    sum += a[k] * b[k];
  }
  return sum;
}

double _unit(double x) => x.clamp(0.0, 1.0);

/// 将半音谱投影到 20 个 Mel 三角滤波器，附加 13 个倒谱系数和 12 维音级。
class _Features {
  static double _mel(int i) => log(1 + 440 * pow(2, (i - 21) / 12) / 700);
  final weights = List.generate(60, (i) => _mel(i) / _mel(59) * 21);
  final dct = List.generate(13, (k) => Float64List.fromList(
      List.generate(20, (j) => cos(pi * (j + 0.5) * (k + 1) / 20))));

  _Frame project(Float32List data, int offset) {
    final f = Float64List(_dimensions);
    var total = 1e-6;
    for (var i = 0; i < 60; i++) {
      final x = data[offset + 1 + i];
      final pos = weights[i];
      final left = pos.floor();
      final fraction = pos - left;
      if (left >= 1 && left <= 20) f[left - 1] += x * x * (1 - fraction);
      if (left < 20) f[left] += x * x * fraction;
      f[33 + i % 12] += x;
      total += x;
    }
    for (var i = 0; i < 20; i++) {
      f[i] = log(f[i] + 1e-6);
    }
    for (var i = 0; i < 13; i++) {
      f[20 + i] = _dot(dct[i], f);
    }
    for (var i = 33; i < _dimensions; i++) {
      f[i] /= total;
    }
    return f;
  }
}

void _normalize(List<_Frame> frames) {
  for (var k = 0; k < _dimensions; k++) {
    var sum = 0.0, squares = 0.0;
    for (final f in frames) {
      sum += f[k];
      squares += f[k] * f[k];
    }
    final mean = sum / frames.length;
    final scale = sqrt(max(0.0004, squares / frames.length - mean * mean));
    for (final f in frames) {
      f[k] = ((f[k] - mean) / scale).clamp(-3.0, 3.0);
    }
  }
  for (final f in frames) {
    final norm = max(1e-6, sqrt(_dot(f, f)));
    for (var k = 0; k < _dimensions; k++) {
      f[k] /= norm;
    }
  }
}

/// Foote 棋盘格：对单位向量 X，余弦自相似矩阵 S = XXᵀ。
/// 可分离高斯核的响应 hᵀSh = ||Xᵀh||²，无需分配整张 N×N 矩阵。
List<double> _novelty(List<_Frame> frames) {
  final curve = List.filled(frames.length, 0.0);
  final delta = Float64List(_dimensions);
  for (final radius in [16, 32, 64]) {
    final w = List.generate(radius, (j) => exp(-2 * pow((j + 0.5) / radius, 2)));
    final sum = w.reduce((a, b) => a + b);
    for (var t = radius; t <= frames.length - radius; t++) {
      delta.fillRange(0, delta.length, 0);
      for (var j = 0; j < radius; j++) {
        final right = frames[t + j], left = frames[t - j - 1];
        for (var k = 0; k < _dimensions; k++) {
          delta[k] += w[j] * (right[k] - left[k]);
        }
      }
      curve[t] += _dot(delta, delta) / (3 * sum * sum);
    }
  }
  return curve;
}

List<int> _boundaries(List<double> curve) {
  final peaks = <int>[];
  for (var i = 24; i <= curve.length - 24; i++) {
    if (curve[i] > 0.245 && curve[i] == curve.getRange(i - 8, i + 9).reduce(max)) {
      peaks.add(i);
    }
  }
  peaks.sort((a, b) => curve[b].compareTo(curve[a]));
  final cuts = [0, curve.length];
  for (final p in peaks) {
    if (cuts.every((t) => (p - t).abs() >= 16)) cuts.add(p);
  }
  return cuts..sort();
}

// 段内相隔 4～16 秒的乐句是否重复，至少比较四秒。
double _repetition(List<_Frame> frames, int a, int b) {
  var best = 0.0;
  for (var lag = 16; lag <= min(64, b - a - 16); lag++) {
    var sum = 0.0;
    for (var i = a; i < b - lag; i++) {
      sum += _dot(frames[i], frames[i + lag]);
    }
    best = max(best, sum / (b - a - lag));
  }
  return best;
}

List<Highlight> analyzeStructure(Float32List data) {
  final n = data.length ~/ featureStride;
  if (n < 64 || n > 4800 || data.length % featureStride != 0 ||
      data.any((x) => !x.isFinite || x < 0)) {
    return const [];
  }
  final db = List.generate(n, (i) => 10 * log(data[i * featureStride] + 1e-9) / ln10);
  final sorted = [...db]..sort();
  if (sorted[n * 9 ~/ 10] < -60) return const [];
  final features = _Features();
  final frames = List.generate(n, (i) => features.project(data, i * featureStride));
  final motion = List.filled(n, 0.0);
  for (var i = 1; i < n; i++) {
    var sum = 0.0;
    for (var k = 33; k < _dimensions; k++) {
      final d = frames[i][k] - frames[i - 1][k];
      sum += d * d;
    }
    motion[i] = sqrt(sum);
  }
  _normalize(frames);
  final curve = _novelty(frames);
  final cuts = _boundaries(curve);
  if (cuts.length == 2) return const [];
  final ranked = <({Highlight range, double score})>[];
  for (var i = 1; i < cuts.length; i++) {
    final a = cuts[i - 1], b = cuts[i];
    final length = b - a;
    if (length < 24) continue;
    final level = db.getRange(a, b).reduce((x, y) => x + y) / length;
    if (level < -60) continue;
    final change = motion.getRange(a + 1, b).reduce((x, y) => x + y) / (length - 1);
    // 启发式排序，能量只作辅助。允许相邻的器乐段和人声段同时入选。
    final score = 0.25 * _unit((change - 0.10) / 0.10) +
        0.20 * _unit(curve[a] / 0.55) +
        0.20 * _unit(_repetition(frames, a, b) / 0.4) +
        0.20 * _unit(length / 72) +
        0.15 * _unit((level - sorted[n ~/ 2] + 6) / 8);
    if (score >= 0.60) {
      ranked.add((range: (start: a * 250, end: b * 250, source: Evidence.audio), score: score));
    }
  }
  ranked.sort((a, b) => b.score.compareTo(a.score));
  final limit = min(4, (n / 200).ceil());
  return ranked.take(limit).map((r) => r.range).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
}
