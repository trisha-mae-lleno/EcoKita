import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;
import 'package:flutter/services.dart';
import '../widgets/ecokita_logo.dart';
import '../services/database_service.dart';
import '../services/ecosort_interpreter.dart';
import '../services/ecosort_xai_engine.dart';

enum _XaiOverlayMode { lime, mask, heatmap, gradCam }

// ─────────────────────────────────────────────────────────────────────────────
//  EcoSort Screen
// ─────────────────────────────────────────────────────────────────────────────
class EcoSortScreen extends StatefulWidget {
  const EcoSortScreen({super.key});

  @override
  State<EcoSortScreen> createState() => _EcoSortScreenState();
}

class _EcoSortScreenState extends State<EcoSortScreen>
    with TickerProviderStateMixin {
  late TabController _tabController;

  // Analytics interval: 0=daily, 1=weekly, 2=monthly
  int _intervalIndex = 1;
  static const List<String> _intervalLabels = ['Daily', 'Weekly', 'Monthly'];
  late AnimationController _pulseCtrl;
  late Animation<double> _pulseAnim;

  // Camera
  CameraController? _cameraController;
  List<CameraDescription> _cameras = [];
  bool _cameraReady = false;
  String? _cameraError;

  // TFLite
  EcoSortInterpreter? _interpreter;
  List<String> _labels = [
    'battery', 'biological', 'cardboard', 'clothes', 'glass',
    'metal', 'paper', 'plastic', 'shoes', 'trash',
  ];
  bool _modelReady = false;

  // Classification state
  bool _isClassifying = false;
  Map<String, dynamic>? _result;

  // Preprocessing config
  final String _normMode = '[0, 255]';
  final String _channelOrder = 'RGB';

  // ── XAI State (Local LIME + Optional Dual-Output Grad-CAM) ────────────────
  // Frozen cropped square frame bytes (displayed 1:1 with overlays)
  Uint8List? _frozenFrameBytes;
  // SLIC-lite superpixel segmentation for the current image
  SuperpixelSegmentation? _segmentation;
  // Collected perturbation masks and all-class CNN predictions (computed once per image!)
  List<List<double>>? _limeMasks;
  List<List<double>>? _limeSamplePredictions;
  // Cached local LIME explanation per class index (instant switching across all 10 classes!)
  final Map<int, LimeExplanation> _limeCache = {};
  // Optional dual-output Grad-CAM weights + cached per-class results
  GradCamWeights? _gradCamWeights;
  List<List<List<double>>>? _lastConvFeatures;
  final Map<int, GradCamResult> _gradCamCache = {};
  bool _hasDualOutputModel = false;
  // Currently visualised class index
  int _xaiClassIndex = -1;
  // Selected overlay mode
  _XaiOverlayMode _overlayMode = _XaiOverlayMode.lime;
  // Whether the overlay is toggled on
  bool _heatmapVisible = true;
  // Whether we are computing LIME perturbation samples
  bool _isComputingXai = false;
  // Live progress (0.0 – 1.0)
  double _xaiProgress = 0.0;
  String _xaiStatusText = '';
  // Cancellation token incremented on every new scan / reset
  int _scanToken = 0;

  // LIME configuration
  static const int _limeGridDim = 4; // 4×4 = 16 superpixels
  static const int _limeNumSamples = 64; // balanced binary perturbations

  // ── Dynamic Theme Colors ───────────────────────────────────────────────────
  Color get _bg => Theme.of(context).scaffoldBackgroundColor;
  Color get _surface => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF161A1D)
      : const Color(0xFFFFFFFF);
  Color get _card => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF1E2328)
      : const Color(0xFFFFFFFF);
  Color get _border => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF2B343B)
      : const Color(0xFFE8EDE0);
  Color get _green => Theme.of(context).colorScheme.primary;
  Color get _dimText => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF8A9A86)
      : Colors.grey.shade600;
  Color get _white => Theme.of(context).colorScheme.onSurface;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() => setState(() {}));
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _pulseAnim = Tween(begin: 0.6, end: 1.0).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );
    _initAll();
  }

  Future<void> _initAll() async {
    await _loadModel();
    if (_modelReady) {
      await _initCamera();
    }
  }

  Future<void> _loadModel() async {
    try {
      final labelData = await rootBundle.loadString('assets/model/labels.txt');
      _labels = labelData.trim().split('\n').map((e) => e.trim()).toList();

      // Automatically prefer dual-output Grad-CAM model + class weights if present
      bool loadedDual = false;
      try {
        final weightsRaw =
            await rootBundle.loadString('assets/model/class_weights.json');
        final parsedWeights = GradCamWeights.fromJson(
          jsonDecode(weightsRaw) as Map<String, dynamic>,
        );
        final dualInterp = await EcoSortInterpreter.fromAsset(
          'assets/model/ecosort_xai.tflite',
        );
        if (dualInterp.hasDualOutput) {
          _interpreter = dualInterp;
          _gradCamWeights = parsedWeights;
          _hasDualOutputModel = true;
          loadedDual = true;
          debugPrint(
            'Dual-output Grad-CAM model loaded — fmap: ${dualInterp.featureMapShape}',
          );
        } else {
          dualInterp.close();
        }
      } on UnsupportedError {
        rethrow;
      } catch (_) {
        // Dual-output assets not exported yet — fall back to standard model + LIME
      }

      if (!loadedDual) {
        _interpreter = await EcoSortInterpreter.fromAsset(
          'assets/model/ecosort_model.tflite',
        );
        _hasDualOutputModel = false;
      }

      if (_interpreter != null) {
        debugPrint(
          'Model loaded — type: ${_interpreter!.inputType}  shape: ${_interpreter!.inputShape}  dualOutput: $_hasDualOutputModel',
        );
      }
      if (mounted) setState(() => _modelReady = true);
    } on UnsupportedError catch (e) {
      if (mounted) setState(() => _cameraError = e.message);
    } catch (e) {
      if (mounted) setState(() => _cameraError = 'Model load failed: $e');
    }
  }

  Future<void> _initCamera() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        if (mounted) setState(() => _cameraError = 'No cameras found on this device.');
        return;
      }
      _cameraController = CameraController(
        _cameras[0],
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await _cameraController!.initialize();
      if (mounted) setState(() => _cameraReady = true);
    } catch (e) {
      if (mounted) setState(() => _cameraError = 'Camera error: $e');
    }
  }

  @override
  void dispose() {
    _scanToken++;
    _tabController.dispose();
    _pulseCtrl.dispose();
    _cameraController?.dispose();
    _interpreter?.close();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Helpers
  // ─────────────────────────────────────────────────────────────────────────
  String _getCategoryForLabel(String label) {
    switch (label.toLowerCase()) {
      case 'battery':
        return 'Hazardous';
      case 'biological':
        return 'Organic';
      case 'cardboard':
      case 'glass':
      case 'metal':
      case 'paper':
      case 'plastic':
      case 'clothes':
      case 'shoes':
        return 'Recyclable';
      case 'trash':
      default:
        return 'Landfill';
    }
  }

  String _guideFor(String cat) {
    switch (cat) {
      case 'Recyclable':
        return 'Rinse clean and place in the green recycle bin.';
      case 'Organic':
        return 'Discard in the organic bin or compost at home.';
      case 'Hazardous':
        return 'Do NOT mix with regular bins. Bring to your nearest LGU MRF.';
      case 'Landfill':
        return 'Place in the general waste (black) bin for landfill disposal.';
      default:
        return 'Please consult your local barangay waste guidelines.';
    }
  }

  String _iconFor(String cat) {
    switch (cat) {
      case 'Recyclable': return '♻️';
      case 'Organic':    return '🌿';
      case 'Hazardous':  return '⚠️';
      case 'Landfill':   return '🗑️';
      default:           return '❓';
    }
  }

  Color _colorFor(String cat) {
    switch (cat) {
      case 'Recyclable': return const Color(0xFF6FCF97);
      case 'Organic':    return const Color(0xFFF4C842);
      case 'Hazardous':  return const Color(0xFFFF6B6B);
      case 'Landfill':   return const Color(0xFF90A4AE);
      default:           return const Color(0xFF6FCF97);
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Inference
  // ─────────────────────────────────────────────────────────────────────────
  List<List<List<List<double>>>> _buildInputTensor(img.Image resized) {
    return List.generate(
      1,
      (_) => List.generate(224, (y) => List.generate(224, (x) {
        final p = resized.getPixel(x, y);
        final r = _channelOrder == 'RGB' ? p.r.toDouble() : p.b.toDouble();
        final g = p.g.toDouble();
        final b = _channelOrder == 'RGB' ? p.b.toDouble() : p.r.toDouble();
        switch (_normMode) {
          case '[0, 1]':
            return [r / 255.0, g / 255.0, b / 255.0];
          case '[-1, 1]':
            return [(r / 127.5) - 1.0, (g / 127.5) - 1.0, (b / 127.5) - 1.0];
          case 'ImageNet':
            return [
              ((r / 255.0) - 0.485) / 0.229,
              ((g / 255.0) - 0.456) / 0.224,
              ((b / 255.0) - 0.406) / 0.225,
            ];
          default:
            return [r, g, b];
        }
      })),
    );
  }

  List<double> _runTensorInference(List<List<List<List<double>>>> input) {
    final numClasses = _interpreter!.numClasses;
    final output = [List<double>.filled(numClasses, 0.0)];
    _interpreter!.run(input, output);
    return output[0];
  }

  List<double> _baselineFillPixel(List<double> meanRgb) {
    final r = meanRgb[0];
    final g = meanRgb[1];
    final b = meanRgb[2];
    switch (_normMode) {
      case '[0, 1]':
        return [r / 255.0, g / 255.0, b / 255.0];
      case '[-1, 1]':
        return [(r / 127.5) - 1.0, (g / 127.5) - 1.0, (b / 127.5) - 1.0];
      case 'ImageNet':
        return [
          ((r / 255.0) - 0.485) / 0.229,
          ((g / 255.0) - 0.456) / 0.224,
          ((b / 255.0) - 0.406) / 0.225,
        ];
      default:
        return [r, g, b];
    }
  }

  Future<void> _captureAndClassify() async {
    if (!_cameraReady || !_modelReady || _isClassifying) return;
    HapticFeedback.lightImpact();
    final currentToken = ++_scanToken;
    setState(() {
      _isClassifying = true;
      _result = null;
      _frozenFrameBytes = null;
      _segmentation = null;
      _limeMasks = null;
      _limeSamplePredictions = null;
      _limeCache.clear();
      _lastConvFeatures = null;
      _gradCamCache.clear();
      _overlayMode = _XaiOverlayMode.lime;
      _heatmapVisible = true;
      _xaiClassIndex = -1;
      _xaiProgress = 0.0;
      _xaiStatusText = '';
    });

    try {
      await Future.delayed(const Duration(milliseconds: 400));
      final xfile = await _cameraController!.takePicture();
      final bytes = await xfile.readAsBytes();
      final decoded = img.decodeImage(bytes);
      if (decoded == null) throw Exception('Could not decode image');

      // Bake EXIF rotation so crop, inference, display, and LIME/Grad-CAM share orientation
      final rawImage = img.bakeOrientation(decoded);

      // Viewfinder-targeted cropping (70% central square)
      final minDim = math.min(rawImage.width, rawImage.height);
      final boxSize = (minDim * 0.70).round();
      final cx = rawImage.width ~/ 2;
      final cy = (rawImage.height * 0.45).round();
      final cropX = math.max(0, math.min(cx - boxSize ~/ 2, rawImage.width - boxSize));
      final cropY = math.max(0, math.min(cy - boxSize ~/ 2, rawImage.height - boxSize));
      final cropped = img.copyCrop(
        rawImage,
        x: cropX,
        y: cropY,
        width: math.min(boxSize, rawImage.width - cropX),
        height: math.min(boxSize, rawImage.height - cropY),
      );

      // Store the EXACT cropped square so every overlay aligns 1:1 with the photo
      final frozenBytes = Uint8List.fromList(img.encodeJpg(cropped, quality: 92));

      final resized = img.copyResize(cropped, width: 224, height: 224);
      final baseInput = _buildInputTensor(resized);
      List<double> predictions;
      List<List<List<double>>>? convFeatures;

      if (_hasDualOutputModel && _interpreter!.hasDualOutput) {
        final dual = _interpreter!.runDualOutput(baseInput);
        predictions = dual.$1;
        convFeatures = dual.$2;
      } else {
        predictions = _runTensorInference(baseInput);
      }

      if (!mounted || currentToken != _scanToken) return;

      // Keep ALL 10 CNN predictions sorted descending (rank #1 through #10)
      final indices = List.generate(predictions.length, (i) => i);
      indices.sort((a, b) => predictions[b].compareTo(predictions[a]));
      final rankedAll = indices.asMap().entries.map((entry) {
        final rank = entry.key + 1;
        final idx = entry.value;
        final label = idx < _labels.length ? _labels[idx] : 'Unknown-$idx';
        return {
          'rank': rank,
          'label': label,
          'confidence': predictions[idx],
          'classIdx': idx,
          'category': _getCategoryForLabel(label),
        };
      }).toList();

      debugPrint('\n=============================================');
      for (final p in rankedAll) {
        debugPrint(
          ' ${p['rank'].toString().padLeft(2)}. '
          '${(p['label'] as String).toUpperCase().padRight(15)} -> '
          '${((p['confidence'] as double) * 100).toStringAsFixed(2)}%',
        );
      }
      debugPrint('=============================================');

      final best = rankedAll[0];
      final bestLabel = best['label'] as String;
      final bestConf = best['confidence'] as double;
      final bestClassIdx = best['classIdx'] as int;
      final category = best['category'] as String;

      // Compute real Grad-CAM immediately if dual-output model is loaded
      if (convFeatures != null && _gradCamWeights != null) {
        _lastConvFeatures = convFeatures;
        _gradCamCache[bestClassIdx] = EcoSortXaiEngine.computeGradCam(
          classIdx: bestClassIdx,
          convFeatures: convFeatures,
          classWeights: _gradCamWeights!,
        );
      }

      HapticFeedback.mediumImpact();
      if (mounted) {
        setState(() {
          _isClassifying = false;
          _frozenFrameBytes = frozenBytes;
          _xaiClassIndex = bestClassIdx;
          _result = {
            'label': bestLabel,
            'category': category,
            'confidence': bestConf,
            'classIdx': bestClassIdx,
            'rankedAll': rankedAll,
            'guide': _guideFor(category),
            'icon': _iconFor(category),
          };
        });
      }

      // Compute local LIME perturbations once for ALL 10 classes (non-blocking)
      _computeLocalLime(resized, baseInput, predictions, bestClassIdx, currentToken);
    } catch (e) {
      if (mounted) {
        setState(() => _isClassifying = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Classification failed: $e'),
          backgroundColor: Colors.red,
        ));
      }
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Local LIME Engine (SLIC-lite Superpixels + Weighted Ridge Surrogate)
  // ─────────────────────────────────────────────────────────────────────────
  /// Computes SLIC-lite superpixels and runs [_limeNumSamples] balanced binary
  /// perturbations ONCE per captured image. Since each forward pass returns all
  /// 10 CNN probabilities, switching between ANY of the 10 classes fits its own
  /// local weighted Ridge regression instantly (< 2 ms).
  Future<void> _computeLocalLime(
    img.Image resized,
    List<List<List<List<double>>>> baseInput,
    List<double> basePredictions,
    int initialClassIdx,
    int currentToken,
  ) async {
    if (_interpreter == null) return;

    setState(() {
      _isComputingXai = true;
      _xaiProgress = 0.02;
      _xaiStatusText = 'Segmenting…';
    });
    await Future.delayed(Duration.zero);
    if (!mounted || currentToken != _scanToken) return;

    try {
      final seg = EcoSortXaiEngine.segmentSuperpixels(
        resized,
        gridDim: _limeGridDim,
      );
      final masks = EcoSortXaiEngine.generatePerturbationMasks(
        seg.count,
        numSamples: _limeNumSamples,
        seed: 42,
      );
      final fill = _baselineFillPixel(seg.meanRgb);

      // Sample 0 is always the unperturbed baseline image
      final samplePreds = <List<double>>[basePredictions];

      // Pre-allocate one reusable perturbed tensor buffer
      final workInput = List.generate(
        1,
        (_) => List.generate(
          224,
          (y) => List.generate(224, (x) => List<double>.from(baseInput[0][y][x])),
        ),
      );
      final labels = seg.labels;

      for (int s = 1; s < masks.length; s++) {
        if (!mounted || currentToken != _scanToken) return;
        final mask = masks[s];

        // Fill only masked-out superpixels; keep active superpixels from baseInput
        for (int y = 0; y < 224; y++) {
          final baseRow = baseInput[0][y];
          final workRow = workInput[0][y];
          final rowOffset = y * 224;
          for (int x = 0; x < 224; x++) {
            final spId = labels[rowOffset + x];
            workRow[x] = mask[spId] > 0.5 ? baseRow[x] : fill;
          }
        }

        List<double> probs;
        if (_hasDualOutputModel && _interpreter!.hasDualOutput) {
          probs = _interpreter!.runDualOutput(workInput).$1;
        } else {
          probs = _runTensorInference(workInput);
        }
        samplePreds.add(probs);

        if (s % 2 == 0 || s == masks.length - 1) {
          if (mounted && currentToken == _scanToken) {
            setState(() {
              _xaiProgress = (s + 1) / masks.length;
              _xaiStatusText = 'LIME ${((s + 1) / masks.length * 100).round()}%';
            });
          }
          await Future.delayed(Duration.zero);
        }
      }

      if (!mounted || currentToken != _scanToken) return;

      _segmentation = seg;
      _limeMasks = masks;
      _limeSamplePredictions = samplePreds;

      // Fit & cache local LIME for the currently selected class immediately
      final explanation = EcoSortXaiEngine.buildLimeExplanation(
        classIdx: initialClassIdx,
        segmentation: seg,
        masks: masks,
        samplePredictions: samplePreds,
      );
      _limeCache[initialClassIdx] = explanation;

      setState(() {
        _isComputingXai = false;
        _xaiProgress = 1.0;
        _xaiStatusText = '';
      });
    } catch (e) {
      debugPrint('Local LIME computation failed: $e');
      if (mounted && currentToken == _scanToken) {
        setState(() {
          _isComputingXai = false;
          _xaiStatusText = '';
        });
      }
    }
  }

  /// Ensures both Local LIME and (if available) Grad-CAM are cached for [classIdx].
  void _selectXaiClass(int classIdx) {
    if (_result == null) return;
    HapticFeedback.selectionClick();

    // Instant local Ridge surrogate fit for any of the 10 classes!
    if (!_limeCache.containsKey(classIdx) &&
        _segmentation != null &&
        _limeMasks != null &&
        _limeSamplePredictions != null) {
      _limeCache[classIdx] = EcoSortXaiEngine.buildLimeExplanation(
        classIdx: classIdx,
        segmentation: _segmentation!,
        masks: _limeMasks!,
        samplePredictions: _limeSamplePredictions!,
      );
    }

    // Instant Grad-CAM for any of the 10 classes when dual-output model is loaded
    if (!_gradCamCache.containsKey(classIdx) &&
        _lastConvFeatures != null &&
        _gradCamWeights != null) {
      _gradCamCache[classIdx] = EcoSortXaiEngine.computeGradCam(
        classIdx: classIdx,
        convFeatures: _lastConvFeatures!,
        classWeights: _gradCamWeights!,
      );
    }

    setState(() {
      _xaiClassIndex = classIdx;
      _heatmapVisible = true;
    });
  }

  LimeExplanation? get _currentLime => _limeCache[_xaiClassIndex];
  GradCamResult? get _currentGradCam => _gradCamCache[_xaiClassIndex];

  Uint8List? _activeOverlayPng() {
    final lime = _currentLime;
    switch (_overlayMode) {
      case _XaiOverlayMode.lime:
        return lime?.superpixelOverlayPng;
      case _XaiOverlayMode.mask:
        return lime?.positiveMaskPng;
      case _XaiOverlayMode.heatmap:
        return lime?.smoothHeatmapPng;
      case _XaiOverlayMode.gradCam:
        return _currentGradCam?.heatmapPng;
    }
  }

  /// Reset to live camera feed.
  void _resetToLiveCamera() {
    HapticFeedback.lightImpact();
    _scanToken++;
    setState(() {
      _result = null;
      _frozenFrameBytes = null;
      _segmentation = null;
      _limeMasks = null;
      _limeSamplePredictions = null;
      _limeCache.clear();
      _lastConvFeatures = null;
      _gradCamCache.clear();
      _overlayMode = _XaiOverlayMode.lime;
      _heatmapVisible = true;
      _xaiClassIndex = -1;
      _isComputingXai = false;
      _xaiProgress = 0.0;
      _xaiStatusText = '';
    });
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Log Result
  // ─────────────────────────────────────────────────────────────────────────
  void _logResult() async {
    if (_result == null) return;
    HapticFeedback.selectionClick();

    final label      = _result!['label'] ?? 'Scanned Item';
    final category   = _result!['category'];
    final confidence = _result!['confidence'];

    try {
      await DatabaseService.instance.logScan(
        name: label,
        category: category,
        confidence: confidence,
      );
      setState(() { _result = null; });
      _resetToLiveCamera();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Row(children: [
            const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Text('Logged!  +10 EcoPoints',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Colors.white, fontWeight: FontWeight.bold)),
          ]),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          duration: const Duration(seconds: 2),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Database Save Failed: ${e.toString().replaceAll('PostgrestException: ', '')}'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          duration: const Duration(seconds: 5),
        ));
      }
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Semantic XAI Text Generation
  // ─────────────────────────────────────────────────────────────────────────
  //  Grounded Local LIME Explanation Generator (for ANY of the 10 classes)
  // ─────────────────────────────────────────────────────────────────────────
  /// Returns a complete single-image explanation grounded in the selected
  /// class's actual CNN probability, rank, local LIME superpixel weights,
  /// surrogate fidelity R², visual cues, and comparison with the #1 prediction.
  Map<String, String?> _buildXaiExplanation() {
    if (_result == null) return {'primary': null, 'comparative': null, 'evidence': null};

    final rankedAll = _result!['rankedAll'] as List<dynamic>;
    final rank1 = rankedAll[0] as Map<String, dynamic>;
    final rank1Label = (rank1['label'] as String).toLowerCase();
    final rank1ClassIdx = rank1['classIdx'] as int;

    final selected = rankedAll.cast<Map<String, dynamic>>().firstWhere(
      (e) => e['classIdx'] == _xaiClassIndex,
      orElse: () => rank1,
    );
    final selRank = selected['rank'] as int;
    final selLabel = (selected['label'] as String).toLowerCase();
    final selConf = (selected['confidence'] as double) * 100;
    final selCat = selected['category'] as String;
    final selIdx = selected['classIdx'] as int;

    final String primary;
    if (selRank == 1 && selConf >= 90) {
      primary = 'Local LIME explanation for #1 ${selLabel.toUpperCase()} (${selConf.toStringAsFixed(1)}% confidence, $selCat). '
          'The CNN is highly confident this single image belongs to ${selLabel.toUpperCase()}. '
          'Typical cues: ${_visualCuesFor(selLabel)}.';
    } else if (selRank == 1 && selConf >= 65) {
      primary = 'Local LIME explanation for #1 ${selLabel.toUpperCase()} (${selConf.toStringAsFixed(1)}% confidence, $selCat). '
          'Moderate confidence — inspect the green supporting vs. red opposing superpixels to verify the decision. '
          'Typical cues: ${_visualCuesFor(selLabel)}.';
    } else if (selRank == 1) {
      primary = 'Local LIME explanation for #1 ${selLabel.toUpperCase()} (${selConf.toStringAsFixed(1)}% confidence, $selCat). '
          'Low confidence — mixed materials, background clutter, or partial occlusion may be splitting probability across multiple classes. '
          'Tap any of the 10 classes to compare their local regions.';
    } else {
      primary = 'Inspecting rank #$selRank candidate: ${selLabel.toUpperCase()} (${selConf.toStringAsFixed(1)}% confidence, $selCat). '
          'LIME explains locally why the CNN assigns ${selConf.toStringAsFixed(1)}% to ${selLabel.toUpperCase()} rather than only #1 ${rank1Label.toUpperCase()}. '
          'Typical cues for ${selLabel.toUpperCase()}: ${_visualCuesFor(selLabel)}.';
    }

    // Grounded region-level evidence from the fitted local LIME linear model
    String? evidence;
    final lime = _limeCache[selIdx];
    if (lime != null) {
      final pos = lime.topSupporting;
      final neg = lime.topOpposing;
      final posDesc = pos.isNotEmpty
          ? pos
              .map((f) =>
                  'R${f.superpixel.id + 1} (${f.superpixel.regionLabel}, +${f.weight.toStringAsFixed(3)})')
              .join(', ')
          : 'no strong positive regions';
      final negDesc = neg.isNotEmpty
          ? neg
              .map((f) =>
                  'R${f.superpixel.id + 1} (${f.superpixel.regionLabel}, ${f.weight.toStringAsFixed(3)})')
              .join(', ')
          : 'none significant';
      evidence =
          'Local linear surrogate (N=${lime.numSamples} perturbations, R²=${lime.rSquared.toStringAsFixed(2)}, '
          'intercept=${lime.intercept.toStringAsFixed(3)}): '
          'Supporting regions → $posDesc. Opposing regions → $negDesc.';
    }

    // Comparative explanation:
    // - If inspecting #1 and #2 > 10%, compare #1 vs #2
    // - If inspecting any rank #2–#10, always compare selected class vs #1
    String? comparative;
    if (selIdx == rank1ClassIdx && rankedAll.length >= 2) {
      final rank2 = rankedAll[1] as Map<String, dynamic>;
      final rank2Label = (rank2['label'] as String).toLowerCase();
      final rank2Conf = (rank2['confidence'] as double) * 100;
      if (rank2Conf > 10.0) {
        comparative = _compareLabels(rank1Label, rank2Label, rank2Conf);
      }
    } else if (selIdx != rank1ClassIdx) {
      comparative = _compareLabels(rank1Label, selLabel, selConf);
    }

    return {'primary': primary, 'evidence': evidence, 'comparative': comparative};
  }

  String _visualCuesFor(String label) {
    switch (label) {
      case 'plastic':   return 'translucency, smooth curved surfaces, embossed resin codes';
      case 'glass':     return 'specular highlights, transparency, rigid reflective edges';
      case 'cardboard': return 'corrugated texture, brown fibrous edges, matte finish';
      case 'paper':     return 'flat matte surface, text/print patterns, thin profile';
      case 'metal':     return 'metallic sheen, cylindrical form, embossed seam lines';
      case 'battery':   return 'terminal contacts, chemical warning labels, compact cylindrical shape';
      case 'biological':return 'organic colour gradients, irregular contours, moisture texture';
      case 'clothes':   return 'fabric weave patterns, folds, textile colour variance';
      case 'shoes':     return 'sole tread patterns, lace fixtures, synthetic material contrast';
      case 'trash':     return 'mixed textures, indeterminate shape, composite materials';
      default:          return 'distinct surface textures and shape contours';
    }
  }

  String _compareLabels(String r1, String r2, double r2Conf) {
    // Pairwise semantic overlap descriptions
    const overlaps = {
      'plastic-glass':     'Both plastic and glass share translucency and specular reflections. '
                           'The model is detecting transparent/reflective zones in this image.',
      'glass-plastic':     'Both share translucency and specular reflections. '
                           'The model is detecting transparent/reflective zones.',
      'cardboard-paper':   'Cardboard and paper share flat matte surfaces and fibrous textures. '
                           'Edge folding or print patterns may cause confusion.',
      'paper-cardboard':   'Both share flat matte surfaces and fibrous textures. '
                           'Edge folding or print patterns may cause confusion.',
      'metal-glass':       'Both exhibit strong specular highlights. Curved metallic surfaces can mimic glass reflections.',
      'glass-metal':       'Both exhibit strong specular highlights. Curved metallic surfaces can mimic glass reflections.',
      'plastic-metal':     'Plastic with metallic coating or foil wrapping triggers metal cues.',
      'metal-plastic':     'Metallic-coated or foil-wrapped plastics share surface shininess.',
      'trash-plastic':     'Mixed-material waste often retains plastic components, overlapping features.',
      'plastic-trash':     'Mixed-material waste often retains plastic components.',
      'biological-trash':  'Decomposing organic matter has mixed textures overlapping with general waste.',
      'trash-biological':  'Decomposing organic matter overlaps with general waste textures.',
      'clothes-shoes':     'Fabric textures in shoes and clothing share woven surface patterns.',
      'shoes-clothes':     'Shoe fabric uppers and clothing share woven surface patterns.',
    };

    final key = '$r1-$r2';
    final overlapMsg = overlaps[key] ??
      '${r1.toUpperCase()} and ${r2.toUpperCase()} share visual features that confuse the model\'s '
      'texture and shape detectors in this lighting condition.';

    return '⚡ Similarity Alert (${r2Conf.toStringAsFixed(1)}% ${r2.toUpperCase()}): '
           '$overlapMsg Tap the ${r2.toUpperCase()} bar below to inspect its heatmap.';
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Build
  // ─────────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(theme, isDark),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [_buildViewfinderTab(), _buildAnalyticsTab()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme, bool isDark) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: _green.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const EcoKitaLogo(size: 20),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('EcoSort',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold, fontSize: 18)),
                      Text('Waste Classifier',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: _dimText, fontSize: 13)),
                    ],
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: _green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: _green.withValues(alpha: 0.25)),
                ),
                child: Row(
                  children: [
                    Icon(PhosphorIconsRegular.cpu, color: _green, size: 14),
                    const SizedBox(width: 6),
                    Text(
                      _hasDualOutputModel ? 'LIME + Grad-CAM' : 'Local LIME + XAI',
                      style: TextStyle(
                        fontFamily: 'DM Sans', fontSize: 12,
                        fontWeight: FontWeight.bold, color: _green)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            height: 44,
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _border),
            ),
            child: TabBar(
              controller: _tabController,
              indicator: BoxDecoration(
                color: _green.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _green.withValues(alpha: 0.4)),
              ),
              labelColor: _green,
              unselectedLabelColor: _dimText,
              labelStyle: const TextStyle(fontFamily: 'Sora', fontSize: 14, fontWeight: FontWeight.bold),
              unselectedLabelStyle: const TextStyle(fontFamily: 'Sora', fontSize: 14),
              indicatorSize: TabBarIndicatorSize.tab,
              dividerColor: Colors.transparent,
              tabs: const [Tab(text: 'Scanner'), Tab(text: 'Analytics')],
            ),
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Scanner Tab
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildViewfinderTab() {
    final theme = Theme.of(context);

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Column(
        children: [
          // ── Viewfinder ──────────────────────────────────────────────────
          Container(
            height: MediaQuery.of(context).size.height * 0.52,
            margin: const EdgeInsets.symmetric(horizontal: 16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Background: aligned square frozen crop + active XAI overlay OR live camera OR status
                  if (_cameraError != null)
                    _buildViewfinderMessage('⚠️', _cameraError!, const Color(0xFFFF6B6B))
                  else if (_frozenFrameBytes != null)
                    Container(
                      color: Colors.black,
                      alignment: Alignment.center,
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.memory(_frozenFrameBytes!, fit: BoxFit.fill),
                            if (_heatmapVisible && _activeOverlayPng() != null)
                              Image.memory(
                                _activeOverlayPng()!,
                                fit: BoxFit.fill,
                                gaplessPlayback: true,
                              ),
                            if (_heatmapVisible &&
                                _overlayMode == _XaiOverlayMode.gradCam &&
                                !_hasDualOutputModel)
                              Container(
                                color: Colors.black.withValues(alpha: 0.72),
                                padding: const EdgeInsets.all(20),
                                child: Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.layers_clear_rounded,
                                        color: Color(0xFFEDD34E),
                                        size: 32,
                                      ),
                                      const SizedBox(height: 10),
                                      const Text(
                                        'Grad-CAM Needs Dual-Output Model',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontFamily: 'Sora',
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Active ecosort_model.tflite only outputs [1, 10] scores.\n'
                                        'Export ecosort_xai.tflite + class_weights.json via train_and_export_xai.py to enable live Grad-CAM.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontFamily: 'DM Sans',
                                          fontSize: 11,
                                          height: 1.4,
                                          color: Colors.white.withValues(alpha: 0.8),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    )
                  else if (!_cameraReady)
                    _buildViewfinderMessage('⏳', 'Starting camera…', _dimText)
                  else
                    FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: 100,
                        height: 100 * _cameraController!.value.aspectRatio,
                        child: CameraPreview(_cameraController!),
                      ),
                    ),

                  // ── XAI computing spinner overlay ───────────────────────
                  if (_isComputingXai)
                    Positioned(
                      top: 12,
                      right: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 12, height: 12,
                              child: CircularProgressIndicator(
                                color: _green, strokeWidth: 2),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _xaiStatusText.isNotEmpty
                                  ? _xaiStatusText
                                  : 'LIME ${(_xaiProgress * 100).round()}%',
                              style: const TextStyle(
                                color: Colors.white, fontSize: 11,
                                fontFamily: 'Sora', fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    ),

                  // ── Overlay visibility toggle pill ─────────────────────
                  if (_frozenFrameBytes != null && _result != null)
                    Positioned(
                      top: 12,
                      left: 12,
                      child: GestureDetector(
                        onTap: () => setState(() => _heatmapVisible = !_heatmapVisible),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: _heatmapVisible
                                ? _green.withValues(alpha: 0.9)
                                : Colors.black.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _heatmapVisible ? _green : Colors.white30),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _heatmapVisible
                                    ? Icons.visibility_rounded
                                    : Icons.visibility_off_rounded,
                                color: Colors.white, size: 13),
                              const SizedBox(width: 5),
                              Text(
                                _heatmapVisible ? 'Hide Overlay' : 'Show Overlay',
                                style: const TextStyle(
                                  color: Colors.white, fontSize: 11,
                                  fontFamily: 'Sora', fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // Corner brackets
                  Positioned.fill(child: _ViewfinderCorners()),

                  // Classifying overlay
                  if (_isClassifying)
                    Container(
                      color: Colors.black.withValues(alpha: 0.6),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedBuilder(
                              animation: _pulseAnim,
                              builder: (context, _) => Opacity(
                                opacity: _pulseAnim.value,
                                child: Container(
                                  width: 72, height: 72,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: _green, width: 3),
                                  ),
                                  child: Center(
                                    child: SizedBox(
                                      width: 32, height: 32,
                                      child: CircularProgressIndicator(
                                        color: _green, strokeWidth: 3),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            Text('Analysing Refuse…',
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold, color: Colors.white)),
                          ],
                        ),
                      ),
                    ),

                  // Result chip overlay at bottom of viewfinder
                  if (_result != null && !_isClassifying)
                    Positioned(
                      bottom: 16, left: 16, right: 16,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: _colorFor(_result!['category']).withValues(alpha: 0.6),
                            width: 1.5),
                        ),
                        child: Row(
                          children: [
                            Text(_result!['icon'], style: const TextStyle(fontSize: 20)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${(_result!['label'] as String).toUpperCase()}  •  '
                                '${((_result!['confidence'] as double) * 100).toStringAsFixed(1)}%',
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold, fontSize: 13,
                                  color: _colorFor(_result!['category'])),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: _colorFor(_result!['category']).withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(_result!['category'],
                                style: TextStyle(
                                  fontFamily: 'DM Sans', fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: _colorFor(_result!['category']))),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // ── Action area ─────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              children: [
                // Scan / Scan Again button
                GestureDetector(
                  onTap: _result != null
                      ? _resetToLiveCamera
                      : (_cameraReady && _modelReady && !_isClassifying)
                          ? _captureAndClassify
                          : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      gradient: (_result != null ||
                              (_cameraReady && _modelReady && !_isClassifying))
                          ? LinearGradient(
                              colors: _result != null
                                  ? [const Color(0xFF5B6E9A), const Color(0xFF3D4E72)]
                                  : [const Color(0xFF52C77A), const Color(0xFF3EA862)],
                            )
                          : null,
                      color: (_cameraReady && _modelReady && !_isClassifying) ? null : _surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: _border),
                      boxShadow: (_cameraReady && _modelReady && !_isClassifying)
                          ? [BoxShadow(
                              color: _green.withValues(alpha: 0.3),
                              blurRadius: 18, offset: const Offset(0, 6))]
                          : [],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _result != null
                              ? Icons.refresh_rounded
                              : Icons.camera_alt_rounded,
                          size: 20,
                          color: (_result != null ||
                                  (_cameraReady && _modelReady && !_isClassifying))
                              ? Colors.white : _dimText,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          _result != null
                              ? 'Scan Again'
                              : _isClassifying
                                  ? 'Classifying…'
                                  : (!_modelReady
                                      ? 'Loading model…'
                                      : (!_cameraReady
                                          ? 'Starting camera…'
                                          : 'Scan Waste Item')),
                          style: TextStyle(
                            fontFamily: 'Sora', fontWeight: FontWeight.bold, fontSize: 15,
                            color: (_result != null ||
                                    (_cameraReady && _modelReady && !_isClassifying))
                                ? Colors.white : _dimText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Result cards
                if (_result != null) ...[
                  const SizedBox(height: 12),
                  _buildOverlayModeBar(),
                  const SizedBox(height: 12),
                  _buildResultCard(theme),
                  const SizedBox(height: 10),
                  _buildXaiCard(theme),
                  const SizedBox(height: 10),
                  _buildFeatureImportanceCard(theme),
                  const SizedBox(height: 10),
                  _buildGradCamCard(theme),
                  const SizedBox(height: 10),
                  _buildAllScoresCard(theme),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildViewfinderMessage(String emoji, String message, Color color) {
    return Container(
      color: _surface,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(emoji, style: const TextStyle(fontSize: 48)),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(message,
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'DM Sans', fontSize: 14, color: color)),
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Overlay Mode Selector (LIME / Mask / Heatmap / Grad-CAM)
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildOverlayModeBar() {
    final modes = <(_XaiOverlayMode, String, IconData)>[
      (_XaiOverlayMode.lime, 'LIME', Icons.grid_view_rounded),
      (_XaiOverlayMode.mask, 'Mask', Icons.auto_awesome_rounded),
      (_XaiOverlayMode.heatmap, 'Heatmap', Icons.thermostat_rounded),
      (_XaiOverlayMode.gradCam, 'Grad-CAM', Icons.layers_rounded),
    ];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: modes.map((entry) {
          final mode = entry.$1;
          final label = entry.$2;
          final icon = entry.$3;
          final active = _overlayMode == mode;
          return Expanded(
            child: GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  _overlayMode = mode;
                  _heatmapVisible = true;
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: active ? _green.withValues(alpha: 0.16) : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: active ? Border.all(color: _green.withValues(alpha: 0.45)) : null,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 15, color: active ? _green : _dimText),
                    const SizedBox(height: 3),
                    Text(
                      label,
                      style: TextStyle(
                        fontFamily: 'Sora',
                        fontSize: 10.5,
                        fontWeight: active ? FontWeight.bold : FontWeight.w500,
                        color: active ? _green : _dimText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Result Card (Top prediction + disposal guide + actions)
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildResultCard(ThemeData theme) {
    final cat   = _result!['category'] as String;
    final color = _colorFor(cat);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color.withValues(alpha: 0.35), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Row(
            children: [
              Text(_result!['icon'], style: const TextStyle(fontSize: 26)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text((_result!['label'] as String).toUpperCase(),
                      style: TextStyle(
                        fontFamily: 'Sora', fontSize: 18,
                        fontWeight: FontWeight.bold, color: color)),
                    Text(cat,
                      style: TextStyle(fontFamily: 'DM Sans', fontSize: 13, color: _dimText)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('${((_result!['confidence'] as double) * 100).toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontFamily: 'Sora', fontSize: 14,
                    fontWeight: FontWeight.bold, color: color)),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Disposal guide
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(PhosphorIconsRegular.info, color: color, size: 16),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(_result!['guide'],
                    style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13, height: 1.4)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Log / Reset buttons
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _resetToLiveCamera,
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('Scan Again',
                    style: TextStyle(fontFamily: 'Sora', fontSize: 13, fontWeight: FontWeight.bold)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: color,
                    side: BorderSide(color: color.withValues(alpha: 0.5), width: 1.5),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _logResult,
                  icon: const Icon(Icons.check_rounded, size: 17),
                  label: const Text('Log to Stats',
                    style: TextStyle(fontFamily: 'Sora', fontSize: 13, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: color,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Local LIME Explanation Card
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildXaiCard(ThemeData theme) {
    final explanation = _buildXaiExplanation();
    final primary     = explanation['primary'];
    final evidence    = explanation['evidence'];
    final comparative = explanation['comparative'];
    if (primary == null) return const SizedBox.shrink();

    final rankedAll = _result!['rankedAll'] as List<dynamic>;
    final selected = rankedAll.cast<Map<String, dynamic>>().firstWhere(
      (e) => e['classIdx'] == _xaiClassIndex,
      orElse: () => rankedAll[0] as Map<String, dynamic>,
    );
    final accentCol = _colorFor(selected['category'] as String);
    final lime = _currentLime;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: accentCol.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: accentCol.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(PhosphorIconsRegular.brain, color: accentCol, size: 16),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Local LIME · #${selected['rank']} ${(selected['label'] as String).toUpperCase()}',
                  style: TextStyle(
                    fontFamily: 'Sora', fontSize: 13.5,
                    fontWeight: FontWeight.bold, color: _white),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (_isComputingXai)
                Row(
                  children: [
                    SizedBox(width: 12, height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2, color: accentCol)),
                    const SizedBox(width: 5),
                    Text('${(_xaiProgress * 100).round()}%',
                      style: TextStyle(fontFamily: 'Sora', fontSize: 10, color: _dimText)),
                  ],
                )
              else if (lime != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _green.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('R² ${lime.rSquared.toStringAsFixed(2)}',
                    style: TextStyle(fontFamily: 'Sora', fontSize: 10,
                      color: _green, fontWeight: FontWeight.bold)),
                ),
            ],
          ),
          const SizedBox(height: 14),

          // Primary explanation
          Text(primary,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13, height: 1.5,
              color: Theme.of(context).brightness == Brightness.dark
                  ? Colors.white.withValues(alpha: 0.85)
                  : Colors.black87)),

          if (evidence != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: _green.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _green.withValues(alpha: 0.25)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.analytics_outlined, color: _green, size: 15),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      evidence,
                      style: TextStyle(
                        fontFamily: 'DM Sans', fontSize: 11.5,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white.withValues(alpha: 0.82)
                            : Colors.black87,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Legend pill
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _miniColorLegend(const Color(0xFF4CD980), 'Supports class (+β)'),
              _miniColorLegend(const Color(0xFFFF5C5C), 'Opposes class (−β)'),
            ],
          ),

          // Comparative insight
          if (comparative != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFF6B6B).withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFF6B6B).withValues(alpha: 0.3)),
              ),
              child: Text(comparative,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12, height: 1.5,
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Colors.white.withValues(alpha: 0.8)
                      : Colors.black87)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _miniColorLegend(Color color, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10, height: 10,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 6),
        Text(text, style: TextStyle(fontFamily: 'DM Sans', fontSize: 11, color: _dimText)),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Visual Feature Importance Card (LIME Superpixel Coefficients β)
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildFeatureImportanceCard(ThemeData theme) {
    final lime = _currentLime;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.align_horizontal_left_rounded, color: _green, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'LIME Feature Importance',
                  style: TextStyle(
                    fontFamily: 'Sora', fontSize: 14,
                    fontWeight: FontWeight.bold, color: _white),
                ),
              ),
              if (lime != null)
                Text(
                  '${lime.rankedFeatures.length} superpixels',
                  style: TextStyle(fontFamily: 'DM Sans', fontSize: 11, color: _dimText),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Signed local linear weights (β) showing how each image region shifts this class probability.',
            style: TextStyle(fontFamily: 'DM Sans', fontSize: 11.5, color: _dimText),
          ),
          const SizedBox(height: 14),
          if (lime == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 16, height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: _green),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    _isComputingXai
                        ? 'Fitting local LIME surrogate (${(_xaiProgress * 100).round()}%)…'
                        : 'Waiting for LIME weights…',
                    style: TextStyle(fontFamily: 'DM Sans', fontSize: 12.5, color: _dimText),
                  ),
                ],
              ),
            )
          else ...[
            Builder(builder: (context) {
              final maxAbs = lime.rankedFeatures.fold<double>(
                0.001,
                (m, f) => math.max(m, f.weight.abs()),
              );
              return Column(
                children: lime.rankedFeatures.take(10).map((f) {
                  final sp = f.superpixel;
                  final isPos = f.weight >= 0;
                  final barColor = isPos
                      ? const Color(0xFF4CD980)
                      : const Color(0xFFFF5C5C);
                  final frac = (f.weight.abs() / maxAbs).clamp(0.0, 1.0);
                  final sign = isPos ? '+' : '';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        // Actual mean color swatch of this superpixel
                        Container(
                          width: 18, height: 18,
                          decoration: BoxDecoration(
                            color: Color.fromARGB(255, sp.meanR, sp.meanG, sp.meanB),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(color: _border),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 96,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'R${sp.id + 1} · ${sp.regionLabel}',
                                style: TextStyle(
                                  fontFamily: 'DM Sans', fontSize: 11.5,
                                  fontWeight: FontWeight.bold, color: _white),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '${(sp.areaFraction * 100).toStringAsFixed(1)}% area',
                                style: TextStyle(
                                  fontFamily: 'DM Sans', fontSize: 10, color: _dimText),
                              ),
                            ],
                          ),
                        ),
                        // Diverging center-zero bar
                        Expanded(
                          child: SizedBox(
                            height: 12,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: !isPos
                                        ? FractionallySizedBox(
                                            widthFactor: frac,
                                            child: Container(
                                              decoration: BoxDecoration(
                                                color: barColor,
                                                borderRadius: const BorderRadius.horizontal(
                                                  left: Radius.circular(4),
                                                ),
                                              ),
                                            ),
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                                ),
                                Container(width: 1.5, color: _border),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: isPos
                                        ? FractionallySizedBox(
                                            widthFactor: frac,
                                            child: Container(
                                              decoration: BoxDecoration(
                                                color: barColor,
                                                borderRadius: const BorderRadius.horizontal(
                                                  right: Radius.circular(4),
                                                ),
                                              ),
                                            ),
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 52,
                          child: Text(
                            '$sign${f.weight.toStringAsFixed(3)}',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontFamily: 'Sora', fontSize: 11,
                              fontWeight: FontWeight.bold, color: barColor),
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              );
            }),
          ],
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Grad-CAM Status / Activation Card (Honest dual-output detection)
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildGradCamCard(ThemeData theme) {
    final gcam = _currentGradCam;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: _hasDualOutputModel
              ? _green.withValues(alpha: 0.35)
              : const Color(0xFFEDD34E).withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.layers_rounded,
                color: _hasDualOutputModel ? _green : const Color(0xFFE6C200),
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Grad-CAM Class Activation',
                  style: TextStyle(
                    fontFamily: 'Sora', fontSize: 14,
                    fontWeight: FontWeight.bold, color: _white),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (_hasDualOutputModel ? _green : const Color(0xFFEDD34E))
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _hasDualOutputModel ? 'Active' : 'Export Required',
                  style: TextStyle(
                    fontFamily: 'Sora', fontSize: 10, fontWeight: FontWeight.bold,
                    color: _hasDualOutputModel ? _green : const Color(0xFF8A760E),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_hasDualOutputModel && gcam != null) ...[
            Text(
              'Real Grad-CAM computed from MobileNetV2 out_relu (${gcam.gridH}×${gcam.gridW} spatial map). '
              'Peak activation hotspot: ${gcam.hotspotLabel} (raw max ${gcam.maxRawActivation.toStringAsFixed(2)}). '
              'Switch the overlay selector above to "Grad-CAM" to view it on the photo.',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5, height: 1.5),
            ),
          ] else ...[
            Text(
              'True Grad-CAM requires convolutional feature maps (out_relu [7×7×1280]) and class weights. '
              'Your current assets/model/ecosort_model.tflite only exports [1×10] softmax scores, so EcoKita refuses to fake Grad-CAM.\n'
              'To activate live Grad-CAM alongside Local LIME, run:\n'
              'python scratch/train_and_export_xai.py --data <dataset_dir>\n'
              'and declare ecosort_xai.tflite + class_weights.json in pubspec.yaml.',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12, height: 1.5),
            ),
          ],
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  All 10 CNN Predictions (Interactive — Tap ANY class to explain with LIME)
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildAllScoresCard(ThemeData theme) {
    if (_result?['rankedAll'] == null) return const SizedBox.shrink();
    final rankedAll = _result!['rankedAll'] as List<dynamic>;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bar_chart_rounded, color: _green, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'All 10 CNN Predictions',
                  style: TextStyle(
                    fontFamily: 'Sora', fontSize: 15,
                    fontWeight: FontWeight.bold, color: _white),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Tap any class',
                  style: TextStyle(
                    fontFamily: 'DM Sans', fontSize: 10,
                    fontWeight: FontWeight.bold, color: _green),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Ranked #1–#10. Tap any class to generate its local LIME overlay, feature importance, and full explanation.',
            style: TextStyle(fontFamily: 'DM Sans', fontSize: 11.5, color: _dimText),
          ),
          const SizedBox(height: 14),
          ...rankedAll.map((entry) {
            final rank = entry['rank'] as int;
            final classIdx = entry['classIdx'] as int;
            final lbl = entry['label'] as String;
            final sc = entry['confidence'] as double;
            final cat = entry['category'] as String;
            final col = _colorFor(cat);
            final isSelected = classIdx == _xaiClassIndex;

            return GestureDetector(
              onTap: () => _selectXaiClass(classIdx),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                decoration: BoxDecoration(
                  color: isSelected
                      ? col.withValues(alpha: 0.1)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected ? col.withValues(alpha: 0.55) : _border.withValues(alpha: 0.5),
                    width: isSelected ? 1.5 : 1,
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 22, height: 22,
                          decoration: BoxDecoration(
                            color: isSelected || rank == 1
                                ? col
                                : col.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: Text(
                              '$rank',
                              style: TextStyle(
                                fontSize: 10, fontWeight: FontWeight.bold,
                                color: isSelected || rank == 1 ? Colors.white : col),
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            '${lbl[0].toUpperCase()}${lbl.substring(1)}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: col.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            cat,
                            style: TextStyle(
                              fontFamily: 'DM Sans', fontSize: 9.5,
                              fontWeight: FontWeight.bold, color: col),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 50,
                          child: Text(
                            '${(sc * 100).toStringAsFixed(1)}%',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontFamily: 'Sora', fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: isSelected || sc > 0.15 ? col : _dimText),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: sc.clamp(0.0, 1.0),
                        backgroundColor: _border,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          isSelected || sc > 0.05 ? col : _dimText.withValues(alpha: 0.4)),
                        minHeight: isSelected ? 7 : 5,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Analytics Tab (preserved from original)
  // ─────────────────────────────────────────────────────────────────────────
  List<Map<String, dynamic>> _filteredHistory(List<Map<String, dynamic>> all) {
    final now = DateTime.now();
    return all.where((e) {
      final ts = e['timestamp'] as DateTime;
      switch (_intervalIndex) {
        case 0: return ts.isAfter(now.subtract(const Duration(hours: 24)));
        case 1: return ts.isAfter(now.subtract(const Duration(days: 7)));
        case 2: return ts.isAfter(now.subtract(const Duration(days: 30)));
        default: return true;
      }
    }).toList();
  }

  List<_TrendPoint> _buildTrendPoints(List<Map<String, dynamic>> filtered) {
    final now = DateTime.now();
    switch (_intervalIndex) {
      case 0:
        return List.generate(8, (i) {
          final start = now.subtract(Duration(hours: (7 - i) * 3 + 3));
          final end   = now.subtract(Duration(hours: (7 - i) * 3));
          final count = filtered.where((e) =>
            (e['timestamp'] as DateTime).isAfter(start) &&
            (e['timestamp'] as DateTime).isBefore(end)).length;
          return _TrendPoint('${start.hour.toString().padLeft(2, '0')}h', count);
        });
      case 1:
        return List.generate(7, (i) {
          final day   = now.subtract(Duration(days: 6 - i));
          final count = filtered.where((e) {
            final ts = e['timestamp'] as DateTime;
            return ts.year == day.year && ts.month == day.month && ts.day == day.day;
          }).length;
          return _TrendPoint(_shortDay(day.weekday), count);
        });
      case 2:
        return List.generate(4, (i) {
          final start = now.subtract(Duration(days: (3 - i) * 7 + 7));
          final end   = now.subtract(Duration(days: (3 - i) * 7));
          final count = filtered.where((e) =>
            (e['timestamp'] as DateTime).isAfter(start) &&
            (e['timestamp'] as DateTime).isBefore(end)).length;
          return _TrendPoint('W${i + 1}', count);
        });
      default: return [];
    }
  }

  String _shortDay(int weekday) {
    const d = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return d[(weekday - 1).clamp(0, 6)];
  }

  Map<String, int> _labelFrequency(List<Map<String, dynamic>> filtered) {
    final map = <String, int>{};
    for (final label in _labels) { map[label] = 0; }
    for (final e in filtered) {
      final name = (e['name'] as String).toLowerCase();
      if (map.containsKey(name)) map[name] = map[name]! + 1;
    }
    return map;
  }

  Widget _buildAnalyticsTab() {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: DatabaseService.instance,
      builder: (context, _) {
        final db         = DatabaseService.instance;
        final allHistory = db.scanHistory;
        final filtered   = _filteredHistory(allHistory);
        final total      = filtered.length;

        int recyclable = 0, organic = 0, hazardous = 0, landfill = 0;
        for (final item in filtered) {
          final cat = item['category'] as String;
          if (cat == 'Recyclable') {
            recyclable++;
          } else if (cat == 'Organic') {
            organic++;
          } else if (cat == 'Hazardous') {
            hazardous++;
          } else if (cat == 'Landfill') {
            landfill++;
          }
        }

        final freqMap      = _labelFrequency(filtered);
        final sortedLabels = freqMap.keys.toList()
          ..sort((a, b) => freqMap[b]!.compareTo(freqMap[a]!));
        final maxFreq = freqMap.values.fold(0, (m, v) => v > m ? v : m);

        final trendPoints = _buildTrendPoints(allHistory);
        final maxTrend    = trendPoints.fold(0, (m, p) => p.count > m ? p.count : m);

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: _statBox('Total Scans', '${allHistory.length}',
                      Icons.qr_code_scanner_rounded, const Color(0xFF6FCF97))),
                  const SizedBox(width: 12),
                  Expanded(child: _statBox('EcoPoints', '${db.ecoPoints}',
                      Icons.bolt_rounded, const Color(0xFFF4C842))),
                ],
              ),
              const SizedBox(height: 20),

              // Interval selector
              Container(
                height: 42,
                decoration: BoxDecoration(
                  color: _surface, borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _border)),
                child: Row(
                  children: List.generate(_intervalLabels.length, (i) {
                    final active = i == _intervalIndex;
                    return Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _intervalIndex = i),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: active ? _green.withValues(alpha: 0.18) : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: active ? Border.all(
                              color: _green.withValues(alpha: 0.4), width: 1.2) : null,
                          ),
                          child: Center(
                            child: Text(_intervalLabels[i],
                              style: TextStyle(fontFamily: 'Sora', fontSize: 13,
                                fontWeight: active ? FontWeight.bold : FontWeight.normal,
                                color: active ? _green : _dimText)),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
              const SizedBox(height: 20),

              // Trend graph
              _sectionLabel('DISPOSAL TREND'),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                decoration: BoxDecoration(
                  color: _card, borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: _border)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(Icons.show_chart_rounded, color: _green, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        _intervalLabels[_intervalIndex] == 'Daily'
                            ? 'Items scanned in last 24 hours'
                            : _intervalLabels[_intervalIndex] == 'Weekly'
                                ? 'Items scanned in last 7 days'
                                : 'Items scanned in last 30 days',
                        style: TextStyle(fontFamily: 'DM Sans', fontSize: 12, color: _dimText)),
                    ]),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 120,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: trendPoints.map((pt) {
                          final frac = maxTrend > 0 ? pt.count / maxTrend : 0.0;
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (pt.count > 0)
                                    Text('${pt.count}',
                                      style: TextStyle(fontFamily: 'Sora', fontSize: 10,
                                        fontWeight: FontWeight.bold, color: _green)),
                                  const SizedBox(height: 3),
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 500),
                                    curve: Curves.easeOut,
                                    height: (frac * 80).clamp(4.0, 80.0),
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.bottomCenter,
                                        end: Alignment.topCenter,
                                        colors: frac > 0
                                            ? [_green.withValues(alpha: 0.9),
                                               _green.withValues(alpha: 0.4)]
                                            : [_border, _border],
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(pt.label,
                                    style: TextStyle(fontFamily: 'DM Sans', fontSize: 10, color: _dimText)),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // Refuse composition
              _sectionLabel('REFUSE COMPOSITION'),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: _card, borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: _border)),
                child: Column(
                  children: [
                    if (total > 0) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: SizedBox(
                          height: 12,
                          child: Row(children: [
                            if (recyclable > 0) Expanded(flex: recyclable,
                              child: Container(color: _colorFor('Recyclable'))),
                            if (organic > 0) Expanded(flex: organic,
                              child: Container(color: _colorFor('Organic'))),
                            if (hazardous > 0) Expanded(flex: hazardous,
                              child: Container(color: _colorFor('Hazardous'))),
                            if (landfill > 0) Expanded(flex: landfill,
                              child: Container(color: _colorFor('Landfill'))),
                          ]),
                        ),
                      ),
                      const SizedBox(height: 18),
                    ] else ...[
                      Container(height: 12,
                        decoration: BoxDecoration(
                          color: _border, borderRadius: BorderRadius.circular(6))),
                      const SizedBox(height: 18),
                    ],
                    _buildCompositionRow('Recyclable', recyclable,
                      total > 0 ? '${((recyclable / total) * 100).toStringAsFixed(1)}%' : '0%'),
                    _buildCompositionRow('Organic', organic,
                      total > 0 ? '${((organic / total) * 100).toStringAsFixed(1)}%' : '0%'),
                    _buildCompositionRow('Hazardous', hazardous,
                      total > 0 ? '${((hazardous / total) * 100).toStringAsFixed(1)}%' : '0%'),
                    _buildCompositionRow('Landfill', landfill,
                      total > 0 ? '${((landfill / total) * 100).toStringAsFixed(1)}%' : '0%'),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // Per-item frequency
              _sectionLabel('FREQUENCY ANALYSIS — ALL 10 CATEGORIES'),
              const SizedBox(height: 4),
              Text('Disposal volumes per waste type for selected period',
                style: TextStyle(fontFamily: 'DM Sans', fontSize: 12, color: _dimText)),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: _card, borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: _border)),
                child: total == 0
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text('No data for this period.',
                            style: TextStyle(fontFamily: 'DM Sans', fontSize: 14, color: _dimText)),
                        ))
                    : Column(
                        children: sortedLabels.map((label) {
                          final count = freqMap[label]!;
                          final pct   = total > 0 ? (count / total * 100).toStringAsFixed(1) : '0.0';
                          final cat   = _getCategoryForLabel(label);
                          final col   = _colorFor(cat);
                          final frac  = maxFreq > 0 ? count / maxFreq : 0.0;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  Container(
                                    width: 28, height: 28,
                                    decoration: BoxDecoration(
                                      color: col.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8)),
                                    child: Center(child: Text(_iconFor(cat),
                                      style: const TextStyle(fontSize: 13))),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(label[0].toUpperCase() + label.substring(1),
                                      style: TextStyle(fontFamily: 'DM Sans', fontSize: 14,
                                        fontWeight: FontWeight.w600, color: _white))),
                                  Text('$count  ·  $pct%',
                                    style: TextStyle(fontFamily: 'Sora', fontSize: 13,
                                      fontWeight: FontWeight.bold, color: col)),
                                ]),
                                const SizedBox(height: 6),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(5),
                                  child: LinearProgressIndicator(
                                    value: frac.clamp(0.0, 1.0),
                                    backgroundColor: _border.withValues(alpha: 0.5),
                                    valueColor: AlwaysStoppedAnimation<Color>(col),
                                    minHeight: 8,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
              ),
              const SizedBox(height: 22),

              // Scan history
              _sectionLabel('SCAN HISTORY'),
              const SizedBox(height: 12),
              if (allHistory.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
                  decoration: BoxDecoration(
                    color: _card, borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: _border)),
                  child: Column(children: [
                    Icon(Icons.history_rounded, color: _dimText, size: 44),
                    const SizedBox(height: 12),
                    Text('No scans logged yet.',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold, color: _dimText)),
                    const SizedBox(height: 6),
                    Text('Scan an item and tap "Log to Stats" to track it here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontFamily: 'DM Sans', fontSize: 13,
                        color: _dimText.withValues(alpha: 0.7))),
                  ]),
                )
              else
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: allHistory.length,
                  itemBuilder: (context, i) {
                    final e     = allHistory[i];
                    final cat   = e['category'] as String;
                    final color = _colorFor(cat);
                    final time  = e['timestamp'] as DateTime;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: _card, borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: _border)),
                      child: Row(children: [
                        Container(width: 6, height: 44,
                          decoration: BoxDecoration(
                            color: color, borderRadius: BorderRadius.circular(3))),
                        const SizedBox(width: 14),
                        Expanded(child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text((e['name'] as String).toUpperCase(),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold, fontSize: 14)),
                            const SizedBox(height: 4),
                            Text('$cat  ·  ${((e['confidence'] as double) * 100).toStringAsFixed(1)}% conf.',
                              style: TextStyle(fontFamily: 'DM Sans', fontSize: 12, color: _dimText)),
                          ],
                        )),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text('+${e['points']} pts',
                            style: TextStyle(fontFamily: 'Sora', fontWeight: FontWeight.bold,
                              fontSize: 14, color: color)),
                          const SizedBox(height: 4),
                          Text('${time.month}/${time.day}  ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                            style: TextStyle(fontFamily: 'DM Sans', fontSize: 11, color: _dimText)),
                        ]),
                      ]),
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────────
  Widget _sectionLabel(String text) => Text(text,
    style: TextStyle(fontFamily: 'Sora', fontSize: 12,
      fontWeight: FontWeight.bold, letterSpacing: 1.2, color: _dimText));

  Widget _buildCompositionRow(String cat, int count, String pct) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        Container(width: 10, height: 10,
          decoration: BoxDecoration(color: _colorFor(cat), shape: BoxShape.circle)),
        const SizedBox(width: 10),
        Text(cat, style: const TextStyle(fontFamily: 'DM Sans', fontSize: 14, fontWeight: FontWeight.w600)),
        const Spacer(),
        Text('$count  ·  $pct',
          style: TextStyle(fontFamily: 'DM Sans', fontSize: 13, color: _dimText)),
      ]),
    );
  }

  Widget _statBox(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _card, borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _border)),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: color, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontFamily: 'DM Sans', fontSize: 12, color: _dimText),
            maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(value, style: TextStyle(fontFamily: 'Sora', fontSize: 22,
            fontWeight: FontWeight.bold, color: color)),
        ])),
      ]),
    );
  }
}

// ─── Viewfinder corner brackets ───────────────────────────────────────────────
class _ViewfinderCorners extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    const s = 32.0;
    const t = 4.0;
    final c = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Stack(children: [
        Positioned(top: 0, left: 0,  child: Container(width: s, height: t, color: c)),
        Positioned(top: 0, left: 0,  child: Container(width: t, height: s, color: c)),
        Positioned(top: 0, right: 0, child: Container(width: s, height: t, color: c)),
        Positioned(top: 0, right: 0, child: Container(width: t, height: s, color: c)),
        Positioned(bottom: 0, left: 0,  child: Container(width: s, height: t, color: c)),
        Positioned(bottom: 0, left: 0,  child: Container(width: t, height: s, color: c)),
        Positioned(bottom: 0, right: 0, child: Container(width: s, height: t, color: c)),
        Positioned(bottom: 0, right: 0, child: Container(width: t, height: s, color: c)),
      ]),
    );
  }
}

// ─── Trend graph data point ───────────────────────────────────────────────────
class _TrendPoint {
  final String label;
  final int count;
  const _TrendPoint(this.label, this.count);
}
