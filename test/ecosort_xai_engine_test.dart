import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:eco_trade/services/ecosort_xai_engine.dart';
import 'package:eco_trade/services/tflite_gradcam_patcher.dart';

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

  test('Flat-buffer Grad-CAM matches nested-list Grad-CAM output', () {
    final flat = Float32List(7 * 7 * 4);
    for (int y = 0; y < 7; y++) {
      for (int x = 0; x < 7; x++) {
        for (int c = 0; c < 4; c++) {
          flat[(y * 7 + x) * 4 + c] = (y == 2 && x == 5 && c == 1) ? 4.0 : 0.1;
        }
      }
    }
    final weights = GradCamWeights(
      channels: 4,
      classes: const ['battery', 'plastic'],
      weights: const [
        [0.0, 0.1],
        [0.0, 3.0],
        [0.0, 0.1],
        [0.0, 0.1],
      ],
    );

    final result = EcoSortXaiEngine.computeGradCamFlat(
      classIdx: 1,
      convFeaturesFlat: flat,
      gridH: 7,
      gridW: 7,
      channels: 4,
      classWeights: weights,
    );

    expect(result.maxRawActivation, greaterThan(11.0));
    expect(result.normalizedScores[2 * 7 + 5], closeTo(1.0, 0.001));
    expect(result.hotspotLabel, equals('Middle-Right'));
    expect(result.heatmapPng.isNotEmpty, isTrue);
  });

  test('TfliteGradCamPatcher extracts real weights and exposes conv output', () {
    final modelFile = File('assets/model/ecosort_model.tflite');
    final labelsFile = File('assets/model/labels.txt');
    expect(modelFile.existsSync(), isTrue);

    final modelBytes = modelFile.readAsBytesSync();
    final labels = labelsFile
        .readAsStringSync()
        .split(RegExp(r'\r?\n'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final patched = TfliteGradCamPatcher.extractAndPatch(
      modelBytes,
      labels: labels,
    );
    expect(patched, isNotNull);
    expect(patched!.featureMapShape, equals(const [1, 7, 7, 1280]));
    expect(patched.classWeights.channels, equals(1280));
    expect(patched.classWeights.classes.length, equals(10));
    expect(patched.classWeights.weights.length, equals(1280));
    expect(patched.classWeights.weights.first.length, equals(10));

    final outputs = TfliteGradCamPatcher.readSubgraphOutputs(
      patched.dualOutputModelBytes,
    );
    expect(outputs, isNotNull);
    expect(outputs!.length, equals(2));
    expect(outputs[1], equals(patched.convTensorIndex));
  });
}
