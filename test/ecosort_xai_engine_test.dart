import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:eco_trade/services/ecosort_xai_engine.dart';

void main() {
  test('SLIC-lite segments 224x224 image into contiguous superpixels', () {
    final image = img.Image(width: 224, height: 224);
    for (int y = 0; y < 224; y++) {
      for (int x = 0; x < 224; x++) {
        image.setPixelRgb(x, y, x < 112 ? 220 : 30, y < 112 ? 180 : 50, 100);
      }
    }

    final seg = EcoSortXaiEngine.segmentSuperpixels(image, gridDim: 4);
    expect(seg.count, greaterThanOrEqualTo(4));
    expect(seg.count, lessThanOrEqualTo(16));
    expect(seg.labels.length, equals(224 * 224));

    final totalArea = seg.superpixels.fold<double>(
      0.0,
      (sum, sp) => sum + sp.areaFraction,
    );
    expect(totalArea, closeTo(1.0, 0.01));
  });

  test('Weighted Ridge LIME recovers true supporting superpixel weights', () {
    final image = img.Image(width: 224, height: 224);
    for (int y = 0; y < 224; y++) {
      for (int x = 0; x < 224; x++) {
        image.setPixelRgb(x, y, (x * 255) ~/ 224, (y * 255) ~/ 224, 128);
      }
    }
    final seg = EcoSortXaiEngine.segmentSuperpixels(image, gridDim: 4);
    final masks = EcoSortXaiEngine.generatePerturbationMasks(
      seg.count,
      numSamples: 64,
      seed: 7,
    );

    // Synthetic CNN where superpixel 0 strongly supports class 0 (+0.5)
    // and superpixel 1 opposes class 0 (-0.3)
    final samplePreds = masks.map((m) {
      final probs = List<double>.filled(10, 0.0);
      probs[0] = (0.4 + 0.5 * m[0] - 0.3 * m[1]).clamp(0.0, 1.0);
      return probs;
    }).toList();

    final exp = EcoSortXaiEngine.buildLimeExplanation(
      classIdx: 0,
      segmentation: seg,
      masks: masks,
      samplePredictions: samplePreds,
      ridgeLambda: 0.01,
    );

    expect(exp.rSquared, greaterThan(0.95));
    expect(exp.weights[0], greaterThan(0.4));
    expect(exp.weights[1], lessThan(-0.2));
    expect(exp.superpixelOverlayPng.isNotEmpty, isTrue);
    expect(exp.positiveMaskPng.isNotEmpty, isTrue);
    expect(exp.smoothHeatmapPng.isNotEmpty, isTrue);
  });

  test('Grad-CAM computes normalized activation hotspot map', () {
    final features = List.generate(
      7,
      (y) => List.generate(
        7,
        (x) => List<double>.generate(4, (c) => (y == 3 && x == 4 && c == 0) ? 5.0 : 0.1),
      ),
    );
    final weights = GradCamWeights(
      channels: 4,
      classes: const ['battery', 'plastic'],
      weights: const [
        [0.0, 2.0],
        [0.0, 0.1],
        [0.0, 0.1],
        [0.0, 0.1],
      ],
    );

    final result = EcoSortXaiEngine.computeGradCam(
      classIdx: 1,
      convFeatures: features,
      classWeights: weights,
    );

    expect(result.maxRawActivation, greaterThan(9.0));
    expect(result.normalizedScores[3 * 7 + 4], closeTo(1.0, 0.001));
    expect(result.heatmapPng.isNotEmpty, isTrue);
  });
}
