import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';
import 'ecosort_worker_types.dart';
import 'ecosort_xai_engine.dart';
import 'tflite_gradcam_patcher.dart';

/// Persistent background isolate worker for EcoSort.
///
/// Keeps a single TFLite `Interpreter` alive for the app lifetime (preventing
/// native memory leaks across tab switches), runs JPEG decoding, cropping,
/// resizing, multi-threaded inference, Grad-CAM, and Local LIME off the UI
/// isolate so Android never freezes or hits ANR.
class EcoSortWorker {
  static final EcoSortWorker instance = EcoSortWorker._();
  EcoSortWorker._();

  Future<EcoSortInitResult>? _initFuture;
  EcoSortInitResult? _initResult;
  SendPort? _cmdPort;
  ReceivePort? _mainPort;
  Isolate? _isolate;

  int _requestId = 0;
  final Map<int, Completer<dynamic>> _pendingRequests = {};
  final Map<int, StreamController<EcoSortLimeUpdate>> _limeStreams = {};

  bool get isReady => _initResult != null;
  List<String> get labels => _initResult?.labels ?? const [];
  bool get hasGradCam => _initResult?.hasGradCam ?? false;

  Future<EcoSortInitResult> ensureInitialized() {
    if (_initResult != null) return Future.value(_initResult!);
    return _initFuture ??= _initializeInternal();
  }

  Future<EcoSortInitResult> _initializeInternal() async {
    try {
      final labelRaw = await rootBundle.loadString('assets/model/labels.txt');
      final labels = labelRaw
          .split(RegExp(r'\r?\n'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);

      Uint8List? explicitDualBytes;
      GradCamWeights? explicitWeights;

      // Support optional pre-exported dual-output assets if ever bundled
      try {
        final weightsStr =
            await rootBundle.loadString('assets/model/class_weights.json');
        explicitWeights = GradCamWeights.fromJson(
          jsonDecode(weightsStr) as Map<String, dynamic>,
        );
        final dualData = await rootBundle.load('assets/model/ecosort_xai.tflite');
        explicitDualBytes = dualData.buffer.asUint8List(
          dualData.offsetInBytes,
          dualData.lengthInBytes,
        );
      } catch (_) {
        // Expected when only standard ecosort_model.tflite is bundled
      }

      Uint8List modelBytes;
      if (explicitDualBytes != null && explicitWeights != null) {
        modelBytes = explicitDualBytes;
      } else {
        final stdData = await rootBundle.load('assets/model/ecosort_model.tflite');
        modelBytes = stdData.buffer.asUint8List(
          stdData.offsetInBytes,
          stdData.lengthInBytes,
        );
      }

      final mainPort = ReceivePort();
      _mainPort = mainPort;
      final readyCompleter = Completer<EcoSortInitResult>();

      mainPort.listen((dynamic message) {
        if (message is! Map) return;
        final type = message['type'] as String?;
        switch (type) {
          case 'ready':
            _cmdPort = message['cmdPort'] as SendPort;
            final result = EcoSortInitResult(
              labels: List<String>.from(message['labels'] as List),
              hasGradCam: message['hasGradCam'] as bool,
            );
            _initResult = result;
            if (!readyCompleter.isCompleted) readyCompleter.complete(result);
            break;

          case 'initError':
            if (!readyCompleter.isCompleted) {
              readyCompleter.completeError(
                Exception(message['error']?.toString() ?? 'Worker init failed'),
              );
            }
            break;

          case 'classifyDone':
            final reqId = message['reqId'] as int;
            final completer = _pendingRequests.remove(reqId);
            if (completer != null && !completer.isCompleted) {
              final frozenTtd = message['frozenFrame'] as TransferableTypedData;
              completer.complete(
                EcoSortClassifyResult(
                  scanToken: message['scanToken'] as int,
                  frozenFrameBytes: frozenTtd.materialize().asUint8List(),
                  predictions: List<double>.from(message['predictions'] as List),
                  gradCam: message['gradCam'] as GradCamResult?,
                  hasGradCam: message['hasGradCam'] as bool,
                ),
              );
            }
            break;

          case 'requestError':
            final reqId = message['reqId'] as int;
            final completer = _pendingRequests.remove(reqId);
            if (completer != null && !completer.isCompleted) {
              completer.completeError(
                Exception(message['error']?.toString() ?? 'Worker error'),
              );
            }
            break;

          case 'limeProgress':
            final scanToken = message['scanToken'] as int;
            final ctrl = _limeStreams[scanToken];
            if (ctrl != null && !ctrl.isClosed) {
              ctrl.add(
                EcoSortLimeUpdate(
                  scanToken: scanToken,
                  progress: (message['progress'] as num).toDouble(),
                  statusText: message['statusText'] as String? ?? '',
                ),
              );
            }
            break;

          case 'limeDone':
            final scanToken = message['scanToken'] as int;
            final ctrl = _limeStreams.remove(scanToken);
            if (ctrl != null && !ctrl.isClosed) {
              ctrl.add(
                EcoSortLimeUpdate(
                  scanToken: scanToken,
                  progress: 1.0,
                  statusText: '',
                  explanation: message['explanation'] as LimeExplanation?,
                  isDone: true,
                ),
              );
              ctrl.close();
            }
            break;

          case 'limeError':
            final scanToken = message['scanToken'] as int;
            final ctrl = _limeStreams.remove(scanToken);
            if (ctrl != null && !ctrl.isClosed) {
              ctrl.add(
                EcoSortLimeUpdate(
                  scanToken: scanToken,
                  progress: 0.0,
                  statusText: '',
                  isDone: true,
                  error: message['error']?.toString(),
                ),
              );
              ctrl.close();
            }
            break;

          case 'classXaiDone':
            final reqId = message['reqId'] as int;
            final completer = _pendingRequests.remove(reqId);
            if (completer != null && !completer.isCompleted) {
              completer.complete(
                EcoSortClassXaiResult(
                  scanToken: message['scanToken'] as int,
                  classIdx: message['classIdx'] as int,
                  lime: message['lime'] as LimeExplanation?,
                  gradCam: message['gradCam'] as GradCamResult?,
                ),
              );
            }
            break;
        }
      });

      _isolate = await Isolate.spawn(
        _workerMain,
        {
          'replyPort': mainPort.sendPort,
          'modelBytes': TransferableTypedData.fromList([modelBytes]),
          'labels': labels,
          'explicitWeights': explicitWeights,
        },
        debugName: 'EcoSortInferenceWorker',
      );

      return await readyCompleter.future;
    } catch (e) {
      _initFuture = null;
      _initResult = null;
      _mainPort?.close();
      _mainPort = null;
      _isolate?.kill(priority: Isolate.immediate);
      _isolate = null;
      rethrow;
    }
  }

  /// Decodes, crops, classifies, and computes real Grad-CAM for a captured
  /// camera image on the background isolate.
  Future<EcoSortClassifyResult> classifyCapturedImage(
    Uint8List rawImageBytes, {
    required int scanToken,
  }) async {
    await ensureInitialized();
    final reqId = ++_requestId;
    final completer = Completer<EcoSortClassifyResult>();
    _pendingRequests[reqId] = completer;

    _cmdPort!.send({
      'cmd': 'classify',
      'reqId': reqId,
      'scanToken': scanToken,
      'rawBytes': TransferableTypedData.fromList([rawImageBytes]),
    });

    return completer.future;
  }

  /// Runs Local LIME superpixel perturbations on the background isolate and
  /// streams progress + the fitted explanation without blocking the UI thread.
  Stream<EcoSortLimeUpdate> runLocalLime({
    required int scanToken,
    required int initialClassIdx,
    int numSamples = 36,
  }) {
    final old = _limeStreams.remove(scanToken);
    old?.close();

    final controller = StreamController<EcoSortLimeUpdate>();
    _limeStreams[scanToken] = controller;

    if (_cmdPort == null) {
      controller.add(
        EcoSortLimeUpdate(
          scanToken: scanToken,
          progress: 0.0,
          statusText: '',
          isDone: true,
          error: 'Worker not initialized',
        ),
      );
      controller.close();
      return controller.stream;
    }

    _cmdPort!.send({
      'cmd': 'lime',
      'scanToken': scanToken,
      'classIdx': initialClassIdx,
      'numSamples': numSamples,
    });

    return controller.stream;
  }

  /// Computes Grad-CAM and/or LIME for any of the 10 classes using cached
  /// activations & perturbation samples from the current scan.
  Future<EcoSortClassXaiResult> explainClass({
    required int scanToken,
    required int classIdx,
  }) async {
    await ensureInitialized();
    final reqId = ++_requestId;
    final completer = Completer<EcoSortClassXaiResult>();
    _pendingRequests[reqId] = completer;

    _cmdPort!.send({
      'cmd': 'explainClass',
      'reqId': reqId,
      'scanToken': scanToken,
      'classIdx': classIdx,
    });

    return completer.future;
  }

  /// Cancels any in-progress LIME perturbation loop for older scan tokens.
  void cancelScan(int newScanToken) {
    for (final entry in _limeStreams.entries.toList()) {
      if (entry.key < newScanToken) {
        entry.value.close();
        _limeStreams.remove(entry.key);
      }
    }
    _cmdPort?.send({
      'cmd': 'cancel',
      'scanToken': newScanToken,
    });
  }

  /// Best-effort cleanup for temporary camera capture files.
  Future<void> deleteTempFile(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }
}

// =============================================================================
//  Background Isolate Entrypoint
// =============================================================================

void _workerMain(Map<String, dynamic> initArgs) {
  final replyPort = initArgs['replyPort'] as SendPort;
  final cmdPort = ReceivePort();

  try {
    final rawModelBytes =
        (initArgs['modelBytes'] as TransferableTypedData).materialize().asUint8List();
    final labels = List<String>.from(initArgs['labels'] as List);
    GradCamWeights? gradCamWeights = initArgs['explicitWeights'] as GradCamWeights?;

    Interpreter? interpreter;
    bool hasGradCam = false;

    InterpreterOptions? makeOptions() {
      try {
        return InterpreterOptions()..threads = 4;
      } catch (_) {
        return null;
      }
    }

    // 1. Try dual-output Grad-CAM model (either pre-exported or patched in memory)
    if (gradCamWeights != null) {
      try {
        final opts = makeOptions();
        final candidate = Interpreter.fromBuffer(rawModelBytes, options: opts);
        if (candidate.getOutputTensors().length >= 2 &&
            candidate.getOutputTensor(1).shape.length == 4) {
          interpreter = candidate;
          hasGradCam = true;
        } else {
          candidate.close();
        }
      } catch (e) {
        debugPrint('Dual-output load failed, falling back: $e');
      }
    }

    if (interpreter == null) {
      final patched = TfliteGradCamPatcher.extractAndPatch(
        rawModelBytes,
        labels: labels,
      );
      if (patched != null) {
        try {
          final opts = makeOptions();
          final candidate = Interpreter.fromBuffer(
            patched.dualOutputModelBytes,
            options: opts,
          );
          if (candidate.getOutputTensors().length >= 2 &&
              candidate.getOutputTensor(1).shape.length == 4) {
            interpreter = candidate;
            gradCamWeights = patched.classWeights;
            hasGradCam = true;
            debugPrint(
              'EcoSort Grad-CAM active via in-memory dual-output patch '
              '(fmap=${candidate.getOutputTensor(1).shape})',
            );
          } else {
            candidate.close();
          }
        } catch (e) {
          debugPrint('In-memory Grad-CAM patch fallback to single output: $e');
        }
      }
    }

    // 2. Fallback to standard single-output model if dual-output failed
    if (interpreter == null) {
      final opts = makeOptions();
      interpreter = Interpreter.fromBuffer(rawModelBytes, options: opts);
      hasGradCam = false;
    }

    final inputTensor = interpreter.getInputTensor(0);
    final predTensor = interpreter.getOutputTensor(0);
    final numClasses = predTensor.shape.last;
    final inputIsFloat32 = inputTensor.type == TensorType.float32;

    Tensor? fmapTensor;
    int fmapH = 0, fmapW = 0, fmapC = 0;
    if (hasGradCam && interpreter.getOutputTensors().length >= 2) {
      fmapTensor = interpreter.getOutputTensor(1);
      final shape = fmapTensor.shape;
      if (shape.length == 4) {
        fmapH = shape[1];
        fmapW = shape[2];
        fmapC = shape[3];
      } else {
        hasGradCam = false;
        fmapTensor = null;
      }
    }

    // State cached for the most recent scan
    int activeScanToken = 0;
    img.Image? lastResized224;
    Float32List? lastBaseF32;
    Uint8List? lastBaseU8;
    List<double>? lastPredictions;
    Float32List? lastConvFlat;
    SuperpixelSegmentation? lastSeg;
    List<List<double>>? lastMasks;
    List<List<double>>? lastSamplePreds;

    List<double> readPredictions() {
      final bytes = predTensor.data;
      final bd = ByteData.sublistView(bytes);
      return List<double>.generate(
        numClasses,
        (i) => bd.getFloat32(i * 4, Endian.host),
        growable: false,
      );
    }

    Float32List? readFeatureMap() {
      if (!hasGradCam || fmapTensor == null) return null;
      final bytes = fmapTensor.data;
      final count = fmapH * fmapW * fmapC;
      if (bytes.length < count * 4) return null;
      final bd = ByteData.sublistView(bytes);
      final out = Float32List(count);
      for (int i = 0; i < count; i++) {
        out[i] = bd.getFloat32(i * 4, Endian.host);
      }
      return out;
    }

    // Reusable buffers for LIME perturbations (avoid GC churn)
    final workF32 = Float32List(224 * 224 * 3);
    final workF32Bytes = workF32.buffer.asUint8List();
    final workU8 = Uint8List(224 * 224 * 3);

    replyPort.send({
      'type': 'ready',
      'cmdPort': cmdPort.sendPort,
      'labels': labels,
      'hasGradCam': hasGradCam,
    });

    cmdPort.listen((dynamic rawMsg) async {
      if (rawMsg is! Map) return;
      final cmd = rawMsg['cmd'] as String?;

      if (cmd == 'cancel') {
        final tok = rawMsg['scanToken'] as int? ?? 0;
        if (tok > activeScanToken) activeScanToken = tok;
        return;
      }

      if (cmd == 'classify') {
        final reqId = rawMsg['reqId'] as int;
        final scanToken = rawMsg['scanToken'] as int;
        activeScanToken = scanToken;

        try {
          final bytes = (rawMsg['rawBytes'] as TransferableTypedData)
              .materialize()
              .asUint8List();
          final decoded = img.decodeImage(bytes);
          if (decoded == null) {
            throw Exception('Could not decode captured photo.');
          }

          // Bake EXIF rotation so crop, display photo, LIME, and Grad-CAM align 1:1
          final rawImage = img.bakeOrientation(decoded);

          // 70% central square matching the scanner viewfinder brackets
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

          // Compact sharp 448×448 display JPEG (saves RAM & renders fast across 4 cards)
          final displayImg = cropped.width > 448
              ? img.copyResize(cropped, width: 448, height: 448)
              : cropped;
          final frozenBytes = Uint8List.fromList(
            img.encodeJpg(displayImg, quality: 88),
          );

          final resized = img.copyResize(cropped, width: 224, height: 224);

          if (inputIsFloat32) {
            final baseF32 = Float32List(224 * 224 * 3);
            int pIdx = 0;
            for (int y = 0; y < 224; y++) {
              for (int x = 0; x < 224; x++) {
                final p = resized.getPixel(x, y);
                baseF32[pIdx++] = p.r.toDouble();
                baseF32[pIdx++] = p.g.toDouble();
                baseF32[pIdx++] = p.b.toDouble();
              }
            }
            inputTensor.data = baseF32.buffer.asUint8List();
            lastBaseF32 = baseF32;
            lastBaseU8 = null;
          } else {
            final baseU8 = Uint8List(224 * 224 * 3);
            int pIdx = 0;
            for (int y = 0; y < 224; y++) {
              for (int x = 0; x < 224; x++) {
                final p = resized.getPixel(x, y);
                baseU8[pIdx++] = p.r.toInt();
                baseU8[pIdx++] = p.g.toInt();
                baseU8[pIdx++] = p.b.toInt();
              }
            }
            inputTensor.data = baseU8;
            lastBaseU8 = baseU8;
            lastBaseF32 = null;
          }

          interpreter!.invoke();

          final predictions = readPredictions();
          final convFlat = readFeatureMap();

          int bestIdx = 0;
          double bestScore = -1.0;
          for (int i = 0; i < predictions.length; i++) {
            if (predictions[i] > bestScore) {
              bestScore = predictions[i];
              bestIdx = i;
            }
          }

          GradCamResult? gradCam;
          if (hasGradCam && convFlat != null && gradCamWeights != null) {
            gradCam = EcoSortXaiEngine.computeGradCamFlat(
              classIdx: bestIdx,
              convFeaturesFlat: convFlat,
              gridH: fmapH,
              gridW: fmapW,
              channels: fmapC,
              classWeights: gradCamWeights,
            );
          }

          // Cache for subsequent LIME + instant class switching
          lastResized224 = resized;
          lastPredictions = predictions;
          lastConvFlat = convFlat;
          lastSeg = null;
          lastMasks = null;
          lastSamplePreds = null;

          replyPort.send({
            'type': 'classifyDone',
            'reqId': reqId,
            'scanToken': scanToken,
            'frozenFrame': TransferableTypedData.fromList([frozenBytes]),
            'predictions': predictions,
            'gradCam': gradCam,
            'hasGradCam': hasGradCam && gradCam != null,
          });
        } catch (e) {
          replyPort.send({
            'type': 'requestError',
            'reqId': reqId,
            'error': e.toString(),
          });
        }
        return;
      }

      if (cmd == 'lime') {
        final scanToken = rawMsg['scanToken'] as int;
        final classIdx = rawMsg['classIdx'] as int;
        final numSamples = rawMsg['numSamples'] as int? ?? 36;

        if (scanToken != activeScanToken ||
            lastResized224 == null ||
            lastPredictions == null) {
          return;
        }

        try {
          replyPort.send({
            'type': 'limeProgress',
            'scanToken': scanToken,
            'progress': 0.05,
            'statusText': 'Segmenting photo…',
          });
          await Future.delayed(Duration.zero);
          if (scanToken != activeScanToken) return;

          final seg = EcoSortXaiEngine.segmentSuperpixels(
            lastResized224!,
            gridDim: 4,
          );
          final masks = EcoSortXaiEngine.generatePerturbationMasks(
            seg.count,
            numSamples: numSamples,
            seed: 42,
          );

          final samplePreds = <List<double>>[lastPredictions!];
          final spLabels = seg.labels;
          final fillR = seg.meanRgb[0];
          final fillG = seg.meanRgb[1];
          final fillB = seg.meanRgb[2];
          final fillRu8 = fillR.round().clamp(0, 255);
          final fillGu8 = fillG.round().clamp(0, 255);
          final fillBu8 = fillB.round().clamp(0, 255);

          for (int s = 1; s < masks.length; s++) {
            if (scanToken != activeScanToken) return;
            final mask = masks[s];

            if (inputIsFloat32 && lastBaseF32 != null) {
              final base = lastBaseF32!;
              for (int px = 0; px < 50176; px++) {
                final o = px * 3;
                if (mask[spLabels[px]] > 0.5) {
                  workF32[o] = base[o];
                  workF32[o + 1] = base[o + 1];
                  workF32[o + 2] = base[o + 2];
                } else {
                  workF32[o] = fillR;
                  workF32[o + 1] = fillG;
                  workF32[o + 2] = fillB;
                }
              }
              inputTensor.data = workF32Bytes;
            } else if (lastBaseU8 != null) {
              final base = lastBaseU8!;
              for (int px = 0; px < 50176; px++) {
                final o = px * 3;
                if (mask[spLabels[px]] > 0.5) {
                  workU8[o] = base[o];
                  workU8[o + 1] = base[o + 1];
                  workU8[o + 2] = base[o + 2];
                } else {
                  workU8[o] = fillRu8;
                  workU8[o + 1] = fillGu8;
                  workU8[o + 2] = fillBu8;
                }
              }
              inputTensor.data = workU8;
            }

            interpreter!.invoke();
            samplePreds.add(readPredictions());

            if (s % 2 == 0 || s == masks.length - 1) {
              final frac = (s + 1) / masks.length;
              replyPort.send({
                'type': 'limeProgress',
                'scanToken': scanToken,
                'progress': frac,
                'statusText': 'Building LIME ${(frac * 100).round()}%',
              });
              await Future.delayed(Duration.zero);
              if (scanToken != activeScanToken) return;
            }
          }

          if (scanToken != activeScanToken) return;

          lastSeg = seg;
          lastMasks = masks;
          lastSamplePreds = samplePreds;

          final explanation = EcoSortXaiEngine.buildLimeExplanation(
            classIdx: classIdx,
            segmentation: seg,
            masks: masks,
            samplePredictions: samplePreds,
          );

          replyPort.send({
            'type': 'limeDone',
            'scanToken': scanToken,
            'explanation': explanation,
          });
        } catch (e) {
          replyPort.send({
            'type': 'limeError',
            'scanToken': scanToken,
            'error': e.toString(),
          });
        }
        return;
      }

      if (cmd == 'explainClass') {
        final reqId = rawMsg['reqId'] as int;
        final scanToken = rawMsg['scanToken'] as int;
        final classIdx = rawMsg['classIdx'] as int;

        try {
          GradCamResult? gcam;
          LimeExplanation? lime;

          if (scanToken == activeScanToken) {
            if (hasGradCam && lastConvFlat != null && gradCamWeights != null) {
              gcam = EcoSortXaiEngine.computeGradCamFlat(
                classIdx: classIdx,
                convFeaturesFlat: lastConvFlat!,
                gridH: fmapH,
                gridW: fmapW,
                channels: fmapC,
                classWeights: gradCamWeights,
              );
            }
            if (lastSeg != null && lastMasks != null && lastSamplePreds != null) {
              lime = EcoSortXaiEngine.buildLimeExplanation(
                classIdx: classIdx,
                segmentation: lastSeg!,
                masks: lastMasks!,
                samplePredictions: lastSamplePreds!,
              );
            }
          }

          replyPort.send({
            'type': 'classXaiDone',
            'reqId': reqId,
            'scanToken': scanToken,
            'classIdx': classIdx,
            'lime': lime,
            'gradCam': gcam,
          });
        } catch (e) {
          replyPort.send({
            'type': 'requestError',
            'reqId': reqId,
            'error': e.toString(),
          });
        }
      }
    });
  } catch (e) {
    replyPort.send({
      'type': 'initError',
      'error': e.toString(),
    });
    cmdPort.close();
  }
}
