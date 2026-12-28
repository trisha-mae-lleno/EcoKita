import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;

/// Metadata describing one SLIC-lite superpixel segment in the 224×224 input.
class SuperpixelInfo {
  final int id;
  final double centerX; // normalized 0..1
  final double centerY; // normalized 0..1
  final double areaFraction; // 0..1
  final int meanR;
  final int meanG;
  final int meanB;
  final String regionLabel; // e.g. "Center", "Top-Left"

  const SuperpixelInfo({
    required this.id,
    required this.centerX,
    required this.centerY,
    required this.areaFraction,
    required this.meanR,
    required this.meanG,
    required this.meanB,
    required this.regionLabel,
  });
}

/// Result of SLIC-lite superpixel segmentation on a 224×224 image.
class SuperpixelSegmentation {
  final int width;
  final int height;
  /// Flat label map (length = width * height), values in 0..count-1.
  final Int16List labels;
  final List<SuperpixelInfo> superpixels;
  /// Mean RGB of the full image (used as baseline fill for masked superpixels).
  final List<double> meanRgb;

  const SuperpixelSegmentation({
    required this.width,
    required this.height,
    required this.labels,
    required this.superpixels,
    required this.meanRgb,
  });

  int get count => superpixels.length;
}

/// Per-superpixel signed LIME importance weight.
class LimeFeatureImportance {
  final SuperpixelInfo superpixel;
  final double weight; // signed linear surrogate coefficient

  const LimeFeatureImportance({
    required this.superpixel,
    required this.weight,
  });

  bool get supportsClass => weight >= 0;
}

/// Full local LIME explanation for a single (image, classIdx) pair.
class LimeExplanation {
  final int classIdx;
  final double baselineScore;
  final double intercept;
  final double rSquared; // weighted R² fidelity of the local linear model
  final int numSamples;
  /// Weights indexed by superpixel id (length = segmentation.count).
  final List<double> weights;
  /// Sorted descending by absolute weight.
  final List<LimeFeatureImportance> rankedFeatures;
  /// Green/red superpixel overlay PNG (with boundaries).
  final Uint8List superpixelOverlayPng;
  /// Top supporting regions isolated mask PNG (background dimmed).
  final Uint8List positiveMaskPng;
  /// Smooth Jet heatmap PNG derived from signed superpixel importance.
  final Uint8List smoothHeatmapPng;

  const LimeExplanation({
    required this.classIdx,
    required this.baselineScore,
    required this.intercept,
    required this.rSquared,
    required this.numSamples,
    required this.weights,
    required this.rankedFeatures,
    required this.superpixelOverlayPng,
    required this.positiveMaskPng,
    required this.smoothHeatmapPng,
  });

  List<LimeFeatureImportance> get topSupporting =>
      rankedFeatures.where((f) => f.weight > 0.001).take(3).toList();

  List<LimeFeatureImportance> get topOpposing =>
      rankedFeatures.where((f) => f.weight < -0.001).take(2).toList();
}

/// Grad-CAM result produced from a real dual-output TFLite model + class weights.
class GradCamResult {
  final int classIdx;
  final int gridH;
  final int gridW;
  final List<double> normalizedScores; // length = gridH * gridW, values in 0..1
  final double maxRawActivation;
  final String hotspotLabel;
  final Uint8List heatmapPng;

  const GradCamResult({
    required this.classIdx,
    required this.gridH,
    required this.gridW,
    required this.normalizedScores,
    required this.maxRawActivation,
    required this.hotspotLabel,
    required this.heatmapPng,
  });
}

/// Loaded class weights matrix exported by scratch/train_and_export_xai.py.
class GradCamWeights {
  final int channels;
  final List<String> classes;
  /// Shape: [channels][numClasses]
  final List<List<double>> weights;

  const GradCamWeights({
    required this.channels,
    required this.classes,
    required this.weights,
  });

  factory GradCamWeights.fromJson(Map<String, dynamic> json) {
    final channels = (json['channels'] as num).toInt();
    final classes = (json['classes'] as List<dynamic>)
        .map((e) => e.toString())
        .toList();
    final rawWeights = (json['weights'] as List<dynamic>)
        .map(
          (row) => (row as List<dynamic>)
              .map((v) => (v as num).toDouble())
              .toList(),
        )
        .toList();
    return GradCamWeights(
      channels: channels,
      classes: classes,
      weights: rawWeights,
    );
  }
}

/// Pure-Dart on-device XAI engine implementing:
///  1. SLIC-lite color+spatial superpixel segmentation
///  2. Real local LIME (cosine kernel + weighted Ridge regression + R² fidelity)
///  3. Real client-side Grad-CAM when a dual-output model + weights are present
class EcoSortXaiEngine {
  /// Segments a 224×224 image into color- and spatially-coherent superpixels
  /// via SLIC-lite k-means on a 56×56 working grid, upscaled cleanly to 224×224.
  static SuperpixelSegmentation segmentSuperpixels(
    img.Image image224, {
    int gridDim = 4, // 4×4 = 16 superpixels
    int workSize = 56,
    int iterations = 5,
  }) {
    final small = img.copyResize(image224, width: workSize, height: workSize);
    final k = gridDim * gridDim;
    final step = workSize / gridDim;
    const spatialWeight = 1.6;

    // Seed cluster centers on a regular grid: [r, g, b, x, y]
    final centers = List.generate(k, (idx) {
      final gx = idx % gridDim;
      final gy = idx ~/ gridDim;
      final cx = ((gx + 0.5) * step).clamp(0, workSize - 1).toInt();
      final cy = ((gy + 0.5) * step).clamp(0, workSize - 1).toInt();
      final p = small.getPixel(cx, cy);
      return <double>[
        p.r.toDouble() / 255.0,
        p.g.toDouble() / 255.0,
        p.b.toDouble() / 255.0,
        cx / workSize,
        cy / workSize,
      ];
    });

    final smallLabels = Int16List(workSize * workSize);
    for (int iter = 0; iter < iterations; iter++) {
      // Assign each pixel to nearest center in RGB + weighted XY space
      for (int y = 0; y < workSize; y++) {
        final ny = y / workSize;
        for (int x = 0; x < workSize; x++) {
          final nx = x / workSize;
          final p = small.getPixel(x, y);
          final nr = p.r.toDouble() / 255.0;
          final ng = p.g.toDouble() / 255.0;
          final nb = p.b.toDouble() / 255.0;

          int bestIdx = 0;
          double bestDist = double.infinity;
          for (int c = 0; c < k; c++) {
            final cen = centers[c];
            final dr = nr - cen[0];
            final dg = ng - cen[1];
            final db = nb - cen[2];
            final dx = nx - cen[3];
            final dy = ny - cen[4];
            final d = (dr * dr + dg * dg + db * db) +
                spatialWeight * (dx * dx + dy * dy);
            if (d < bestDist) {
              bestDist = d;
              bestIdx = c;
            }
          }
          smallLabels[y * workSize + x] = bestIdx;
        }
      }

      // Recompute cluster centers
      final sums = List.generate(k, (_) => List<double>.filled(5, 0.0));
      final counts = List<int>.filled(k, 0);
      for (int y = 0; y < workSize; y++) {
        final ny = y / workSize;
        for (int x = 0; x < workSize; x++) {
          final c = smallLabels[y * workSize + x];
          final p = small.getPixel(x, y);
          sums[c][0] += p.r.toDouble() / 255.0;
          sums[c][1] += p.g.toDouble() / 255.0;
          sums[c][2] += p.b.toDouble() / 255.0;
          sums[c][3] += x / workSize;
          sums[c][4] += ny;
          counts[c]++;
        }
      }
      for (int c = 0; c < k; c++) {
        if (counts[c] > 0) {
          final inv = 1.0 / counts[c];
          for (int j = 0; j < 5; j++) {
            centers[c][j] = sums[c][j] * inv;
          }
        }
      }
    }

    // Compact non-empty clusters to contiguous IDs 0..M-1
    final remap = List<int>.filled(k, -1);
    int nextId = 0;
    for (int i = 0; i < smallLabels.length; i++) {
      final raw = smallLabels[i];
      if (remap[raw] == -1) {
        remap[raw] = nextId++;
      }
      smallLabels[i] = remap[raw];
    }

    final width = image224.width;
    final height = image224.height;
    final labels = Int16List(width * height);
    final sumR = List<double>.filled(nextId, 0.0);
    final sumG = List<double>.filled(nextId, 0.0);
    final sumB = List<double>.filled(nextId, 0.0);
    final sumX = List<double>.filled(nextId, 0.0);
    final sumY = List<double>.filled(nextId, 0.0);
    final cnts = List<int>.filled(nextId, 0);

    double totalR = 0, totalG = 0, totalB = 0;
    final totalPixels = width * height;

    for (int y = 0; y < height; y++) {
      final sy = ((y * workSize) / height).floor().clamp(0, workSize - 1);
      for (int x = 0; x < width; x++) {
        final sx = ((x * workSize) / width).floor().clamp(0, workSize - 1);
        final id = smallLabels[sy * workSize + sx];
        labels[y * width + x] = id;

        final p = image224.getPixel(x, y);
        final r = p.r.toDouble();
        final g = p.g.toDouble();
        final b = p.b.toDouble();
        sumR[id] += r;
        sumG[id] += g;
        sumB[id] += b;
        sumX[id] += x / width;
        sumY[id] += y / height;
        cnts[id]++;

        totalR += r;
        totalG += g;
        totalB += b;
      }
    }

    final infos = List.generate(nextId, (id) {
      final c = math.max(1, cnts[id]);
      final cx = sumX[id] / c;
      final cy = sumY[id] / c;
      return SuperpixelInfo(
        id: id,
        centerX: cx,
        centerY: cy,
        areaFraction: cnts[id] / totalPixels,
        meanR: (sumR[id] / c).round().clamp(0, 255),
        meanG: (sumG[id] / c).round().clamp(0, 255),
        meanB: (sumB[id] / c).round().clamp(0, 255),
        regionLabel: spatialLabel(cx, cy),
      );
    });

    return SuperpixelSegmentation(
      width: width,
      height: height,
      labels: labels,
      superpixels: infos,
      meanRgb: [
        totalR / totalPixels,
        totalG / totalPixels,
        totalB / totalPixels,
      ],
    );
  }

  /// Generates a human-readable spatial region name from normalized (x, y).
  static String spatialLabel(double nx, double ny) {
    final row = ny < 0.34 ? 'Top' : (ny > 0.66 ? 'Bottom' : 'Middle');
    final col = nx < 0.34 ? 'Left' : (nx > 0.66 ? 'Right' : 'Center');
    if (row == 'Middle' && col == 'Center') return 'Center';
    return '$row-$col';
  }

  /// Generates deterministic, balanced binary perturbation masks z' ∈ {0, 1}^M.
  /// Sample 0 is always the unperturbed image (all 1s).
  static List<List<double>> generatePerturbationMasks(
    int numFeatures, {
    int numSamples = 64,
    int seed = 42,
  }) {
    final rng = math.Random(seed);
    final masks = <List<double>>[];

    // Sample 0: full unperturbed image
    masks.add(List<double>.filled(numFeatures, 1.0));

    // Include single-superpixel leave-one-out masks first for guaranteed local signal
    final leaveOneOutCount = math.min(numFeatures, numSamples - 1);
    for (int i = 0; i < leaveOneOutCount; i++) {
      final m = List<double>.filled(numFeatures, 1.0);
      m[i] = 0.0;
      masks.add(m);
    }

    // Fill the remainder with random binary coalition masks (keep prob 0.35..0.85)
    while (masks.length < numSamples) {
      final keepProb = 0.35 + rng.nextDouble() * 0.5;
      final m = List<double>.generate(
        numFeatures,
        (_) => rng.nextDouble() < keepProb ? 1.0 : 0.0,
      );
      // Avoid degenerate all-0 duplicate
      if (m.every((v) => v == 0.0)) {
        m[rng.nextInt(numFeatures)] = 1.0;
      }
      masks.add(m);
    }

    return masks;
  }

  /// Cosine distance between binary mask [z] and all-ones unperturbed image.
  static double cosineDistanceToAllOnes(List<double> z) {
    double active = 0.0;
    for (final v in z) {
      active += v;
    }
    if (active <= 0.0 || z.isEmpty) return 1.0;
    final cosSim = active / math.sqrt(active * z.length);
    return (1.0 - cosSim).clamp(0.0, 1.0);
  }

  /// Fits weighted Ridge regression: y ≈ β₀ + Z·β via Gauss-Jordan elimination.
  /// Returns `(intercept, weights, weightedRSquared)`.
  static (double, List<double>, double) solveWeightedRidge({
    required List<List<double>> zSamples, // [N][M]
    required List<double> yValues, // [N]
    required List<double> sampleWeights, // [N]
    double lambda = 0.5,
  }) {
    final n = zSamples.length;
    final m = zSamples.first.length;
    final dim = m + 1; // column 0 is intercept

    // Build A = Xᵀ W X + λ·I (no penalty on intercept at index 0) and b = Xᵀ W y
    final a = List.generate(dim, (_) => List<double>.filled(dim, 0.0));
    final b = List<double>.filled(dim, 0.0);

    for (int i = 0; i < n; i++) {
      final w = sampleWeights[i];
      final y = yValues[i];
      final z = zSamples[i];

      a[0][0] += w;
      b[0] += w * y;

      for (int j = 0; j < m; j++) {
        final zj = z[j];
        if (zj == 0.0) continue;
        final wzj = w * zj;
        a[0][j + 1] += wzj;
        a[j + 1][0] += wzj;
        b[j + 1] += wzj * y;
        for (int l = j; l < m; l++) {
          final zl = z[l];
          if (zl == 0.0) continue;
          final val = wzj * zl;
          a[j + 1][l + 1] += val;
          if (l != j) {
            a[l + 1][j + 1] += val;
          }
        }
      }
    }

    for (int j = 1; j < dim; j++) {
      a[j][j] += lambda;
    }

    final beta = _solveLinearSystem(a, b);
    final intercept = beta[0];
    final coefs = beta.sublist(1);

    // Weighted R² fidelity
    double wSum = 0.0;
    double yWeighted = 0.0;
    for (int i = 0; i < n; i++) {
      wSum += sampleWeights[i];
      yWeighted += sampleWeights[i] * yValues[i];
    }
    final yMean = wSum > 0 ? yWeighted / wSum : 0.0;

    double ssRes = 0.0;
    double ssTot = 0.0;
    for (int i = 0; i < n; i++) {
      double yHat = intercept;
      final z = zSamples[i];
      for (int j = 0; j < m; j++) {
        yHat += coefs[j] * z[j];
      }
      final w = sampleWeights[i];
      final err = yValues[i] - yHat;
      final dev = yValues[i] - yMean;
      ssRes += w * err * err;
      ssTot += w * dev * dev;
    }
    final r2 = ssTot > 1e-10 ? (1.0 - ssRes / ssTot).clamp(0.0, 1.0) : 1.0;

    return (intercept, coefs, r2);
  }

  /// Solves A·x = b using Gaussian elimination with partial pivoting.
  static List<double> _solveLinearSystem(List<List<double>> a, List<double> b) {
    final n = b.length;
    final mat = List.generate(n, (i) => [...a[i], b[i]]);

    for (int col = 0; col < n; col++) {
      // Partial pivoting
      int pivotRow = col;
      double maxAbs = mat[col][col].abs();
      for (int row = col + 1; row < n; row++) {
        final v = mat[row][col].abs();
        if (v > maxAbs) {
          maxAbs = v;
          pivotRow = row;
        }
      }
      if (pivotRow != col) {
        final tmp = mat[col];
        mat[col] = mat[pivotRow];
        mat[pivotRow] = tmp;
      }

      final pivot = mat[col][col];
      if (pivot.abs() < 1e-12) continue;

      for (int j = col; j <= n; j++) {
        mat[col][j] /= pivot;
      }

      for (int row = 0; row < n; row++) {
        if (row == col) continue;
        final factor = mat[row][col];
        if (factor == 0.0) continue;
        for (int j = col; j <= n; j++) {
          mat[row][j] -= factor * mat[col][j];
        }
      }
    }

    return List<double>.generate(n, (i) => mat[i][n]);
  }

  /// Builds a complete [LimeExplanation] for [classIdx] from already-collected
  /// perturbation sample masks and CNN probability outputs.
  static LimeExplanation buildLimeExplanation({
    required int classIdx,
    required SuperpixelSegmentation segmentation,
    required List<List<double>> masks,
    required List<List<double>> samplePredictions,
    double kernelWidth = 0.25,
    double ridgeLambda = 0.5,
  }) {
    final yValues = samplePredictions.map((p) => p[classIdx]).toList();
    final sampleWeights = masks.map((z) {
      final d = cosineDistanceToAllOnes(z);
      return math.exp(-(d * d) / (kernelWidth * kernelWidth));
    }).toList();

    final (intercept, coefs, r2) = solveWeightedRidge(
      zSamples: masks,
      yValues: yValues,
      sampleWeights: sampleWeights,
      lambda: ridgeLambda,
    );

    final ranked = List<LimeFeatureImportance>.generate(
      segmentation.count,
      (i) => LimeFeatureImportance(
        superpixel: segmentation.superpixels[i],
        weight: coefs[i],
      ),
    )..sort((a, b) => b.weight.abs().compareTo(a.weight.abs()));

    final overlays = _renderLimeOverlays(segmentation, coefs);

    return LimeExplanation(
      classIdx: classIdx,
      baselineScore: yValues.first,
      intercept: intercept,
      rSquared: r2,
      numSamples: masks.length,
      weights: coefs,
      rankedFeatures: ranked,
      superpixelOverlayPng: overlays.$1,
      positiveMaskPng: overlays.$2,
      smoothHeatmapPng: overlays.$3,
    );
  }

  /// Computes true client-side Grad-CAM / CAM from dual-output conv features `[H][W][C]`
  /// and exported dense layer weights `[C][numClasses]`.
  static GradCamResult computeGradCam({
    required int classIdx,
    required List<List<List<double>>> convFeatures, // [H][W][C]
    required GradCamWeights classWeights,
  }) {
    final h = convFeatures.length;
    final w = convFeatures.first.length;
    final c = convFeatures.first.first.length;

    final flat = Float32List(h * w * c);
    int ptr = 0;
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final feats = convFeatures[y][x];
        for (int ch = 0; ch < c; ch++) {
          flat[ptr++] = feats[ch];
        }
      }
    }
    return computeGradCamFlat(
      classIdx: classIdx,
      convFeaturesFlat: flat,
      gridH: h,
      gridW: w,
      channels: c,
      classWeights: classWeights,
    );
  }

  /// Zero-overhead Grad-CAM computed directly from a flat `[H * W * C]`
  /// `Float32List` feature map extracted from TFLite output tensor 1.
  static GradCamResult computeGradCamFlat({
    required int classIdx,
    required Float32List convFeaturesFlat,
    required int gridH,
    required int gridW,
    required int channels,
    required GradCamWeights classWeights,
  }) {
    final usableChannels = math.min(channels, classWeights.channels);
    final raw = List<double>.filled(gridH * gridW, 0.0);
    double maxRaw = 0.0;
    int bestRow = 0, bestCol = 0;

    // Pre-extract target class weights into a tight Float32List for fast inner loop
    final classW = Float32List(usableChannels);
    for (int ch = 0; ch < usableChannels; ch++) {
      final row = classWeights.weights[ch];
      classW[ch] = classIdx < row.length ? row[classIdx] : 0.0;
    }

    for (int y = 0; y < gridH; y++) {
      for (int x = 0; x < gridW; x++) {
        final base = (y * gridW + x) * channels;
        double sum = 0.0;
        for (int ch = 0; ch < usableChannels; ch++) {
          sum += convFeaturesFlat[base + ch] * classW[ch];
        }
        // ReLU: keep only features with positive influence on target class
        final val = sum > 0.0 ? sum : 0.0;
        raw[y * gridW + x] = val;
        if (val > maxRaw) {
          maxRaw = val;
          bestRow = y;
          bestCol = x;
        }
      }
    }

    final norm = maxRaw > 1e-8
        ? raw.map((v) => (v / maxRaw).clamp(0.0, 1.0)).toList()
        : List<double>.filled(raw.length, 0.0);

    final png = _renderGridHeatmapPng(norm, gridW, gridH, outSize: 224);
    final hotspot = spatialLabel((bestCol + 0.5) / gridW, (bestRow + 0.5) / gridH);

    return GradCamResult(
      classIdx: classIdx,
      gridH: gridH,
      gridW: gridW,
      normalizedScores: norm,
      maxRawActivation: maxRaw,
      hotspotLabel: hotspot,
      heatmapPng: png,
    );
  }

  /// Renders three LIME visual overlays in a single pass:
  ///  1. Superpixel signed overlay (green = supports, red = opposes, white borders)
  ///  2. Positive-only LIME explanation mask (dims non-supporting regions)
  ///  3. Smooth Jet heatmap derived from positive superpixel importance
  static (Uint8List, Uint8List, Uint8List) _renderLimeOverlays(
    SuperpixelSegmentation seg,
    List<double> coefs,
  ) {
    final w = seg.width;
    final h = seg.height;
    final labels = seg.labels;

    final maxAbs = coefs.fold<double>(0.0, (m, v) => math.max(m, v.abs()));
    final maxPos = coefs.fold<double>(0.0, (m, v) => v > m ? v : m);

    // Top supporting superpixels (positive weights >= 30% of maxPos, capped at top 5)
    final posIds = <int>{};
    final posOrder = List<int>.generate(coefs.length, (i) => i)
        .where((i) => coefs[i] > 0.001)
        .toList()
      ..sort((a, b) => coefs[b].compareTo(coefs[a]));
    for (final id in posOrder.take(5)) {
      if (maxPos > 0 && coefs[id] >= maxPos * 0.25) {
        posIds.add(id);
      }
    }

    final overlayImg = img.Image(width: w, height: h, numChannels: 4);
    final maskImg = img.Image(width: w, height: h, numChannels: 4);

    // Also populate a coarse 7×7 grid for smooth Jet heatmap rendering
    const grid = 7;
    final gridSum = List<double>.filled(grid * grid, 0.0);
    final gridCnt = List<int>.filled(grid * grid, 0);

    for (int y = 0; y < h; y++) {
      final gy = ((y * grid) / h).floor().clamp(0, grid - 1);
      for (int x = 0; x < w; x++) {
        final gx = ((x * grid) / w).floor().clamp(0, grid - 1);
        final idx = y * w + x;
        final id = labels[idx];
        final weight = coefs[id];

        // Accumulate positive importance for smooth heatmap
        final posNorm = (maxPos > 0.002 && weight > 0)
            ? (weight / maxPos).clamp(0.0, 1.0)
            : 0.0;
        gridSum[gy * grid + gx] += posNorm;
        gridCnt[gy * grid + gx]++;

        // Check superpixel boundary
        final isBorder = (x > 0 && labels[idx - 1] != id) ||
            (y > 0 && labels[idx - w] != id);

        if (isBorder) {
          if (posIds.contains(id)) {
            overlayImg.setPixelRgba(x, y, 255, 255, 255, 220);
            maskImg.setPixelRgba(x, y, 111, 207, 151, 235);
          } else {
            overlayImg.setPixelRgba(x, y, 255, 255, 255, 110);
            maskImg.setPixelRgba(x, y, 0, 0, 0, 150);
          }
          continue;
        }

        // Superpixel signed shading: green = supports, red = opposes
        final mag = maxAbs > 0.002 ? (weight.abs() / maxAbs).clamp(0.0, 1.0) : 0.0;
        if (mag < 0.06) {
          overlayImg.setPixelRgba(x, y, 0, 0, 0, 0);
        } else {
          final alpha = (25 + mag * 145).round().clamp(0, 170);
          if (weight >= 0) {
            overlayImg.setPixelRgba(x, y, 76, 217, 128, alpha);
          } else {
            overlayImg.setPixelRgba(x, y, 255, 92, 92, alpha);
          }
        }

        // Positive isolation mask: leave supporting regions clear, dim everything else
        if (posIds.contains(id)) {
          maskImg.setPixelRgba(x, y, 0, 0, 0, 0);
        } else {
          maskImg.setPixelRgba(x, y, 10, 14, 18, 185);
        }
      }
    }

    final gridNorm = List<double>.generate(
      grid * grid,
      (i) => gridCnt[i] > 0 ? (gridSum[i] / gridCnt[i]).clamp(0.0, 1.0) : 0.0,
    );
    final smoothPng = _renderGridHeatmapPng(gridNorm, grid, grid, outSize: w);

    return (
      Uint8List.fromList(img.encodePng(overlayImg, level: 1, filter: img.PngFilter.none)),
      Uint8List.fromList(img.encodePng(maskImg, level: 1, filter: img.PngFilter.none)),
      smoothPng,
    );
  }

  /// Bilinearly upscales a [gridW]×[gridH] importance grid (0..1) to a Jet
  /// colormap PNG with progressive transparency.
  static Uint8List _renderGridHeatmapPng(
    List<double> norm,
    int gridW,
    int gridH, {
    int outSize = 224,
  }) {
    final heatImg = img.Image(width: outSize, height: outSize, numChannels: 4);
    final stepX = outSize / gridW;
    final stepY = outSize / gridH;

    for (int py = 0; py < outSize; py++) {
      final gyF = (py / stepY).clamp(0.0, gridH - 1.0001);
      final gy0 = gyF.floor();
      final gy1 = (gy0 + 1).clamp(0, gridH - 1);
      final ty = gyF - gy0;
      for (int px = 0; px < outSize; px++) {
        final gxF = (px / stepX).clamp(0.0, gridW - 1.0001);
        final gx0 = gxF.floor();
        final gx1 = (gx0 + 1).clamp(0, gridW - 1);
        final tx = gxF - gx0;

        final v00 = norm[gy0 * gridW + gx0];
        final v10 = norm[gy0 * gridW + gx1];
        final v01 = norm[gy1 * gridW + gx0];
        final v11 = norm[gy1 * gridW + gx1];
        final val = v00 * (1 - tx) * (1 - ty) +
            v10 * tx * (1 - ty) +
            v01 * (1 - tx) * ty +
            v11 * tx * ty;

        final alpha = val < 0.08 ? 0 : (30 + val * 155).round().clamp(0, 185);
        final rgba = jetColormap(val, alpha: alpha);
        heatImg.setPixelRgba(px, py, rgba[0], rgba[1], rgba[2], rgba[3]);
      }
    }

    return Uint8List.fromList(
      img.encodePng(heatImg, level: 1, filter: img.PngFilter.none),
    );
  }

  /// Returns `[R, G, B, A]` for a Jet colormap value in `[0, 1]`.
  static List<int> jetColormap(double t, {int alpha = 180}) {
    t = t.clamp(0.0, 1.0);
    int r, g, b;
    if (t < 0.125) {
      r = 0;
      g = 0;
      b = (255 * (0.5 + t * 4)).round();
    } else if (t < 0.375) {
      r = 0;
      g = (255 * (t - 0.125) * 4).round();
      b = 255;
    } else if (t < 0.625) {
      r = (255 * (t - 0.375) * 4).round();
      g = 255;
      b = (255 * (1 - (t - 0.375) * 4)).round();
    } else if (t < 0.875) {
      r = 255;
      g = (255 * (1 - (t - 0.625) * 4)).round();
      b = 0;
    } else {
      r = (255 * (1 - (t - 0.875) * 4)).round();
      g = 0;
      b = 0;
    }
    return [r.clamp(0, 255), g.clamp(0, 255), b.clamp(0, 255), alpha];
  }
}
