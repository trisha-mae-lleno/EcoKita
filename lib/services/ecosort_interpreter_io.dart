import 'package:tflite_flutter/tflite_flutter.dart';

class EcoSortInterpreter {
  final Interpreter _inner;

  EcoSortInterpreter._(this._inner);

  static Future<EcoSortInterpreter> fromAsset(String assetPath) async {
    final interpreter = await Interpreter.fromAsset(assetPath);
    return EcoSortInterpreter._(interpreter);
  }

  List<int> get inputShape => _inner.getInputTensors()[0].shape;
  String get inputType => _inner.getInputTensors()[0].type.toString();
  int get outputCount => _inner.getOutputTensors().length;
  bool get hasDualOutput => outputCount >= 2;

  int get numClasses => _inner.getOutputTensors()[0].shape.last;
  List<int> get featureMapShape =>
      hasDualOutput ? _inner.getOutputTensors()[1].shape : const [];

  void run(Object input, Object output) {
    _inner.run(input, output);
  }

  /// Runs a dual-output TFLite model returning softmax probabilities [1, numClasses]
  /// and last convolutional feature map activations [1, H, W, C] (for Grad-CAM).
  (List<double>, List<List<List<double>>>) runDualOutput(Object input) {
    final numCls = numClasses;
    final fmapShape = featureMapShape; // [1, H, W, C]
    final h = fmapShape[1];
    final w = fmapShape[2];
    final c = fmapShape[3];

    final predsOut = [List<double>.filled(numCls, 0.0)];
    final fmapOut = [
      List.generate(
        h,
        (_) => List.generate(w, (_) => List<double>.filled(c, 0.0)),
      ),
    ];

    _inner.runForMultipleInputs([input], {0: predsOut, 1: fmapOut});
    return (predsOut[0], fmapOut[0]);
  }

  void close() {
    _inner.close();
  }
}
