import 'dart:typed_data';
import 'ecosort_worker_types.dart';

class EcoSortWorker {
  static final EcoSortWorker instance = EcoSortWorker._();
  EcoSortWorker._();

  bool get isReady => false;
  List<String> get labels => const [];
  bool get hasGradCam => false;

  Future<EcoSortInitResult> ensureInitialized() async {
    throw UnsupportedError(
      'On-device TFLite AI scanner is only supported on Android/iOS builds. '
      'You can still preview EcoSort Analytics and all other EcoKita features on web.',
    );
  }

  Future<EcoSortClassifyResult> classifyCapturedImage(
    Uint8List rawImageBytes, {
    required int scanToken,
  }) async {
    throw UnsupportedError('TFLite inference is unavailable on web.');
  }

  Stream<EcoSortLimeUpdate> runLocalLime({
    required int scanToken,
    required int initialClassIdx,
    int numSamples = 36,
  }) =>
      const Stream.empty();

  Future<EcoSortClassXaiResult> explainClass({
    required int scanToken,
    required int classIdx,
  }) async {
    throw UnsupportedError('TFLite inference is unavailable on web.');
  }

  void cancelScan(int newScanToken) {}

  Future<void> deleteTempFile(String path) async {}
}
