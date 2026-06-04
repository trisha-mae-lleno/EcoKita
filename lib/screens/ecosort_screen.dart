import 'dart:io';
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:camera/camera.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:flutter/services.dart';
import '../widgets/ecokita_logo.dart';
import '../services/database_service.dart';

class EcoSortScreen extends StatefulWidget {
  const EcoSortScreen({super.key});

  @override
  State<EcoSortScreen> createState() => _EcoSortScreenState();
}

class _EcoSortScreenState extends State<EcoSortScreen>
    with TickerProviderStateMixin {
  late TabController _tabController;

  // Analytics interval: 0=daily, 1=weekly, 2=monthly
  int _intervalIndex = 1; // default: weekly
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
  // Labels in alphabetical order — exactly how image_dataset_from_directory
  // assigns class indices from the training folders (battery=0 ... trash=9).
  // The model's Rescaling(1./127.5, offset=-1) layer is BAKED IN, so Flutter
  // must send raw [0,255] pixels and the model normalises to [-1,1] internally.
  List<String> _labels = [
    'battery', // index 0
    'biological', // index 1
    'cardboard', // index 2
    'clothes', // index 3
    'glass', // index 4
    'metal', // index 5
    'paper', // index 6
    'plastic', // index 7
    'shoes', // index 8
    'trash', // index 9
  ];

  bool _modelReady = false;

  // Classification state
  bool _isClassifying = false;
  Map<String, dynamic>? _result;

  // Match Python: image.img_to_array() returns raw [0, 255] float values.
  // The model either has preprocess_input baked in, or was trained on raw pixels.
  final String _normMode =
      '[0, 255]'; // '[0, 255]', '[-1, 1]', '[0, 1]', 'ImageNet'
  final String _channelOrder = 'RGB'; // 'RGB', 'BGR'

  // Dynamic model metadata (populated at load time, kept for debugPrint)
  String _inputTensorType = 'float32';
  String _inputTensorShape = '[1, 224, 224, 3]';

  // Dynamic Theme Colors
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
    _pulseAnim = Tween(
      begin: 0.6,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut));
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
        _inputTensorType = inputTensor.type.toString().replaceAll(
          'TfLiteType.',
          '',
        );
        _inputTensorShape = inputTensor.shape.toString();
        debugPrint(
          'Model loaded — type: $_inputTensorType  shape: $_inputTensorShape',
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
        if (mounted) {
          setState(() => _cameraError = 'No cameras found on this device.');
        }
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

  Future<void> _captureAndClassify() async {
    if (!_cameraReady || !_modelReady || _isClassifying) return;
    HapticFeedback.lightImpact();
    setState(() {
      _isClassifying = true;
      _result = null;
    });
    try {
      // Python equivalent:
      //   img = image.load_img(img_path, target_size=(224, 224))
      await Future.delayed(const Duration(milliseconds: 500));
      final xfile = await _cameraController!.takePicture();
      final bytes = await File(xfile.path).readAsBytes();
      final rawImage = img.decodeImage(bytes);
      if (rawImage == null) throw Exception('Could not decode image');
      final resized = img.copyResize(rawImage, width: 224, height: 224);

      // Python equivalent:
      //   img_array = image.img_to_array(img)          → float32 [0..255]
      //   img_array = np.expand_dims(img_array, axis=0) → shape [1, 224, 224, 3]
      var input = List.generate(
        1,
        (_) => List.generate(
          224,
          (y) => List.generate(224, (x) {
            final p = resized.getPixel(x, y);
            final r = _channelOrder == 'RGB' ? p.r.toDouble() : p.b.toDouble();
            final g = p.g.toDouble();
            final b = _channelOrder == 'RGB' ? p.b.toDouble() : p.r.toDouble();
            switch (_normMode) {
              case '[0, 1]':
                return [r / 255.0, g / 255.0, b / 255.0];
              case '[-1, 1]':
                return [
                  (r / 127.5) - 1.0,
                  (g / 127.5) - 1.0,
                  (b / 127.5) - 1.0,
                ];
              case 'ImageNet':
                return [
                  ((r / 255.0) - 0.485) / 0.229,
                  ((g / 255.0) - 0.456) / 0.224,
                  ((b / 255.0) - 0.406) / 0.225,
                ];
              case '[0, 255]':
              default:
                // Exact match to Python's image.img_to_array() — raw pixel floats
                return [r, g, b];
            }
          }),
        ),
      );

      // Python equivalent:
      //   predictions = model.predict(img_array, verbose=0)[0]
      final outputTensor = _interpreter!.getOutputTensors()[0];
      final numClasses = outputTensor.shape.last;
      final output = [List<double>.filled(numClasses, 0.0)];
      _interpreter!.run(input, output);
      final predictions =
          output[0]; // shape: [numClasses] — same as predictions[0] in Python

      // Python equivalent:
      //   top_3_indices = np.argsort(predictions)[::-1][:3]
      final indices = List.generate(predictions.length, (i) => i);
      indices.sort(
        (a, b) => predictions[b].compareTo(predictions[a]),
      ); // descending
      final top3Indices = indices.take(3).toList();

      // Python equivalent:
      //   category = class_names[idx].upper()
      //   confidence = predictions[idx] * 100
      final topPredictions = top3Indices.map((idx) {
        return {
          'label': idx < _labels.length ? _labels[idx] : 'Unknown-$idx',
          'confidence': predictions[idx],
        };
      }).toList();

      // Debug log — mirrors the Python print loop
      debugPrint('\n=============================================');
      for (int rank = 0; rank < topPredictions.length; rank++) {
        final p = topPredictions[rank];
        debugPrint(
          ' ${rank + 1}. ${(p['label'] as String).toUpperCase().padRight(15)} -> '
          '${((p['confidence'] as double) * 100).toStringAsFixed(2)}%',
        );
      }
      debugPrint('=============================================');

      // All class scores for the on-screen debug panel
      final allScores = List.generate(
        predictions.length,
        (i) => {
          'index': i,
          'label': i < _labels.length ? _labels[i] : 'idx$i',
          'score': predictions[i],
        },
      );

      final bestLabel = topPredictions[0]['label'] as String;
      final bestConf = topPredictions[0]['confidence'] as double;
      final category = _getCategoryForLabel(bestLabel);

      HapticFeedback.mediumImpact();
      if (mounted) {
        setState(() {
          _isClassifying = false;
          _result = {
            'label': bestLabel,
            'category': category,
            'confidence': bestConf,
            'top3': topPredictions,
            'guide': _guideFor(category),
            'icon': _iconFor(category),
            'allScores': allScores,
          };
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isClassifying = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Classification failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _logResult() async {
    if (_result == null) return;
    HapticFeedback.selectionClick();

    final label = _result!['label'] ?? 'Scanned Item';
    final category = _result!['category'];
    final confidence = _result!['confidence'];

    try {
      // Send to central DatabaseService
      await DatabaseService.instance.logScan(
        name: label,
        category: category,
        confidence: confidence,
      );

      setState(() {
        _result = null;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  'Logged!  +10 EcoPoints',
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
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Database Save Failed: ${e.toString().replaceAll('PostgrestException: ', '')}'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            duration: const Duration(seconds: 5),
          ),
        );
      }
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

  // ── Build ──────────────────────────────────────────────────────────────────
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
                      color: _green.withOpacity(0.15),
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: _green.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: _green.withOpacity(0.25)),
                ),
                child: Row(
                  children: [
                    Icon(PhosphorIconsRegular.cpu, color: _green, size: 14),
                    const SizedBox(width: 6),
                    Text(
                      'MobileNetV2',
                      style: TextStyle(
                        fontFamily: 'DM Sans',
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: _green,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Tab bar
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
                color: _green.withOpacity(0.18),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _green.withOpacity(0.4)),
              ),
              labelColor: _green,
              unselectedLabelColor: _dimText,
              labelStyle: const TextStyle(
                fontFamily: 'Sora',
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
              unselectedLabelStyle: const TextStyle(
                fontFamily: 'Sora',
                fontSize: 14,
              ),
              indicatorSize: TabBarIndicatorSize.tab,
              dividerColor: Colors.transparent,
              tabs: const [
                Tab(text: 'Scanner'),
                Tab(text: 'Analytics'),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }

  // ── Scanner Tab ────────────────────────────────────────────────────────────
  Widget _buildViewfinderTab() {
    final theme = Theme.of(context);

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Column(
        children: [
          // Camera viewfinder has a fixed responsive height (45% of viewport)
          Container(
            height: MediaQuery.of(context).size.height * 0.55,
            margin: const EdgeInsets.symmetric(horizontal: 16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Camera / status
                  if (_cameraError != null)
                    _buildViewfinderMessage(
                      '⚠️',
                      _cameraError!,
                      const Color(0xFFFF6B6B),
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

                  // Corner brackets
                  Positioned.fill(child: _ViewfinderCorners()),

                  // Classifying overlay
                  if (_isClassifying)
                    Container(
                      color: Colors.black.withOpacity(0.6),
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
                                      width: 32,
                                      height: 32,
                                      child: CircularProgressIndicator(
                                        color: _green,
                                        strokeWidth: 3,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            Text(
                              'Analysing Refuse…',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // Result chip overlay at bottom of viewfinder
                  if (_result != null && !_isClassifying)
                    Positioned(
                      bottom: 16,
                      left: 16,
                      right: 16,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.85),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: _colorFor(
                              _result!['category'],
                            ).withOpacity(0.6),
                            width: 1.5,
                          ),
                        ),
                        child: Row(
                          children: [
                            Text(
                              _result!['icon'],
                              style: const TextStyle(fontSize: 22),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                '${(_result!['label'] as String).toUpperCase()}  •  ${(_result!['confidence'] * 100).toStringAsFixed(1)}%',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: _colorFor(_result!['category']),
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: _colorFor(
                                  _result!['category'],
                                ).withOpacity(0.2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                _result!['category'],
                                style: TextStyle(
                                  fontFamily: 'DM Sans',
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: _colorFor(_result!['category']),
                                ),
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

          // Bottom action area — thumb-friendly
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              children: [
                // Scan button
                GestureDetector(
                  onTap: (_cameraReady && _modelReady && !_isClassifying)
                      ? _captureAndClassify
                      : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    decoration: BoxDecoration(
                      gradient: (_cameraReady && _modelReady && !_isClassifying)
                          ? const LinearGradient(
                              colors: [Color(0xFF52C77A), Color(0xFF3EA862)],
                            )
                          : null,
                      color: (_cameraReady && _modelReady && !_isClassifying)
                          ? null
                          : _surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: _border),
                      boxShadow:
                          (_cameraReady && _modelReady && !_isClassifying)
                          ? [
                              BoxShadow(
                                color: _green.withOpacity(0.35),
                                blurRadius: 20,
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
                          size: 22,
                          color:
                              (_cameraReady && _modelReady && !_isClassifying)
                              ? Colors.white
                              : _dimText,
                        ),
                        const SizedBox(width: 12),
                        Text(
                          _isClassifying
                              ? 'Classifying…'
                              : (!_modelReady
                                    ? 'Loading model…'
                                    : (!_cameraReady
                                          ? 'Starting camera…'
                                          : 'Scan Waste Item')),
                          style: TextStyle(
                            fontFamily: 'Sora',
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color:
                                (_cameraReady && _modelReady && !_isClassifying)
                                ? Colors.white
                                : _dimText,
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
                  const SizedBox(height: 12),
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
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'DM Sans',
                  fontSize: 14,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Result Card ────────────────────────────────────────────────────────────
  Widget _buildResultCard(ThemeData theme) {
    final cat = _result!['category'] as String;
    final color = _colorFor(cat);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color.withOpacity(0.35), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(_result!['icon'], style: const TextStyle(fontSize: 26)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (_result!['label'] as String).toUpperCase(),
                      style: TextStyle(
                        fontFamily: 'Sora',
                        fontSize: 18,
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${(_result!['confidence'] * 100).toStringAsFixed(1)}%',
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
          const SizedBox(height: 14),
          // Guide
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withOpacity(0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(PhosphorIconsRegular.info, color: color, size: 16),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _result!['guide'],
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Top 3 predictions
          if (_result!['top3'] != null) ...[
            Text(
              'TOP 3 PREDICTIONS',
              style: TextStyle(
                fontFamily: 'Sora',
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
                color: _dimText,
              ),
            ),
            const SizedBox(height: 12),
            ...(_result!['top3'] as List<dynamic>).map((pred) {
              final pLabel = pred['label'] as String;
              final pConf = pred['confidence'] as double;
              final pCat = _getCategoryForLabel(pLabel);
              final pColor = _colorFor(pCat);
              return Padding(
                padding: const EdgeInsets.only(bottom: 10.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          pLabel,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${(pConf * 100).toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontFamily: 'Sora',
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: pColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: pConf.clamp(0.0, 1.0),
                        backgroundColor: _border,
                        valueColor: AlwaysStoppedAnimation<Color>(pColor),
                        minHeight: 6,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
          const SizedBox(height: 10),
          // Log and Reset Actions
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    setState(() {
                      _result = null;
                    });
                  },
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text(
                    'Scan Again',
                    style: TextStyle(
                      fontFamily: 'Sora',
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: color,
                    side: BorderSide(color: color.withOpacity(0.5), width: 1.5),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _logResult,
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: const Text(
                    'Log to Stats',
                    style: TextStyle(
                      fontFamily: 'Sora',
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: color,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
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

  // ── All-Class Scores Card ──────────────────────────────────────────────────
  Widget _buildAllScoresCard(ThemeData theme) {
    if (_result?['allScores'] == null) return const SizedBox.shrink();
    final allScores = _result!['allScores'] as List<dynamic>;
    return Container(
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _border),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
          childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          leading: Icon(Icons.bar_chart_rounded, color: _dimText, size: 22),
          title: Text(
            'All Class Scores',
            style: TextStyle(
              fontFamily: 'Sora',
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: _white,
            ),
          ),
          subtitle: Text(
            "Tap to see every category's confidence",
            style: TextStyle(
              fontFamily: 'DM Sans',
              fontSize: 12,
              color: _dimText,
            ),
          ),
          iconColor: _dimText,
          collapsedIconColor: _dimText,
          children: [
            Divider(height: 1, color: _border),
            const SizedBox(height: 12),
            ...allScores.map((entry) {
              final idx = entry['index'] as int;
              final lbl = entry['label'] as String;
              final sc = entry['score'] as double;
              final cat = _getCategoryForLabel(lbl);
              final col = _colorFor(cat);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(
                        '$idx',
                        style: TextStyle(
                          fontFamily: 'DM Sans',
                          fontSize: 12,
                          color: _dimText,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        lbl,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 4,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: sc.clamp(0.0, 1.0),
                          backgroundColor: _border,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            sc > 0.4 ? col : _dimText.withOpacity(0.4),
                          ),
                          minHeight: 6,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 48,
                      child: Text(
                        '${(sc * 100).toStringAsFixed(1)}%',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontFamily: 'Sora',
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: sc > 0.4 ? col : _dimText,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  // ── Analytics Tab ──────────────────────────────────────────────────────────

  /// Filter scan history to only include entries within the selected interval.
  List<Map<String, dynamic>> _filteredHistory(List<Map<String, dynamic>> all) {
    final now = DateTime.now();
    return all.where((e) {
      final ts = e['timestamp'] as DateTime;
      switch (_intervalIndex) {
        case 0: // Daily — last 24 h
          return ts.isAfter(now.subtract(const Duration(hours: 24)));
        case 1: // Weekly — last 7 days
          return ts.isAfter(now.subtract(const Duration(days: 7)));
        case 2: // Monthly — last 30 days
          return ts.isAfter(now.subtract(const Duration(days: 30)));
        default:
          return true;
      }
    }).toList();
  }

  /// Build bucket labels and counts for the trend graph.
  List<_TrendPoint> _buildTrendPoints(List<Map<String, dynamic>> filtered) {
    final now = DateTime.now();
    switch (_intervalIndex) {
      case 0: // Daily: 8 buckets of 3 hours each
        final buckets = List.generate(8, (i) {
          final start = now.subtract(Duration(hours: (7 - i) * 3 + 3));
          final end = now.subtract(Duration(hours: (7 - i) * 3));
          final label = '${start.hour.toString().padLeft(2, '0')}h';
          final count = filtered
              .where(
                (e) =>
                    (e['timestamp'] as DateTime).isAfter(start) &&
                    (e['timestamp'] as DateTime).isBefore(end),
              )
              .length;
          return _TrendPoint(label, count);
        });
        return buckets;

      case 1: // Weekly: 7 buckets, one per day
        return List.generate(7, (i) {
          final day = now.subtract(Duration(days: 6 - i));
          final label = _shortDay(day.weekday);
          final count = filtered.where((e) {
            final ts = e['timestamp'] as DateTime;
            return ts.year == day.year &&
                ts.month == day.month &&
                ts.day == day.day;
          }).length;
          return _TrendPoint(label, count);
        });

      case 2: // Monthly: ~4 weekly buckets
        return List.generate(4, (i) {
          final start = now.subtract(Duration(days: (3 - i) * 7 + 7));
          final end = now.subtract(Duration(days: (3 - i) * 7));
          final label = 'W${i + 1}';
          final count = filtered
              .where(
                (e) =>
                    (e['timestamp'] as DateTime).isAfter(start) &&
                    (e['timestamp'] as DateTime).isBefore(end),
              )
              .length;
          return _TrendPoint(label, count);
        });

      default:
        return [];
    }
  }

  String _shortDay(int weekday) {
    const d = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return d[(weekday - 1).clamp(0, 6)];
  }

  /// Frequency map: label -> count, for filtered history.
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

  Widget _buildAnalyticsTab() {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: DatabaseService.instance,
      builder: (context, _) {
        final db = DatabaseService.instance;
        final allHistory = db.scanHistory;
        final filtered = _filteredHistory(allHistory);
        final total = filtered.length;

        // ── Category breakdown ──────────────────────────────────────────────
        int recyclable = 0, organic = 0, hazardous = 0, landfill = 0;
        for (final item in filtered) {
          final cat = item['category'] as String;
          if (cat == 'Recyclable')
            recyclable++;
          else if (cat == 'Organic')
            organic++;
          else if (cat == 'Hazardous')
            hazardous++;
          else if (cat == 'Landfill')
            landfill++;
        }

        // ── Per-label frequency ─────────────────────────────────────────────
        final freqMap = _labelFrequency(filtered);
        final sortedLabels = freqMap.keys.toList()
          ..sort((a, b) => freqMap[b]!.compareTo(freqMap[a]!));
        final maxFreq = freqMap.values.fold(0, (m, v) => v > m ? v : m);

        // ── Trend points ────────────────────────────────────────────────────
        final trendPoints = _buildTrendPoints(allHistory);
        final maxTrend = trendPoints.fold(
          0,
          (m, p) => p.count > m ? p.count : m,
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Stat boxes ────────────────────────────────────────────────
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

              // ── Interval selector ─────────────────────────────────────────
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
                                ? _green.withOpacity(0.18)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: active
                                ? Border.all(
                                    color: _green.withOpacity(0.4),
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

              // ── Trend Graph ───────────────────────────────────────────────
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
                    // Bar chart
                    SizedBox(
                      height: 120,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: trendPoints.map((pt) {
                          final frac = maxTrend > 0 ? pt.count / maxTrend : 0.0;
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                              ),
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
                                                _green.withOpacity(0.9),
                                                _green.withOpacity(0.4),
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

              // ── Category Composition ──────────────────────────────────────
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

              // ── Per-item Frequency Analysis ────────────────────────────────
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
                                    // Emoji tag
                                    Container(
                                      width: 28,
                                      height: 28,
                                      decoration: BoxDecoration(
                                        color: col.withOpacity(0.12),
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
                                        label[0].toUpperCase() +
                                            label.substring(1),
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
                                    backgroundColor: _border.withOpacity(0.5),
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      col,
                                    ),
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

              // ── Scan History ───────────────────────────────────────────────
              _sectionLabel('SCAN HISTORY'),
              const SizedBox(height: 12),

              if (allHistory.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    vertical: 48,
                    horizontal: 16,
                  ),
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
                        'Scan an item and tap "Log to Stats" to track it here.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'DM Sans',
                          fontSize: 13,
                          color: _dimText.withOpacity(0.7),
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

  Widget _sectionLabel(String text) => Text(
    text,
    style: TextStyle(
      fontFamily: 'Sora',
      fontSize: 12,
      fontWeight: FontWeight.bold,
      letterSpacing: 1.2,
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
              color: color.withOpacity(0.15),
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
          Positioned(
            top: 0,
            left: 0,
            child: Container(width: s, height: t, color: c),
          ),
          Positioned(
            top: 0,
            left: 0,
            child: Container(width: t, height: s, color: c),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: Container(width: s, height: t, color: c),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: Container(width: t, height: s, color: c),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            child: Container(width: s, height: t, color: c),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            child: Container(width: t, height: s, color: c),
          ),
          Positioned(
            bottom: 0,
            right: 0,
            child: Container(width: s, height: t, color: c),
          ),
          Positioned(
            bottom: 0,
            right: 0,
            child: Container(width: t, height: s, color: c),
          ),
        ],
      ),
    );
  }
}

// ─── Trend Graph data point ────────────────────────────────────────────────────
class _TrendPoint {
  final String label;
  final int count;
  const _TrendPoint(this.label, this.count);
}
