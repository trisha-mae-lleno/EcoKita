import 'dart:typed_data';
import 'ecosort_xai_engine.dart';

class EcoSortInitResult {
  final List<String> labels;
  final bool hasGradCam;

  const EcoSortInitResult({
    required this.labels,
    required this.hasGradCam,
  });
}

class EcoSortClassifyResult {
  final int scanToken;
  final Uint8List frozenFrameBytes;
  final List<double> predictions;
  final GradCamResult? gradCam;
  final bool hasGradCam;

  const EcoSortClassifyResult({
    required this.scanToken,
    required this.frozenFrameBytes,
    required this.predictions,
    required this.gradCam,
    required this.hasGradCam,
  });
}

class EcoSortLimeUpdate {
  final int scanToken;
  final double progress;
  final String statusText;
  final LimeExplanation? explanation;
  final bool isDone;
  final String? error;

  const EcoSortLimeUpdate({
    required this.scanToken,
    required this.progress,
    required this.statusText,
    this.explanation,
    this.isDone = false,
    this.error,
  });
}

class EcoSortClassXaiResult {
  final int scanToken;
  final int classIdx;
  final LimeExplanation? lime;
  final GradCamResult? gradCam;

  const EcoSortClassXaiResult({
    required this.scanToken,
    required this.classIdx,
    this.lime,
    this.gradCam,
  });
}
