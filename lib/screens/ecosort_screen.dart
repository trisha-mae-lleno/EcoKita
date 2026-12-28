import 'dart:async';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import '../widgets/ecokita_logo.dart';
import '../services/database_service.dart';
import '../services/ecosort_worker.dart';
import '../services/ecosort_xai_engine.dart';

// ─────────────────────────────────────────────────────────────────────────────
//  EcoSort Screen (3 Tabs: Scanner | Results | Analytics)
// ─────────────────────────────────────────────────────────────────────────────
class EcoSortScreen extends StatefulWidget {
  final bool isActive;
  const EcoSortScreen({super.key, this.isActive = true});

  @override
  State<EcoSortScreen> createState() => _EcoSortScreenState();
}

class _EcoSortScreenState extends State<EcoSortScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late TabController _tabController;
  late AnimationController _pulseCtrl;
  late Animation<double> _pulseAnim;

  // Analytics interval: 0=daily, 1=weekly, 2=monthly
  int _intervalIndex = 1;
  static const List<String> _intervalLabels = ['Daily', 'Weekly', 'Monthly'];

  // Camera
  CameraController? _cameraController;
  bool _cameraReady = false;
  bool _cameraInitializing = false;
  String? _cameraError;

  // Model / worker state
  List<String> _labels = const [
    'battery', 'biological', 'cardboard', 'clothes', 'glass',
    'metal', 'paper', 'plastic', 'shoes', 'trash',
  ];
  bool _modelReady = false;
  bool _hasGradCam = false;
  String? _modelError;

  // Classification & XAI state
  bool _isClassifying = false;
  Map<String, dynamic>? _result;
  Uint8List? _frozenFrameBytes;
  final Map<int, LimeExplanation> _limeCache = {};
  final Map<int, GradCamResult> _gradCamCache = {};
  int _xaiClassIndex = -1;
  bool _isComputingLime = false;
  double _limeProgress = 0.0;
  String _limeStatusText = '';
  bool _showAllPredictions = false;
  bool _showTechnicalDetails = false;
  int _scanToken = 0;
  StreamSubscription<EcoSortLimeUpdate>? _limeSub;

  // Dynamic theme colors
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
    WidgetsBinding.instance.addObserver(this);
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(_handleTabChanged);
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _pulseAnim = Tween(begin: 0.6, end: 1.0).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );
    _initModel();
    if (widget.isActive) {
      _initCamera();
    }
  }

  @override
  void didUpdateWidget(covariant EcoSortScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      if (_tabController.index == 0) {
        _initCamera();
      }
    } else if (!widget.isActive && oldWidget.isActive) {
      _disposeCamera();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.isActive) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _disposeCamera();
    } else if (state == AppLifecycleState.resumed &&
        _tabController.index == 0) {
      _initCamera();
    }
  }

  void _handleTabChanged() {
    if (!widget.isActive) return;
    if (_tabController.index == 0) {
      if (_cameraController == null) {
        _initCamera();
      } else if (_cameraReady && _cameraController!.value.isPreviewPaused) {
        _cameraController?.resumePreview().catchError((_) {});
      }
    } else if (!_tabController.indexIsChanging &&
        _cameraReady &&
        !_cameraController!.value.isPreviewPaused) {
      _cameraController?.pausePreview().catchError((_) {});
    }
  }

  Future<void> _initModel() async {
    try {
      final info = await EcoSortWorker.instance.ensureInitialized();
      if (!mounted) return;
      setState(() {
        if (info.labels.isNotEmpty) _labels = info.labels;
        _hasGradCam = info.hasGradCam;
        _modelReady = true;
        _modelError = null;
      });
    } on UnsupportedError catch (e) {
      if (mounted) {
        setState(() => _modelError = e.message);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _modelError = 'Model failed to load: $e');
      }
    }
  }

  Future<void> _initCamera() async {
    if (_cameraInitializing || _cameraController != null || _modelError != null) {
      return;
    }
    _cameraInitializing = true;
    try {
      final cameras = await availableCameras();
      if (!mounted || !widget.isActive) return;
      if (cameras.isEmpty) {
        setState(() => _cameraError = 'No camera found on this device.');
        return;
      }

      final controller = CameraController(
        cameras.first,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

      await controller.initialize();
      if (!mounted || !widget.isActive) {
        await controller.dispose();
        return;
      }

      _cameraController = controller;
      setState(() {
        _cameraReady = true;
        _cameraError = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _cameraError = 'Camera unavailable: $e');
      }
    } finally {
      _cameraInitializing = false;
    }
  }

  Future<void> _disposeCamera() async {
    final ctrl = _cameraController;
    _cameraController = null;
    if (mounted && _cameraReady) {
      setState(() => _cameraReady = false);
    } else {
      _cameraReady = false;
    }
    try {
      await ctrl?.dispose();
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scanToken++;
    EcoSortWorker.instance.cancelScan(_scanToken);
    _limeSub?.cancel();
    _tabController.removeListener(_handleTabChanged);
    _tabController.dispose();
    _pulseCtrl.dispose();
    _cameraController?.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Category Helpers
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
        return 'Place in the organic bin or compost at home.';
      case 'Hazardous':
        return 'Keep separate from regular trash and bring to your nearest MRF.';
      case 'Landfill':
        return 'Place in the general waste bin for landfill disposal.';
      default:
        return 'Check your local barangay waste guidelines.';
    }
  }

  String _iconFor(String cat) {
    switch (cat) {
      case 'Recyclable':
        return '♻️';
      case 'Organic':
        return '🌿';
      case 'Hazardous':
        return '⚠️';
      case 'Landfill':
        return '🗑️';
      default:
        return '❓';
    }
  }

  Color _colorFor(String cat) {
    switch (cat) {
      case 'Recyclable':
        return const Color(0xFF6FCF97);
      case 'Organic':
        return const Color(0xFFF4C842);
      case 'Hazardous':
        return const Color(0xFFFF6B6B);
      case 'Landfill':
        return const Color(0xFF90A4AE);
      default:
        return const Color(0xFF6FCF97);
    }
  }

  String _titleCase(String raw) {
    if (raw.isEmpty) return 'Unknown';
    return '${raw[0].toUpperCase()}${raw.substring(1)}';
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Capture, Background Inference, Grad-CAM & Local LIME
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _captureAndClassify() async {
    final controller = _cameraController;
    if (!_cameraReady ||
        !_modelReady ||
        _isClassifying ||
        controller == null ||
        !controller.value.isInitialized ||
        controller.value.isTakingPicture) {
      return;
    }

    HapticFeedback.lightImpact();
    final currentToken = ++_scanToken;
    await _limeSub?.cancel();
    EcoSortWorker.instance.cancelScan(currentToken);

    setState(() {
      _isClassifying = true;
      _result = null;
      _frozenFrameBytes = null;
      _limeCache.clear();
      _gradCamCache.clear();
      _xaiClassIndex = -1;
      _isComputingLime = false;
      _limeProgress = 0.0;
      _limeStatusText = '';
      _showAllPredictions = false;
      _showTechnicalDetails = false;
    });

    try {
      if (controller.value.isPreviewPaused) {
        await controller.resumePreview();
      }
      final xfile = await controller.takePicture();
      final rawBytes = await xfile.readAsBytes();
      EcoSortWorker.instance.deleteTempFile(xfile.path);
      if (!mounted || currentToken != _scanToken) return;

      // All JPEG decode, orientation, crop, resize, TFLite inference & Grad-CAM
      // happen on the persistent background isolate (zero UI freezing / ANR).
      final classify = await EcoSortWorker.instance.classifyCapturedImage(
        rawBytes,
        scanToken: currentToken,
      );
      if (!mounted || currentToken != _scanToken) return;

      final predictions = classify.predictions;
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

      final best = rankedAll.first;
      final bestLabel = best['label'] as String;
      final bestConf = best['confidence'] as double;
      final bestClassIdx = best['classIdx'] as int;
      final category = best['category'] as String;

      if (classify.gradCam != null) {
        _gradCamCache[bestClassIdx] = classify.gradCam!;
      }

      HapticFeedback.mediumImpact();
      setState(() {
        _isClassifying = false;
        _hasGradCam = classify.hasGradCam;
        _frozenFrameBytes = classify.frozenFrameBytes;
        _xaiClassIndex = bestClassIdx;
        _isComputingLime = true;
        _limeProgress = 0.05;
        _limeStatusText = 'Starting LIME…';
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

      // Automatically open the dedicated Results tab right after capture!
      _tabController.animateTo(1);

      // Run Local LIME asynchronously on the background isolate
      _startBackgroundLime(currentToken, bestClassIdx);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isClassifying = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not scan photo: $e'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _startBackgroundLime(int scanToken, int initialClassIdx) {
    _limeSub?.cancel();
    _limeSub = EcoSortWorker.instance
        .runLocalLime(
          scanToken: scanToken,
          initialClassIdx: initialClassIdx,
          numSamples: 36,
        )
        .listen((update) {
      if (!mounted || update.scanToken != _scanToken) return;

      if (update.isDone) {
        if (update.explanation != null) {
          _limeCache[update.explanation!.classIdx] = update.explanation!;
        }
        setState(() {
          _isComputingLime = false;
          _limeProgress = 1.0;
          _limeStatusText = '';
        });

        // If user switched to a different class while LIME was still running,
        // immediately compute that class's LIME explanation too.
        if (_xaiClassIndex >= 0 &&
            !_limeCache.containsKey(_xaiClassIndex) &&
            update.error == null) {
          _fetchClassXai(_xaiClassIndex, scanToken);
        }
      } else {
        setState(() {
          _limeProgress = update.progress;
          _limeStatusText = update.statusText;
        });
      }
    });
  }

  Future<void> _selectXaiClass(int classIdx) async {
    if (_result == null || classIdx == _xaiClassIndex) return;
    HapticFeedback.selectionClick();
    setState(() => _xaiClassIndex = classIdx);

    final needsLime = !_isComputingLime && !_limeCache.containsKey(classIdx);
    final needsGradCam = _hasGradCam && !_gradCamCache.containsKey(classIdx);
    if (needsLime || needsGradCam) {
      await _fetchClassXai(classIdx, _scanToken);
    }
  }

  Future<void> _fetchClassXai(int classIdx, int scanToken) async {
    try {
      final xai = await EcoSortWorker.instance.explainClass(
        scanToken: scanToken,
        classIdx: classIdx,
      );
      if (!mounted || xai.scanToken != _scanToken) return;
      setState(() {
        if (xai.gradCam != null) _gradCamCache[classIdx] = xai.gradCam!;
        if (xai.lime != null) _limeCache[classIdx] = xai.lime!;
      });
    } catch (_) {}
  }

  LimeExplanation? get _currentLime => _limeCache[_xaiClassIndex];
  GradCamResult? get _currentGradCam => _gradCamCache[_xaiClassIndex];

  void _scanAnother() {
    HapticFeedback.lightImpact();
    _tabController.animateTo(0);
  }

  void _clearResultAndScanAgain() {
    HapticFeedback.lightImpact();
    _scanToken++;
    _limeSub?.cancel();
    EcoSortWorker.instance.cancelScan(_scanToken);
    setState(() {
      _result = null;
      _frozenFrameBytes = null;
      _limeCache.clear();
      _gradCamCache.clear();
      _xaiClassIndex = -1;
      _isComputingLime = false;
      _limeProgress = 0.0;
      _limeStatusText = '';
    });
    _tabController.animateTo(0);
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Log Result
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _logResult() async {
    if (_result == null) return;
    HapticFeedback.selectionClick();

    final label = (_result!['label'] ?? 'Scanned Item').toString();
    final category = _result!['category'] as String;
    final confidence = _result!['confidence'] as double;

    try {
      await DatabaseService.instance.logScan(
        name: label,
        category: category,
        confidence: confidence,
      );
      if (!mounted) return;
      _clearResultAndScanAgain();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Text(
                'Logged ${_titleCase(label)}!  +10 EcoPoints',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not save scan: ${e.toString().replaceAll('PostgrestException: ', '')}',
          ),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Concise, Human-Friendly Explanation Text
  // ─────────────────────────────────────────────────────────────────────────
  ({String title, String summary, String? runnerUpNote}) _buildSimpleExplanation() {
    final rankedAll = (_result!['rankedAll'] as List<dynamic>).cast<Map<String, dynamic>>();
    final rank1 = rankedAll.first;
    final selected = rankedAll.firstWhere(
      (e) => e['classIdx'] == _xaiClassIndex,
      orElse: () => rank1,
    );

    final selRank = selected['rank'] as int;
    final selLabel = _titleCase(selected['label'] as String);
    final selConf = (selected['confidence'] as double) * 100;
    final selCat = selected['category'] as String;
    final lime = _currentLime;
    final gcam = _currentGradCam;

    final title = selRank == 1
        ? 'Why $selLabel?'
        : 'Checking #$selRank: $selLabel (${selConf.toStringAsFixed(1)}%)';

    final parts = <String>[];
    if (selRank == 1) {
      final level = selConf >= 85
          ? 'high'
          : (selConf >= 60 ? 'moderate' : 'low');
      parts.add(
        'Detected $selLabel ($selCat) with $level confidence (${selConf.toStringAsFixed(1)}%).',
      );
    } else {
      parts.add(
        'The model gives $selLabel a ${selConf.toStringAsFixed(1)}% match compared to #1 ${_titleCase(rank1['label'] as String)}.',
      );
    }

    if (gcam != null && lime != null && lime.topSupporting.isNotEmpty) {
      final limeSpot = lime.topSupporting.first.superpixel.regionLabel;
      if (gcam.hotspotLabel == limeSpot) {
        parts.add(
          'Both Grad-CAM and LIME highlight the ${gcam.hotspotLabel} area of the photo as the strongest match.',
        );
      } else {
        parts.add(
          'Grad-CAM focused on the ${gcam.hotspotLabel} area, while LIME found the strongest support in the $limeSpot region.',
        );
      }
    } else if (gcam != null) {
      parts.add(
        'Grad-CAM focused most strongly on the ${gcam.hotspotLabel} area of the item.',
      );
    } else if (lime != null && lime.topSupporting.isNotEmpty) {
      final limeSpot = lime.topSupporting.first.superpixel.regionLabel;
      parts.add(
        'LIME shows the $limeSpot area contributed most to this prediction.',
      );
    }

    String? runnerUpNote;
    if (selRank == 1 && rankedAll.length >= 2) {
      final r2 = rankedAll[1];
      final r2Conf = (r2['confidence'] as double) * 100;
      if (r2Conf >= 15.0) {
        final r2Name = _titleCase(r2['label'] as String);
        runnerUpNote =
            'Close runner-up: $r2Name (${r2Conf.toStringAsFixed(1)}%). Tap $r2Name below to compare its visual maps.';
      }
    }

    return (
      title: title,
      summary: parts.join(' '),
      runnerUpNote: runnerUpNote,
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Build
  // ─────────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(theme),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildScannerTab(theme),
                  _buildResultsTab(theme),
                  _buildAnalyticsTab(theme),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme) {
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
                      Text(
                        'EcoSort',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                      Text(
                        'Waste Classifier',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: _dimText,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: _green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: _green.withValues(alpha: 0.25)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(PhosphorIconsRegular.cpu, color: _green, size: 14),
                    const SizedBox(width: 6),
                    Text(
                      _hasGradCam ? 'Grad-CAM + LIME' : 'LIME XAI',
                      style: TextStyle(
                        fontFamily: 'DM Sans',
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: _green,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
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
              labelStyle: const TextStyle(
                fontFamily: 'Sora',
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
              unselectedLabelStyle: const TextStyle(
                fontFamily: 'Sora',
                fontSize: 13,
              ),
              indicatorSize: TabBarIndicatorSize.tab,
              dividerColor: Colors.transparent,
              tabs: [
                const Tab(text: 'Scanner'),
                Tab(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Results'),
                      if (_result != null) ...[
                        const SizedBox(width: 5),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: _colorFor(_result!['category'] as String),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Tab(text: 'Analytics'),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Tab 1: Scanner (Dedicated Camera Capture)
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildScannerTab(ThemeData theme) {
    final activeError = _modelError ?? _cameraError;
    final canScan = _cameraReady && _modelReady && !_isClassifying;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        children: [
          // Live Camera Viewfinder
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (activeError != null)
                    _buildViewfinderMessage(
                      '⚠️',
                      activeError,
                      const Color(0xFFFF6B6B),
                      showRetry: _modelError == null,
                    )
                  else if (!_cameraReady || _cameraController == null)
                    _buildViewfinderMessage('⏳', 'Starting camera…', _dimText)
                  else
                    FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: 100,
                        height: 100 *
                            (_cameraController!.value.aspectRatio > 0
                                ? _cameraController!.value.aspectRatio
                                : 4 / 3),
                        child: CameraPreview(_cameraController!),
                      ),
                    ),

                  // Corner guide brackets
                  Positioned.fill(child: _ViewfinderCorners()),

                  // Bottom helper tip inside viewfinder
                  if (activeError == null && !_isClassifying)
                    Positioned(
                      bottom: 16,
                      left: 24,
                      right: 24,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text(
                            'Center one waste item inside the frame',
                            style: TextStyle(
                              fontFamily: 'DM Sans',
                              fontSize: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Classifying overlay
                  if (_isClassifying)
                    Container(
                      color: Colors.black.withValues(alpha: 0.65),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedBuilder(
                              animation: _pulseAnim,
                              builder: (context, _) => Opacity(
                                opacity: _pulseAnim.value,
                                child: Container(
                                  width: 72,
                                  height: 72,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: _green, width: 3),
                                  ),
                                  child: Center(
                                    child: SizedBox(
                                      width: 30,
                                      height: 30,
                                      child: CircularProgressIndicator(
                                        color: _green,
                                        strokeWidth: 3,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Analyzing item…',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          // Primary Scan Button
          GestureDetector(
            onTap: canScan ? _captureAndClassify : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                gradient: canScan
                    ? const LinearGradient(
                        colors: [Color(0xFF52C77A), Color(0xFF3EA862)],
                      )
                    : null,
                color: canScan ? null : _surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _border),
                boxShadow: canScan
                    ? [
                        BoxShadow(
                          color: _green.withValues(alpha: 0.3),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ]
                    : [],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.camera_alt_rounded,
                    size: 20,
                    color: canScan ? Colors.white : _dimText,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    _isClassifying
                        ? 'Analyzing…'
                        : (!_modelReady
                            ? 'Loading AI model…'
                            : (!_cameraReady
                                ? 'Starting camera…'
                                : 'Scan Waste Item')),
                    style: TextStyle(
                      fontFamily: 'Sora',
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: canScan ? Colors.white : _dimText,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Quick jump back to latest scan result
          if (_result != null && !_isClassifying) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: TextButton.icon(
                onPressed: () => _tabController.animateTo(1),
                icon: Icon(Icons.photo_library_outlined, size: 16, color: _green),
                label: Text(
                  'View Last Result (${_titleCase(_result!['label'] as String)})',
                  style: TextStyle(
                    fontFamily: 'Sora',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _green,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildViewfinderMessage(
    String emoji,
    String message,
    Color color, {
    bool showRetry = false,
  }) {
    return Container(
      color: _surface,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(emoji, style: const TextStyle(fontSize: 44)),
              const SizedBox(height: 14),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'DM Sans',
                  fontSize: 13.5,
                  color: color,
                  height: 1.4,
                ),
              ),
              if (showRetry) ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () {
                    setState(() => _cameraError = null);
                    _initCamera();
                  },
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Retry Camera'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Tab 2: Results (Separate Photo Visuals + Concise Explanation + Scores)
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildResultsTab(ThemeData theme) {
    if (_result == null || _frozenFrameBytes == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: _green.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.document_scanner_rounded,
                  size: 42,
                  color: _green,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'No Scan Results Yet',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Take a photo on the Scanner tab to view the waste category along with separate Grad-CAM, LIME, and Heatmap photos.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'DM Sans',
                  fontSize: 13.5,
                  color: _dimText,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () => _tabController.animateTo(0),
                icon: const Icon(Icons.camera_alt_rounded, size: 18),
                label: const Text(
                  'Open Scanner',
                  style: TextStyle(fontFamily: 'Sora', fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildResultSummaryCard(theme),
          const SizedBox(height: 18),
          _buildVisualPhotosSection(theme),
          const SizedBox(height: 16),
          _buildSimpleExplanationCard(theme),
          const SizedBox(height: 16),
          _buildPredictionsCard(theme),
        ],
      ),
    );
  }

  Widget _buildResultSummaryCard(ThemeData theme) {
    final cat = _result!['category'] as String;
    final color = _colorFor(cat);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color.withValues(alpha: 0.4), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(_result!['icon'] as String, style: const TextStyle(fontSize: 28)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (_result!['label'] as String).toUpperCase(),
                      style: TextStyle(
                        fontFamily: 'Sora',
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                    Text(
                      cat,
                      style: TextStyle(
                        fontFamily: 'DM Sans',
                        fontSize: 13,
                        color: _dimText,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${((_result!['confidence'] as double) * 100).toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontFamily: 'Sora',
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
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
                  child: Text(
                    _result!['guide'] as String,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _scanAnother,
                  icon: const Icon(Icons.camera_alt_outlined, size: 17),
                  label: const Text(
                    'Scan Again',
                    style: TextStyle(
                      fontFamily: 'Sora',
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: color,
                    side: BorderSide(color: color.withValues(alpha: 0.5), width: 1.5),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _logResult,
                  icon: const Icon(Icons.check_rounded, size: 17),
                  label: const Text(
                    'Log (+10 pts)',
                    style: TextStyle(
                      fontFamily: 'Sora',
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: color,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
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
  //  Separate XAI Photo Cards Grid (Original | Grad-CAM | LIME | Heatmap)
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildVisualPhotosSection(ThemeData theme) {
    final lime = _currentLime;
    final gcam = _currentGradCam;

    final rankedAll = (_result!['rankedAll'] as List<dynamic>).cast<Map<String, dynamic>>();
    final selected = rankedAll.firstWhere(
      (e) => e['classIdx'] == _xaiClassIndex,
      orElse: () => rankedAll.first,
    );
    final selectedLabel = _titleCase(selected['label'] as String);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _sectionLabel('VISUAL RESULTS · ${selectedLabel.toUpperCase()}'),
            Text(
              'Tap photo to zoom',
              style: TextStyle(
                fontFamily: 'DM Sans',
                fontSize: 11.5,
                color: _dimText,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _buildVisualPhotoCard(
                title: 'Original',
                subtitle: 'Captured item',
                badgeColor: const Color(0xFF607D8B),
                overlayBytes: null,
                isLoading: false,
                onTap: () => _openPhotoZoomDialog(
                  title: 'Original Photo',
                  caption: 'Cropped area analyzed by EcoSort.',
                  overlayBytes: null,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildVisualPhotoCard(
                title: 'Grad-CAM',
                subtitle: gcam != null
                    ? 'Focus: ${gcam.hotspotLabel}'
                    : 'Not supported',
                badgeColor: const Color(0xFFFF7043),
                overlayBytes: gcam?.heatmapPng,
                isLoading: false,
                unavailableText: gcam == null ? 'Unavailable' : null,
                onTap: gcam == null
                    ? null
                    : () => _openPhotoZoomDialog(
                          title: 'Grad-CAM · $selectedLabel',
                          caption:
                              'Warmer red/yellow zones show where the CNN focused most (${gcam.hotspotLabel}).',
                          overlayBytes: gcam.heatmapPng,
                          showHeatScale: true,
                        ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildVisualPhotoCard(
                title: 'LIME Regions',
                subtitle: lime != null
                    ? 'Green helps · Red opposes'
                    : (_isComputingLime
                        ? _limeStatusText.isNotEmpty
                            ? _limeStatusText
                            : 'Computing…'
                        : 'Preparing…'),
                badgeColor: const Color(0xFF4CD980),
                overlayBytes: lime?.superpixelOverlayPng,
                isLoading: _isComputingLime && lime == null,
                loadingProgress: _limeProgress,
                onTap: lime == null
                    ? null
                    : () => _openPhotoZoomDialog(
                          title: 'LIME Regions · $selectedLabel',
                          caption:
                              'Green regions pushed the prediction toward $selectedLabel; red regions pushed against it.',
                          overlayBytes: lime.superpixelOverlayPng,
                          alternateOverlayBytes: lime.positiveMaskPng,
                          alternateToggleLabel: 'Isolate Supporting Areas',
                          showLimeLegend: true,
                        ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildVisualPhotoCard(
                title: 'Heatmap',
                subtitle: lime != null
                    ? 'Region importance'
                    : (_isComputingLime
                        ? '${(_limeProgress * 100).round()}% ready'
                        : 'Preparing…'),
                badgeColor: const Color(0xFF42A5F5),
                overlayBytes: lime?.smoothHeatmapPng,
                isLoading: _isComputingLime && lime == null,
                loadingProgress: _limeProgress,
                onTap: lime == null
                    ? null
                    : () => _openPhotoZoomDialog(
                          title: 'Importance Heatmap · $selectedLabel',
                          caption:
                              'Smooth thermal map highlighting the areas that most supported $selectedLabel.',
                          overlayBytes: lime.smoothHeatmapPng,
                          showHeatScale: true,
                        ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildVisualPhotoCard({
    required String title,
    required String subtitle,
    required Color badgeColor,
    required Uint8List? overlayBytes,
    required bool isLoading,
    double loadingProgress = 0.0,
    String? unavailableText,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(
                    _frozenFrameBytes!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
                  if (overlayBytes != null)
                    Image.memory(
                      overlayBytes,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    ),
                  if (isLoading)
                    Container(
                      color: Colors.black.withValues(alpha: 0.55),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                value: loadingProgress > 0.05
                                    ? loadingProgress
                                    : null,
                                color: Colors.white,
                                strokeWidth: 2.5,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${(loadingProgress * 100).round()}%',
                              style: const TextStyle(
                                fontFamily: 'Sora',
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (unavailableText != null)
                    Container(
                      color: Colors.black.withValues(alpha: 0.55),
                      child: Center(
                        child: Text(
                          unavailableText,
                          style: const TextStyle(
                            fontFamily: 'DM Sans',
                            fontSize: 12,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: badgeColor.withValues(alpha: 0.8),
                        ),
                      ),
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontFamily: 'Sora',
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  if (onTap != null && !isLoading)
                    Positioned(
                      bottom: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.6),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.zoom_in_rounded,
                          color: Colors.white,
                          size: 15,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'DM Sans',
                  fontSize: 11.5,
                  color: _dimText,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openPhotoZoomDialog({
    required String title,
    required String caption,
    required Uint8List? overlayBytes,
    Uint8List? alternateOverlayBytes,
    String? alternateToggleLabel,
    bool showLimeLegend = false,
    bool showHeatScale = false,
  }) {
    if (_frozenFrameBytes == null) return;
    bool useAlternate = false;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final activeOverlay =
                useAlternate && alternateOverlayBytes != null
                    ? alternateOverlayBytes
                    : overlayBytes;

            return Dialog(
              backgroundColor: _card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              insetPadding: const EdgeInsets.all(20),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(
                              fontFamily: 'Sora',
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: _white,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          icon: Icon(Icons.close_rounded, color: _dimText),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.memory(
                              _frozenFrameBytes!,
                              fit: BoxFit.cover,
                            ),
                            if (activeOverlay != null)
                              Image.memory(
                                activeOverlay,
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      caption,
                      style: TextStyle(
                        fontFamily: 'DM Sans',
                        fontSize: 13,
                        color: _dimText,
                        height: 1.4,
                      ),
                    ),
                    if (showLimeLegend) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 14,
                        children: [
                          _miniColorLegend(const Color(0xFF4CD980), 'Supports'),
                          _miniColorLegend(const Color(0xFFFF5C5C), 'Opposes'),
                        ],
                      ),
                    ],
                    if (showHeatScale) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text(
                            'Low',
                            style: TextStyle(
                              fontFamily: 'DM Sans',
                              fontSize: 11,
                              color: _dimText,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Container(
                              height: 8,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(4),
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFF0000FF),
                                    Color(0xFF00FFFF),
                                    Color(0xFF00FF00),
                                    Color(0xFFFFFF00),
                                    Color(0xFFFF0000),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'High',
                            style: TextStyle(
                              fontFamily: 'DM Sans',
                              fontSize: 11,
                              color: _dimText,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (alternateOverlayBytes != null &&
                        alternateToggleLabel != null) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: () =>
                              setDialogState(() => useAlternate = !useAlternate),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _green,
                            side: BorderSide(color: _green.withValues(alpha: 0.5)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            useAlternate
                                ? 'Show Full LIME Overlay'
                                : alternateToggleLabel,
                            style: const TextStyle(
                              fontFamily: 'Sora',
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Concise Explanation Card + Optional Collapsible Technical Details
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildSimpleExplanationCard(ThemeData theme) {
    final exp = _buildSimpleExplanation();
    final lime = _currentLime;
    final gcam = _currentGradCam;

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
              Icon(PhosphorIconsRegular.sparkle, color: _green, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  exp.title,
                  style: TextStyle(
                    fontFamily: 'Sora',
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: _white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            exp.summary,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
          if (exp.runnerUpNote != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFEDD34E).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFFEDD34E).withValues(alpha: 0.4),
                ),
              ),
              child: Text(
                exp.runnerUpNote!,
                style: TextStyle(
                  fontFamily: 'DM Sans',
                  fontSize: 12,
                  height: 1.4,
                  color: _white.withValues(alpha: 0.85),
                ),
              ),
            ),
          ],

          // Compact expandable technical breakdown (kept hidden by default)
          if (lime != null || gcam != null) ...[
            const SizedBox(height: 10),
            InkWell(
              onTap: () =>
                  setState(() => _showTechnicalDetails = !_showTechnicalDetails),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Text(
                      _showTechnicalDetails
                          ? 'Hide region weights'
                          : 'View region weights',
                      style: TextStyle(
                        fontFamily: 'Sora',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _green,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _showTechnicalDetails
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: _green,
                    ),
                  ],
                ),
              ),
            ),
            if (_showTechnicalDetails) ...[
              const SizedBox(height: 10),
              if (gcam != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Grad-CAM peak: ${gcam.hotspotLabel} (${gcam.gridH}×${gcam.gridW} conv map)',
                    style: TextStyle(
                      fontFamily: 'DM Sans',
                      fontSize: 12,
                      color: _dimText,
                    ),
                  ),
                ),
              if (lime != null) _buildCompactLimeBars(lime),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildCompactLimeBars(LimeExplanation lime) {
    final maxAbs = lime.rankedFeatures.fold<double>(
      0.001,
      (m, f) => math.max(m, f.weight.abs()),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'LIME top regions (fit R² ${lime.rSquared.toStringAsFixed(2)})',
          style: TextStyle(
            fontFamily: 'DM Sans',
            fontSize: 12,
            color: _dimText,
          ),
        ),
        const SizedBox(height: 8),
        ...lime.rankedFeatures.take(6).map((f) {
          final sp = f.superpixel;
          final isPos = f.weight >= 0;
          final barColor =
              isPos ? const Color(0xFF4CD980) : const Color(0xFFFF5C5C);
          final frac = (f.weight.abs() / maxAbs).clamp(0.0, 1.0);
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: Color.fromARGB(255, sp.meanR, sp.meanG, sp.meanB),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: _border),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 88,
                  child: Text(
                    sp.regionLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'DM Sans',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _white,
                    ),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: frac,
                      backgroundColor: _border,
                      valueColor: AlwaysStoppedAnimation<Color>(barColor),
                      minHeight: 7,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 50,
                  child: Text(
                    '${isPos ? '+' : ''}${f.weight.toStringAsFixed(2)}',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontFamily: 'Sora',
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: barColor,
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _miniColorLegend(Color color, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          text,
          style: TextStyle(fontFamily: 'DM Sans', fontSize: 11.5, color: _dimText),
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Predictions Breakdown (Tap any class to update all 3 XAI visual photos)
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildPredictionsCard(ThemeData theme) {
    final rankedAll = (_result!['rankedAll'] as List<dynamic>).cast<Map<String, dynamic>>();
    final visible = _showAllPredictions ? rankedAll : rankedAll.take(4).toList();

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
              Icon(Icons.bar_chart_rounded, color: _green, size: 19),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Class Confidence',
                  style: TextStyle(
                    fontFamily: 'Sora',
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: _white,
                  ),
                ),
              ),
              Text(
                'Tap to inspect',
                style: TextStyle(
                  fontFamily: 'DM Sans',
                  fontSize: 11.5,
                  color: _dimText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...visible.map((entry) {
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
                duration: const Duration(milliseconds: 160),
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                decoration: BoxDecoration(
                  color: isSelected
                      ? col.withValues(alpha: 0.1)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected
                        ? col.withValues(alpha: 0.55)
                        : _border.withValues(alpha: 0.5),
                    width: isSelected ? 1.5 : 1,
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 22,
                          height: 22,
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
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: isSelected || rank == 1
                                    ? Colors.white
                                    : col,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            _titleCase(lbl),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 52,
                          child: Text(
                            '${(sc * 100).toStringAsFixed(1)}%',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontFamily: 'Sora',
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: isSelected || sc > 0.15 ? col : _dimText,
                            ),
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
                          isSelected || sc > 0.05
                              ? col
                              : _dimText.withValues(alpha: 0.4),
                        ),
                        minHeight: isSelected ? 6 : 4.5,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
          if (rankedAll.length > 4)
            Center(
              child: TextButton(
                onPressed: () =>
                    setState(() => _showAllPredictions = !_showAllPredictions),
                child: Text(
                  _showAllPredictions
                      ? 'Show Top 4'
                      : 'Show All ${rankedAll.length} Classes',
                  style: TextStyle(
                    fontFamily: 'Sora',
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: _green,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  //  Tab 3: Analytics
  // ─────────────────────────────────────────────────────────────────────────
  List<Map<String, dynamic>> _filteredHistory(List<Map<String, dynamic>> all) {
    final now = DateTime.now();
    return all.where((e) {
      final ts = e['timestamp'] as DateTime;
      switch (_intervalIndex) {
        case 0:
          return ts.isAfter(now.subtract(const Duration(hours: 24)));
        case 1:
          return ts.isAfter(now.subtract(const Duration(days: 7)));
        case 2:
          return ts.isAfter(now.subtract(const Duration(days: 30)));
        default:
          return true;
      }
    }).toList();
  }

  List<_TrendPoint> _buildTrendPoints(List<Map<String, dynamic>> filtered) {
    final now = DateTime.now();
    switch (_intervalIndex) {
      case 0:
        return List.generate(8, (i) {
          final start = now.subtract(Duration(hours: (7 - i) * 3 + 3));
          final end = now.subtract(Duration(hours: (7 - i) * 3));
          final count = filtered
              .where((e) =>
                  (e['timestamp'] as DateTime).isAfter(start) &&
                  !(e['timestamp'] as DateTime).isAfter(end))
              .length;
          return _TrendPoint('${start.hour.toString().padLeft(2, '0')}h', count);
        });
      case 1:
        return List.generate(7, (i) {
          final day = now.subtract(Duration(days: 6 - i));
          final count = filtered.where((e) {
            final ts = e['timestamp'] as DateTime;
            return ts.year == day.year &&
                ts.month == day.month &&
                ts.day == day.day;
          }).length;
          return _TrendPoint(_shortDay(day.weekday), count);
        });
      case 2:
        return List.generate(4, (i) {
          final start = now.subtract(Duration(days: (3 - i) * 7 + 7));
          final end = now.subtract(Duration(days: (3 - i) * 7));
          final count = filtered
              .where((e) =>
                  (e['timestamp'] as DateTime).isAfter(start) &&
                  !(e['timestamp'] as DateTime).isAfter(end))
              .length;
          return _TrendPoint('W${i + 1}', count);
        });
      default:
        return [];
    }
  }

  String _shortDay(int weekday) {
    const d = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return d[(weekday - 1).clamp(0, 6)];
  }

  Map<String, int> _labelFrequency(List<Map<String, dynamic>> filtered) {
    final map = <String, int>{};
    for (final label in _labels) {
      map[label] = 0;
    }
    for (final e in filtered) {
      final name = (e['name'] as String).toLowerCase();
      if (map.containsKey(name)) map[name] = map[name]! + 1;
    }
    return map;
  }

  Widget _buildAnalyticsTab(ThemeData theme) {
    return ListenableBuilder(
      listenable: DatabaseService.instance,
      builder: (context, _) {
        final db = DatabaseService.instance;
        final allHistory = db.scanHistory;
        final filtered = _filteredHistory(allHistory);
        final total = filtered.length;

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

        final freqMap = _labelFrequency(filtered);
        final sortedLabels = freqMap.keys.toList()
          ..sort((a, b) => freqMap[b]!.compareTo(freqMap[a]!));
        final maxFreq = freqMap.values.fold(0, (m, v) => v > m ? v : m);

        final trendPoints = _buildTrendPoints(allHistory);
        final maxTrend =
            trendPoints.fold(0, (m, p) => p.count > m ? p.count : m);

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _statBox(
                      'Total Scans',
                      '${allHistory.length}',
                      Icons.qr_code_scanner_rounded,
                      const Color(0xFF6FCF97),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _statBox(
                      'EcoPoints',
                      '${db.ecoPoints}',
                      Icons.bolt_rounded,
                      const Color(0xFFF4C842),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Interval selector
              Container(
                height: 42,
                decoration: BoxDecoration(
                  color: _surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _border),
                ),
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
                            color: active
                                ? _green.withValues(alpha: 0.18)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: active
                                ? Border.all(
                                    color: _green.withValues(alpha: 0.4),
                                    width: 1.2,
                                  )
                                : null,
                          ),
                          child: Center(
                            child: Text(
                              _intervalLabels[i],
                              style: TextStyle(
                                fontFamily: 'Sora',
                                fontSize: 13,
                                fontWeight: active
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: active ? _green : _dimText,
                              ),
                            ),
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
                  color: _card,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: _border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.show_chart_rounded, color: _green, size: 18),
                        const SizedBox(width: 8),
                        Text(
                          _intervalLabels[_intervalIndex] == 'Daily'
                              ? 'Items scanned in last 24 hours'
                              : _intervalLabels[_intervalIndex] == 'Weekly'
                                  ? 'Items scanned in last 7 days'
                                  : 'Items scanned in last 30 days',
                          style: TextStyle(
                            fontFamily: 'DM Sans',
                            fontSize: 12,
                            color: _dimText,
                          ),
                        ),
                      ],
                    ),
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
                                    Text(
                                      '${pt.count}',
                                      style: TextStyle(
                                        fontFamily: 'Sora',
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: _green,
                                      ),
                                    ),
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
                                            ? [
                                                _green.withValues(alpha: 0.9),
                                                _green.withValues(alpha: 0.4),
                                              ]
                                            : [_border, _border],
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    pt.label,
                                    style: TextStyle(
                                      fontFamily: 'DM Sans',
                                      fontSize: 10,
                                      color: _dimText,
                                    ),
                                  ),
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
                  color: _card,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: _border),
                ),
                child: Column(
                  children: [
                    if (total > 0) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: SizedBox(
                          height: 12,
                          child: Row(
                            children: [
                              if (recyclable > 0)
                                Expanded(
                                  flex: recyclable,
                                  child: Container(
                                    color: _colorFor('Recyclable'),
                                  ),
                                ),
                              if (organic > 0)
                                Expanded(
                                  flex: organic,
                                  child: Container(color: _colorFor('Organic')),
                                ),
                              if (hazardous > 0)
                                Expanded(
                                  flex: hazardous,
                                  child: Container(
                                    color: _colorFor('Hazardous'),
                                  ),
                                ),
                              if (landfill > 0)
                                Expanded(
                                  flex: landfill,
                                  child: Container(
                                    color: _colorFor('Landfill'),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                    ] else ...[
                      Container(
                        height: 12,
                        decoration: BoxDecoration(
                          color: _border,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      const SizedBox(height: 18),
                    ],
                    _buildCompositionRow(
                      'Recyclable',
                      recyclable,
                      total > 0
                          ? '${((recyclable / total) * 100).toStringAsFixed(1)}%'
                          : '0%',
                    ),
                    _buildCompositionRow(
                      'Organic',
                      organic,
                      total > 0
                          ? '${((organic / total) * 100).toStringAsFixed(1)}%'
                          : '0%',
                    ),
                    _buildCompositionRow(
                      'Hazardous',
                      hazardous,
                      total > 0
                          ? '${((hazardous / total) * 100).toStringAsFixed(1)}%'
                          : '0%',
                    ),
                    _buildCompositionRow(
                      'Landfill',
                      landfill,
                      total > 0
                          ? '${((landfill / total) * 100).toStringAsFixed(1)}%'
                          : '0%',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // Per-item frequency
              _sectionLabel('FREQUENCY ANALYSIS — ALL 10 CATEGORIES'),
              const SizedBox(height: 4),
              Text(
                'Disposal volumes per waste type for selected period',
                style: TextStyle(
                  fontFamily: 'DM Sans',
                  fontSize: 12,
                  color: _dimText,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: _card,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: _border),
                ),
                child: total == 0
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            'No data for this period.',
                            style: TextStyle(
                              fontFamily: 'DM Sans',
                              fontSize: 14,
                              color: _dimText,
                            ),
                          ),
                        ),
                      )
                    : Column(
                        children: sortedLabels.map((label) {
                          final count = freqMap[label]!;
                          final pct = total > 0
                              ? (count / total * 100).toStringAsFixed(1)
                              : '0.0';
                          final cat = _getCategoryForLabel(label);
                          final col = _colorFor(cat);
                          final frac = maxFreq > 0 ? count / maxFreq : 0.0;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 28,
                                      height: 28,
                                      decoration: BoxDecoration(
                                        color: col.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Center(
                                        child: Text(
                                          _iconFor(cat),
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _titleCase(label),
                                        style: TextStyle(
                                          fontFamily: 'DM Sans',
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: _white,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '$count  ·  $pct%',
                                      style: TextStyle(
                                        fontFamily: 'Sora',
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: col,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(5),
                                  child: LinearProgressIndicator(
                                    value: frac.clamp(0.0, 1.0),
                                    backgroundColor:
                                        _border.withValues(alpha: 0.5),
                                    valueColor:
                                        AlwaysStoppedAnimation<Color>(col),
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
                  padding:
                      const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
                  decoration: BoxDecoration(
                    color: _card,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: _border),
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.history_rounded, color: _dimText, size: 44),
                      const SizedBox(height: 12),
                      Text(
                        'No scans logged yet.',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: _dimText,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Scan an item and tap "Log (+10 pts)" to track it here.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'DM Sans',
                          fontSize: 13,
                          color: _dimText.withValues(alpha: 0.7),
                        ),
                      ),
                    ],
                  ),
                )
              else
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: allHistory.length,
                  itemBuilder: (context, i) {
                    final e = allHistory[i];
                    final cat = e['category'] as String;
                    final color = _colorFor(cat);
                    final time = e['timestamp'] as DateTime;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: _card,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: _border),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 6,
                            height: 44,
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (e['name'] as String).toUpperCase(),
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '$cat  ·  ${((e['confidence'] as double) * 100).toStringAsFixed(1)}% conf.',
                                  style: TextStyle(
                                    fontFamily: 'DM Sans',
                                    fontSize: 12,
                                    color: _dimText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '+${e['points']} pts',
                                style: TextStyle(
                                  fontFamily: 'Sora',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: color,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${time.month}/${time.day}  ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                                style: TextStyle(
                                  fontFamily: 'DM Sans',
                                  fontSize: 11,
                                  color: _dimText,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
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
  Widget _sectionLabel(String text) => Text(
        text,
        style: TextStyle(
          fontFamily: 'Sora',
          fontSize: 11.5,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.1,
          color: _dimText,
        ),
      );

  Widget _buildCompositionRow(String cat, int count, String pct) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: _colorFor(cat),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            cat,
            style: const TextStyle(
              fontFamily: 'DM Sans',
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          Text(
            '$count  ·  $pct',
            style: TextStyle(
              fontFamily: 'DM Sans',
              fontSize: 13,
              color: _dimText,
            ),
          ),
        ],
      ),
    );
  }

  Widget _statBox(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'DM Sans',
                    fontSize: 12,
                    color: _dimText,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  value,
                  style: TextStyle(
                    fontFamily: 'Sora',
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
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
      child: Stack(
        children: [
          Positioned(top: 0, left: 0, child: Container(width: s, height: t, color: c)),
          Positioned(top: 0, left: 0, child: Container(width: t, height: s, color: c)),
          Positioned(top: 0, right: 0, child: Container(width: s, height: t, color: c)),
          Positioned(top: 0, right: 0, child: Container(width: t, height: s, color: c)),
          Positioned(bottom: 0, left: 0, child: Container(width: s, height: t, color: c)),
          Positioned(bottom: 0, left: 0, child: Container(width: t, height: s, color: c)),
          Positioned(bottom: 0, right: 0, child: Container(width: s, height: t, color: c)),
          Positioned(bottom: 0, right: 0, child: Container(width: t, height: s, color: c)),
        ],
      ),
    );
  }
}

// ─── Trend graph data point ───────────────────────────────────────────────────
class _TrendPoint {
  final String label;
  final int count;
  const _TrendPoint(this.label, this.count);
}
