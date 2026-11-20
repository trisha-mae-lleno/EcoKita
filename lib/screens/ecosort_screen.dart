import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:camera/camera.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:flutter/services.dart';
import '../widgets/ecokita_logo.dart';
import '../services/database_service.dart';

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
  Interpreter? _interpreter;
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

  // ── XAI State ───────────────────────────────────────────────────────────────
  // Frozen captured frame bytes (displayed instead of live camera after scan)
  Uint8List? _frozenFrameBytes;
  // Resized img.Image for reuse in occlusion
  img.Image? _capturedResized;
  // Occlusion sensitivity map per class index: classIdx -> List<double> (49 values, 7x7)
  Map<int, List<double>>? _occlusionCache;
  // Currently visualised class index for heatmap
  int _xaiClassIndex = -1;
  // Rendered heatmap PNG overlay
  Uint8List? _heatmapBytes;
  // Whether the heatmap overlay is toggled on
  bool _heatmapVisible = true;
  // Whether we are computing the occlusion map
  bool _isComputingXai = false;

  // Occlusion grid dimensions
  static const int _gridSize = 7;    // 7×7 = 49 patches
  static const int _patchSize = 32;  // pixels per patch (224/7 ≈ 32)
  // Neutral gray fill value (matches [0,255] raw mode)
  static const double _grayFill = 128.0;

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
    await _initCamera();
  }

  Future<void> _loadModel() async {
    try {
      _interpreter = await Interpreter.fromAsset(
        'assets/model/ecosort_model.tflite',
      );
      final labelData = await rootBundle.loadString('assets/model/labels.txt');
      _labels = labelData.trim().split('\n').map((e) => e.trim()).toList();

      if (_interpreter != null) {
        final inputTensor = _interpreter!.getInputTensors()[0];
        debugPrint(
          'Model loaded — type: ${inputTensor.type}  shape: ${inputTensor.shape}',
        );
      }
      if (mounted) setState(() => _modelReady = true);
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
  /// Runs the TFLite model on a pre-resized img.Image and returns raw
  /// softmax scores as List of doubles.
  List<double> _runInference(img.Image resized) {
    final input = List.generate(
      1,
      (_) => List.generate(224, (y) => List.generate(224, (x) {
        final p = resized.getPixel(x, y);
        final r = _channelOrder == 'RGB' ? p.r.toDouble() : p.b.toDouble();
        final g = p.g.toDouble();
        final b = _channelOrder == 'RGB' ? p.b.toDouble() : p.r.toDouble();
        switch (_normMode) {
          case '[0, 1]':  return [r / 255.0, g / 255.0, b / 255.0];
          case '[-1, 1]': return [(r / 127.5) - 1.0, (g / 127.5) - 1.0, (b / 127.5) - 1.0];
          case 'ImageNet':
            return [((r / 255.0) - 0.485) / 0.229,
                    ((g / 255.0) - 0.456) / 0.224,
                    ((b / 255.0) - 0.406) / 0.225];
          default: return [r, g, b];
        }
      })),
    );
    final numClasses = _interpreter!.getOutputTensors()[0].shape.last;
    final output = [List<double>.filled(numClasses, 0.0)];
    _interpreter!.run(input, output);
    return output[0];
  }

  Future<void> _captureAndClassify() async {
    if (!_cameraReady || !_modelReady || _isClassifying) return;
    HapticFeedback.lightImpact();
    setState(() {
      _isClassifying = true;
      _result = null;
      _frozenFrameBytes = null;
      _capturedResized = null;
      _occlusionCache = null;
      _heatmapBytes = null;
      _heatmapVisible = true;
      _xaiClassIndex = -1;
    });

    try {
      await Future.delayed(const Duration(milliseconds: 400));
      final xfile = await _cameraController!.takePicture();
      final bytes = await File(xfile.path).readAsBytes();
      final rawImage = img.decodeImage(bytes);
      if (rawImage == null) throw Exception('Could not decode image');

      // Keep original bytes for the frozen frame display
      final frozenBytes = bytes;

      // Viewfinder-targeted cropping:
      // Crop the central region bounded by the viewfinder box (70% of min dimension,
      // centered around the focus area) rather than squashing the entire cluttered frame.
      final minDim = math.min(rawImage.width, rawImage.height);
      final boxSize = (minDim * 0.70).round();
      final cx = rawImage.width ~/ 2;
      final cy = (rawImage.height * 0.45).round();
      final cropX = math.max(0, cx - boxSize ~/ 2);
      final cropY = math.max(0, cy - boxSize ~/ 2);
      final cropped = img.copyCrop(
        rawImage,
        x: cropX,
        y: cropY,
        width: math.min(boxSize, rawImage.width - cropX),
        height: math.min(boxSize, rawImage.height - cropY),
      );

      final resized = img.copyResize(cropped, width: 224, height: 224);
      final predictions = _runInference(resized);

      // Top-3
      final indices = List.generate(predictions.length, (i) => i);
      indices.sort((a, b) => predictions[b].compareTo(predictions[a]));
      final top3 = indices.take(3).map((idx) => {
        'label':      idx < _labels.length ? _labels[idx] : 'Unknown-$idx',
        'confidence': predictions[idx],
        'classIdx':   idx,
      }).toList();

      debugPrint('\n=============================================');
      for (int rank = 0; rank < top3.length; rank++) {
        final p = top3[rank];
        debugPrint(
          ' ${rank + 1}. ${(p['label'] as String).toUpperCase().padRight(15)} -> '
          '${((p['confidence'] as double) * 100).toStringAsFixed(2)}%',
        );
      }
      debugPrint('=============================================');

      final allScores = List.generate(predictions.length, (i) => {
        'index': i,
        'label': i < _labels.length ? _labels[i] : 'idx$i',
        'score': predictions[i],
      });

      final bestLabel    = top3[0]['label'] as String;
      final bestConf     = top3[0]['confidence'] as double;
      final bestClassIdx = top3[0]['classIdx'] as int;
      final category     = _getCategoryForLabel(bestLabel);

      HapticFeedback.mediumImpact();
      if (mounted) {
        setState(() {
          _isClassifying = false;
          _frozenFrameBytes = frozenBytes;
          _capturedResized  = resized;
          _xaiClassIndex    = bestClassIdx;
          _result = {
            'label':      bestLabel,
            'category':   category,
            'confidence': bestConf,
            'classIdx':   bestClassIdx,
            'top3':       top3,
            'guide':      _guideFor(category),
            'icon':       _iconFor(category),
            'allScores':  allScores,
          };
        });
      }

      // Start XAI computation in background (non-blocking)
      _computeOcclusionMap(resized, bestClassIdx);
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
  //  Occlusion Sensitivity XAI Engine
  // ─────────────────────────────────────────────────────────────────────────
  /// Runs occlusion sensitivity for [targetClassIdx] by sliding a neutral-gray
  /// patch across the 224×224 image in a 7×7 grid (32px patches).
  /// Results are cached so switching classes is instant.
  Future<void> _computeOcclusionMap(img.Image resized, int targetClassIdx) async {
    if (_interpreter == null) return;
    if (_occlusionCache != null && _occlusionCache!.containsKey(targetClassIdx)) {
      _renderHeatmap(targetClassIdx);
      return;
    }

    setState(() => _isComputingXai = true);

    try {
      // Baseline confidence for the target class
      final baseline = _runInference(resized)[targetClassIdx];

      final scores = List<double>.filled(_gridSize * _gridSize, 0.0);
      final step = 224 ~/ _gridSize; // 32

      for (int row = 0; row < _gridSize; row++) {
        for (int col = 0; col < _gridSize; col++) {
          // Clone the image and fill the patch with gray
          final occluded = img.Image.from(resized);
          final x0 = col * step;
          final y0 = row * step;
          final x1 = math.min(x0 + _patchSize, 223);
          final y1 = math.min(y0 + _patchSize, 223);

          for (int py = y0; py <= y1; py++) {
            for (int px = x0; px <= x1; px++) {
              occluded.setPixelRgb(px, py,
                _grayFill.round(), _grayFill.round(), _grayFill.round());
            }
          }

          final conf = _runInference(occluded)[targetClassIdx];
          // Confidence DROP = how important this region is
          scores[row * _gridSize + col] = (baseline - conf).clamp(-1.0, 1.0);
        }
      }

      _occlusionCache ??= {};
      _occlusionCache![targetClassIdx] = scores;

      if (mounted) {
        setState(() => _isComputingXai = false);
        _renderHeatmap(targetClassIdx);
      }
    } catch (e) {
      debugPrint('Occlusion computation failed: $e');
      if (mounted) setState(() => _isComputingXai = false);
    }
  }

  /// Upscales the 7×7 occlusion score grid to a 224×224 semi-transparent
  /// Jet-coloured PNG and stores it in [_heatmapBytes].
  void _renderHeatmap(int classIdx) {
    final scores = _occlusionCache?[classIdx];
    if (scores == null || scores.isEmpty) return;

    // Normalise scores to [0,1] — only positive drops matter
    final maxVal = scores.reduce((a, b) => a > b ? a : b);
    final minVal = scores.reduce((a, b) => a < b ? a : b);
    final range  = (maxVal - minVal).abs();
    final norm   = range > 0
        ? scores.map((s) => ((s - minVal) / range).clamp(0.0, 1.0)).toList()
        : List<double>.filled(scores.length, 0.0);

    // Build 224×224 heatmap using bilinear-ish upscaling
    const size = 224;
    final heatImg = img.Image(width: size, height: size);
    final step = size / _gridSize;

    for (int py = 0; py < size; py++) {
      for (int px = 0; px < size; px++) {
        // Nearest-grid cell (with sub-pixel blending)
        final gxF = (px / step).clamp(0.0, _gridSize - 1.0001);
        final gyF = (py / step).clamp(0.0, _gridSize - 1.0001);
        final gx0 = gxF.floor();
        final gy0 = gyF.floor();
        final gx1 = (gx0 + 1).clamp(0, _gridSize - 1);
        final gy1 = (gy0 + 1).clamp(0, _gridSize - 1);
        final tx = gxF - gx0;
        final ty = gyF - gy0;

        final v00 = norm[gy0 * _gridSize + gx0];
        final v10 = norm[gy0 * _gridSize + gx1];
        final v01 = norm[gy1 * _gridSize + gx0];
        final v11 = norm[gy1 * _gridSize + gx1];
        final val = v00 * (1 - tx) * (1 - ty)
                  + v10 * tx * (1 - ty)
                  + v01 * (1 - tx) * ty
                  + v11 * tx * ty;

        // Jet colormap
        final rgba = _jetColormap(val, alpha: 180);
        heatImg.setPixelRgba(px, py, rgba[0], rgba[1], rgba[2], rgba[3]);
      }
    }

    final pngBytes = Uint8List.fromList(img.encodePng(heatImg));
    if (mounted) {
      setState(() {
        _heatmapBytes   = pngBytes;
        _xaiClassIndex  = classIdx;
        _heatmapVisible = true;
      });
    }
  }

  /// Returns [R, G, B, A] for a Jet colormap value in [0,1].
  List<int> _jetColormap(double t, {int alpha = 180}) {
    t = t.clamp(0.0, 1.0);
    int r, g, b;
    if (t < 0.125) {
      r = 0; g = 0; b = (255 * (0.5 + t * 4)).round();
    } else if (t < 0.375) {
      r = 0; g = (255 * (t - 0.125) * 4).round(); b = 255;
    } else if (t < 0.625) {
      r = (255 * (t - 0.375) * 4).round(); g = 255; b = (255 * (1 - (t - 0.375) * 4)).round();
    } else if (t < 0.875) {
      r = 255; g = (255 * (1 - (t - 0.625) * 4)).round(); b = 0;
    } else {
      r = (255 * (1 - (t - 0.875) * 4)).round(); g = 0; b = 0;
    }
    return [r.clamp(0, 255), g.clamp(0, 255), b.clamp(0, 255), alpha];
  }

  /// Called when user taps one of the Top-3 prediction bars.
  void _selectXaiClass(int classIdx) {
    if (_capturedResized == null) return;
    HapticFeedback.selectionClick();

    setState(() {
      _xaiClassIndex = classIdx;
      _heatmapVisible = true;
    });

    if (_occlusionCache != null && _occlusionCache!.containsKey(classIdx)) {
      _renderHeatmap(classIdx);
    } else {
      _computeOcclusionMap(_capturedResized!, classIdx);
    }
  }

  /// Reset to live camera feed.
  void _resetToLiveCamera() {
    HapticFeedback.lightImpact();
    setState(() {
      _result = null;
      _frozenFrameBytes = null;
      _capturedResized  = null;
      _occlusionCache   = null;
      _heatmapBytes     = null;
      _heatmapVisible   = true;
      _xaiClassIndex    = -1;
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
  /// Returns semantic explanation for the primary prediction, plus a
  /// comparative insight when rank #2 confidence > 15%.
  Map<String, String?> _buildXaiExplanation() {
    if (_result == null) return {'primary': null, 'comparative': null};

    final top3  = _result!['top3'] as List<dynamic>;
    final rank1 = top3[0];
    final rank1Label = (rank1['label'] as String).toLowerCase();
    final rank1Conf  = (rank1['confidence'] as double) * 100;
    final rank1Cat   = _getCategoryForLabel(rank1Label);

    // Primary explanation
    final String primary;
    if (rank1Conf >= 90) {
      primary = 'The model is highly confident (${ rank1Conf.toStringAsFixed(1)}%) this item is ${rank1Label.toUpperCase()}. '
                'Key visual cues: ${_visualCuesFor(rank1Label)}.';
    } else if (rank1Conf >= 65) {
      primary = 'Moderate confidence (${rank1Conf.toStringAsFixed(1)}%) for ${rank1Label.toUpperCase()}. '
                'The highlighted regions show ${_visualCuesFor(rank1Label)}, consistent with $rank1Cat waste.';
    } else {
      primary = 'Low confidence (${rank1Conf.toStringAsFixed(1)}%). The image may contain mixed materials or partial occlusion. '
                'Tap a prediction bar to inspect what visual region drives each class.';
    }

    // Comparative insight when rank #2 > 15%
    String? comparative;
    if (top3.length >= 2) {
      final rank2      = top3[1];
      final rank2Label = (rank2['label'] as String).toLowerCase();
      final rank2Conf  = (rank2['confidence'] as double) * 100;
      if (rank2Conf > 15.0) {
        comparative = _compareLabels(rank1Label, rank2Label, rank2Conf);
      }
    }

    return {'primary': primary, 'comparative': comparative};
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
                    Text('MobileNetV2 + XAI',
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
                  // Background: frozen frame OR live camera OR status
                  if (_cameraError != null)
                    _buildViewfinderMessage('⚠️', _cameraError!, const Color(0xFFFF6B6B))
                  else if (_frozenFrameBytes != null)
                    // Frozen captured frame
                    Image.memory(_frozenFrameBytes!, fit: BoxFit.cover)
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

                  // ── Heatmap overlay (on frozen frame) ───────────────────
                  if (_frozenFrameBytes != null &&
                      _heatmapBytes != null &&
                      _heatmapVisible)
                    Positioned.fill(
                      child: Image.memory(
                        _heatmapBytes!,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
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
                          color: Colors.black.withValues(alpha: 0.7),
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
                            Text('XAI…',
                              style: const TextStyle(
                                color: Colors.white, fontSize: 11,
                                fontFamily: 'Sora', fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    ),

                  // ── Heatmap toggle pill (shown when frozen frame visible) ─
                  if (_frozenFrameBytes != null && _heatmapBytes != null)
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
                                : Colors.black.withValues(alpha: 0.6),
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
                                'XAI Heatmap',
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
                  const SizedBox(height: 14),
                  _buildResultCard(theme),
                  const SizedBox(height: 10),
                  _buildXaiCard(theme),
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
  //  Result Card (with interactive Top 3 prediction bars)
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
          const SizedBox(height: 18),

          // ── Interactive Top 3 ──────────────────────────────────────────
          Row(
            children: [
              Text('TOP 3 PREDICTIONS',
                style: TextStyle(
                  fontFamily: 'Sora', fontSize: 11, fontWeight: FontWeight.bold,
                  letterSpacing: 1.1, color: _dimText)),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: _green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('Tap to inspect heatmap',
                  style: TextStyle(fontFamily: 'DM Sans', fontSize: 10, color: _green,
                    fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 10),

          ...(_result!['top3'] as List<dynamic>).asMap().entries.map((entry) {
            final rank  = entry.key;
            final pred  = entry.value;
            final pLabel    = pred['label'] as String;
            final pConf     = pred['confidence'] as double;
            final pClassIdx = pred['classIdx'] as int;
            final pCat      = _getCategoryForLabel(pLabel);
            final pColor    = _colorFor(pCat);
            final isSelected = pClassIdx == _xaiClassIndex;
            final isComputing = _isComputingXai && isSelected;

            return GestureDetector(
              onTap: () => _selectXaiClass(pClassIdx),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isSelected
                      ? pColor.withValues(alpha: 0.08)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected ? pColor.withValues(alpha: 0.5) : Colors.transparent,
                    width: 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        // Rank badge
                        Container(
                          width: 22, height: 22,
                          decoration: BoxDecoration(
                            color: rank == 0 ? pColor : pColor.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: Text('${rank + 1}',
                              style: TextStyle(
                                fontSize: 10, fontWeight: FontWeight.bold,
                                color: rank == 0 ? Colors.white : pColor)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(pLabel,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                        ),
                        if (isComputing)
                          SizedBox(
                            width: 14, height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2, color: pColor),
                          )
                        else if (isSelected)
                          Icon(Icons.thermostat_rounded, color: pColor, size: 16)
                        else
                          Icon(PhosphorIconsRegular.cursor, color: _dimText, size: 14),
                        const SizedBox(width: 6),
                        Text('${(pConf * 100).toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontFamily: 'Sora', fontSize: 13,
                            fontWeight: FontWeight.bold, color: pColor)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: pConf.clamp(0.0, 1.0),
                        backgroundColor: _border,
                        valueColor: AlwaysStoppedAnimation<Color>(pColor),
                        minHeight: isSelected ? 7 : 5,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),

          const SizedBox(height: 10),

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
  //  XAI Explanation Card
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildXaiCard(ThemeData theme) {
    final explanation = _buildXaiExplanation();
    final primary     = explanation['primary'];
    final comparative = explanation['comparative'];
    if (primary == null) return const SizedBox.shrink();

    final top3      = _result!['top3'] as List<dynamic>;
    final rank1     = top3[0];
    final rank1Cat  = _getCategoryForLabel(rank1['label'] as String);
    final accentCol = _colorFor(rank1Cat);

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
              Text('AI Reasoning',
                style: TextStyle(
                  fontFamily: 'Sora', fontSize: 14,
                  fontWeight: FontWeight.bold, color: _white)),
              const Spacer(),
              if (_isComputingXai)
                Row(
                  children: [
                    SizedBox(width: 12, height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2, color: accentCol)),
                    const SizedBox(width: 5),
                    Text('Computing…',
                      style: TextStyle(fontFamily: 'DM Sans', fontSize: 10, color: _dimText)),
                  ],
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: _green.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('Occlusion XAI',
                    style: TextStyle(fontFamily: 'DM Sans', fontSize: 10,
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

          if (!_isComputingXai && _heatmapBytes != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: accentCol.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(Icons.thermostat_rounded, color: accentCol, size: 14),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Heatmap shows regions the model focused on for '
                      '${(_labels[_xaiClassIndex]).toUpperCase()}. '
                      'Red/warm = high importance, blue/cool = low importance.',
                      style: TextStyle(fontFamily: 'DM Sans', fontSize: 11.5,
                        color: _dimText, height: 1.4)),
                  ),
                ],
              ),
            ),
          ],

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

  // ─────────────────────────────────────────────────────────────────────────
  //  All-Class Scores Card
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildAllScoresCard(ThemeData theme) {
    if (_result?['allScores'] == null) return const SizedBox.shrink();
    final allScores = _result!['allScores'] as List<dynamic>;

    return Container(
      decoration: BoxDecoration(
        color: _card, borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _border),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
          childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          leading: Icon(Icons.bar_chart_rounded, color: _dimText, size: 22),
          title: Text('All Class Scores',
            style: TextStyle(fontFamily: 'Sora', fontSize: 15,
              fontWeight: FontWeight.bold, color: _white)),
          subtitle: Text("Tap to see every category's confidence",
            style: TextStyle(fontFamily: 'DM Sans', fontSize: 12, color: _dimText)),
          iconColor: _dimText,
          collapsedIconColor: _dimText,
          children: [
            Divider(height: 1, color: _border),
            const SizedBox(height: 12),
            ...allScores.map((entry) {
              final idx = entry['index'] as int;
              final lbl = entry['label'] as String;
              final sc  = entry['score'] as double;
              final cat = _getCategoryForLabel(lbl);
              final col = _colorFor(cat);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    SizedBox(width: 24,
                      child: Text('$idx',
                        style: TextStyle(fontFamily: 'DM Sans', fontSize: 12, color: _dimText))),
                    Expanded(flex: 3,
                      child: Text(lbl,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 13, fontWeight: FontWeight.w600))),
                    Expanded(flex: 4,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: sc.clamp(0.0, 1.0),
                          backgroundColor: _border,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            sc > 0.4 ? col : _dimText.withValues(alpha: 0.4)),
                          minHeight: 6,
                        ),
                      )),
                    const SizedBox(width: 10),
                    SizedBox(width: 48,
                      child: Text('${(sc * 100).toStringAsFixed(1)}%',
                        textAlign: TextAlign.right,
                        style: TextStyle(fontFamily: 'Sora', fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: sc > 0.4 ? col : _dimText))),
                  ],
                ),
              );
            }),
          ],
        ),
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
