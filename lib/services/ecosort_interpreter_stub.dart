class EcoSortInterpreter {
  static Future<EcoSortInterpreter> fromAsset(String assetPath) async {
    throw UnsupportedError(
      'On-device TFLite AI scanner is only supported on Android/iOS builds. '
      'You can still preview EcoSort Analytics and all other EcoKita features on web.',
    );
  }

  List<int> get inputShape => const [1, 224, 224, 3];
  String get inputType => 'unsupported';
  int get outputCount => 0;
  bool get hasDualOutput => false;
  int get numClasses => 10;
  List<int> get featureMapShape => const [];

  void run(Object input, Object output) {
    throw UnsupportedError('TFLite inference is unavailable on web.');
  }

  (List<double>, List<List<List<double>>>) runDualOutput(Object input) {
    throw UnsupportedError('Dual-output TFLite inference is unavailable on web.');
  }

  void close() {}
}
