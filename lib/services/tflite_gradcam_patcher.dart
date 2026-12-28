import 'dart:typed_data';
import 'ecosort_xai_engine.dart';

/// Result of extracting Grad-CAM class weights and patching a single-output
/// GAP + Dense TFLite model in memory to also expose its last convolutional
/// feature map `[1, H, W, C]` as output tensor 1.
class PatchedGradCamModel {
  final Uint8List dualOutputModelBytes;
  final GradCamWeights classWeights;
  final int convTensorIndex;
  final List<int> featureMapShape; // [1, H, W, C]

  const PatchedGradCamModel({
    required this.dualOutputModelBytes,
    required this.classWeights,
    required this.convTensorIndex,
    required this.featureMapShape,
  });
}

/// Pure-Dart TFLite FlatBuffer inspector and in-memory dual-output patcher.
///
/// For any classification model ending in:
///   Conv/Activation `[1, H, W, C]`
///     -> GlobalAveragePooling (`MEAN` or `AVERAGE_POOL_2D`) `[1, C]`
///     -> `FULLY_CONNECTED` (weights `[numClasses, C]`) `[1, numClasses]`
///     -> optional `SOFTMAX` `[1, numClasses]`
///
/// analytical Grad-CAM on pre-softmax logits is exact:
///   `GradCAM_c(y, x) = ReLU(sum_k W[c, k] * A[y, x, k])`
///
/// This utility extracts the exact trained dense weights `[C][numClasses]`
/// directly from the model buffer and appends a 12-byte `outputs` vector
/// `[softmaxIdx, convIdx]` to the FlatBuffer so TFLite keeps and returns the
/// last convolutional feature map alongside the softmax predictions — requiring
/// zero retraining and zero extra model assets.
class TfliteGradCamPatcher {
  static const int _opAveragePool2D = 1;
  static const int _opFullyConnected = 9;
  static const int _opSoftmax = 25;
  static const int _opMean = 40;
  static const int _tensorTypeFloat32 = 0;

  /// Attempts to extract Grad-CAM weights and produce a dual-output model buffer.
  /// Returns `null` cleanly if the model does not match the GAP + Dense pattern.
  static PatchedGradCamModel? extractAndPatch(
    Uint8List modelBytes, {
    required List<String> labels,
  }) {
    if (modelBytes.length < 16) return null;
    // Check TFL3 FlatBuffer file identifier at bytes 4..8
    if (modelBytes[4] != 0x54 || // T
        modelBytes[5] != 0x46 || // F
        modelBytes[6] != 0x4C || // L
        modelBytes[7] != 0x33) { // 3
      return null;
    }

    try {
      final bd = ByteData.sublistView(modelBytes);
      final root = _u32(bd, 0);

      // Model fields: 1 = operator_codes, 2 = subgraphs, 4 = buffers
      final opCodesOff = _fieldOff(bd, root, 1);
      final subgraphsOff = _fieldOff(bd, root, 2);
      final buffersOff = _fieldOff(bd, root, 4);
      if (opCodesOff == 0 || subgraphsOff == 0 || buffersOff == 0) return null;

      // Parse operator codes
      final opCodes = <int>[];
      final ocVec = _readVec(bd, opCodesOff);
      for (int i = 0; i < ocVec.len; i++) {
        final t = _tableElem(bd, ocVec.base, i);
        final f0 = _fieldOff(bd, t, 0);
        final f3 = _fieldOff(bd, t, 3);
        final depCode = f0 != 0 ? bd.getUint8(f0) : 0;
        final newCode = f3 != 0 ? _i32(bd, f3) : 0;
        opCodes.add(newCode != 0 ? newCode : depCode);
      }

      // Parse buffers (offset + byte length)
      final bufOffsets = <int>[];
      final bufLens = <int>[];
      final bVec = _readVec(bd, buffersOff);
      for (int i = 0; i < bVec.len; i++) {
        final t = _tableElem(bd, bVec.base, i);
        final dataField = _fieldOff(bd, t, 0);
        if (dataField != 0) {
          final v = _readVec(bd, dataField);
          bufOffsets.add(v.base);
          bufLens.add(v.len);
        } else {
          bufOffsets.add(0);
          bufLens.add(0);
        }
      }

      // Subgraph 0
      final sgVec = _readVec(bd, subgraphsOff);
      if (sgVec.len == 0) return null;
      final sg = _tableElem(bd, sgVec.base, 0);

      final tensorsOff = _fieldOff(bd, sg, 0);
      final sgOutputsField = _fieldOff(bd, sg, 2);
      final opsOff = _fieldOff(bd, sg, 3);
      if (tensorsOff == 0 || sgOutputsField == 0 || opsOff == 0) return null;

      final outputs = _readIntVec(bd, sgOutputsField);
      if (outputs.isEmpty) return null;

      // Parse tensors
      final tVec = _readVec(bd, tensorsOff);
      final tShapes = <List<int>>[];
      final tTypes = <int>[];
      final tBuffers = <int>[];
      for (int i = 0; i < tVec.len; i++) {
        final t = _tableElem(bd, tVec.base, i);
        final shapeField = _fieldOff(bd, t, 0);
        final typeField = _fieldOff(bd, t, 1);
        final bufField = _fieldOff(bd, t, 2);
        tShapes.add(shapeField != 0 ? _readIntVec(bd, shapeField) : const []);
        tTypes.add(typeField != 0 ? bd.getUint8(typeField) : 0);
        tBuffers.add(bufField != 0 ? _u32(bd, bufField) : 0);
      }

      // Parse operators and map output tensor -> producer operator
      final oVec = _readVec(bd, opsOff);
      final producerByTensor = <int, _OpInfo>{};
      for (int i = 0; i < oVec.len; i++) {
        final op = _tableElem(bd, oVec.base, i);
        final ocField = _fieldOff(bd, op, 0);
        final inField = _fieldOff(bd, op, 1);
        final outField = _fieldOff(bd, op, 2);
        final ocIdx = ocField != 0 ? _u32(bd, ocField) : 0;
        final code = ocIdx < opCodes.length ? opCodes[ocIdx] : -1;
        final ins = inField != 0 ? _readIntVec(bd, inField) : const <int>[];
        final outs = outField != 0 ? _readIntVec(bd, outField) : const <int>[];
        final info = _OpInfo(code: code, inputs: ins, outputs: outs);
        for (final outIdx in outs) {
          producerByTensor[outIdx] = info;
        }
      }

      // Walk backwards from output 0:
      // [optional SOFTMAX] <- FULLY_CONNECTED <- [MEAN | AVERAGE_POOL_2D] <- Conv [1, H, W, C]
      final predTensorIdx = outputs[0];
      var prod = producerByTensor[predTensorIdx];
      if (prod == null) return null;

      if (prod.code == _opSoftmax) {
        if (prod.inputs.isEmpty) return null;
        prod = producerByTensor[prod.inputs[0]];
        if (prod == null) return null;
      }

      if (prod.code != _opFullyConnected || prod.inputs.length < 2) return null;
      final gapTensorIdx = prod.inputs[0];
      final weightTensorIdx = prod.inputs[1];

      if (weightTensorIdx < 0 || weightTensorIdx >= tShapes.length) return null;
      if (tTypes[weightTensorIdx] != _tensorTypeFloat32) return null;
      final wShape = tShapes[weightTensorIdx]; // [numClasses, C]
      if (wShape.length != 2) return null;
      final numClasses = wShape[0];
      final channels = wShape[1];

      final poolOp = producerByTensor[gapTensorIdx];
      if (poolOp == null ||
          (poolOp.code != _opMean && poolOp.code != _opAveragePool2D) ||
          poolOp.inputs.isEmpty) {
        return null;
      }

      final convTensorIdx = poolOp.inputs[0];
      if (convTensorIdx < 0 || convTensorIdx >= tShapes.length) return null;
      if (tTypes[convTensorIdx] != _tensorTypeFloat32) return null;
      final fmapShape = tShapes[convTensorIdx]; // [1, H, W, C]
      if (fmapShape.length != 4 ||
          fmapShape[0] != 1 ||
          fmapShape[1] < 2 ||
          fmapShape[2] < 2 ||
          fmapShape[3] != channels) {
        return null;
      }

      // Extract Dense weights buffer: TFLite stores FULLY_CONNECTED weights as
      // [numClasses, channels] row-major; transpose to [channels][numClasses].
      final wBufIdx = tBuffers[weightTensorIdx];
      if (wBufIdx >= bufOffsets.length) return null;
      final wByteOffset = bufOffsets[wBufIdx];
      final wByteLen = bufLens[wBufIdx];
      if (wByteLen != numClasses * channels * 4) return null;

      final transposedWeights = List.generate(
        channels,
        (ch) => List<double>.generate(
          numClasses,
          (cls) => bd.getFloat32(
            wByteOffset + (cls * channels + ch) * 4,
            Endian.little,
          ),
          growable: false,
        ),
        growable: false,
      );

      final resolvedLabels = labels.length == numClasses
          ? List<String>.from(labels)
          : List<String>.generate(
              numClasses,
              (i) => i < labels.length ? labels[i] : 'class_$i',
            );

      final gradCamWeights = GradCamWeights(
        channels: channels,
        classes: resolvedLabels,
        weights: transposedWeights,
      );

      // If subgraph already exposes both outputs, no binary patch needed
      if (outputs.length >= 2 && outputs[1] == convTensorIdx) {
        return PatchedGradCamModel(
          dualOutputModelBytes: modelBytes,
          classWeights: gradCamWeights,
          convTensorIndex: convTensorIdx,
          featureMapShape: fmapShape,
        );
      }

      // Append a 4-byte-aligned 2-element int32 vector [2, predTensorIdx, convTensorIdx]
      // at the end of the FlatBuffer and point SubGraph.outputs at it.
      final alignedEnd = (modelBytes.length + 3) & ~3;
      final patched = Uint8List(alignedEnd + 12);
      patched.setRange(0, modelBytes.length, modelBytes);
      final pbd = ByteData.sublistView(patched);

      // Write new outputs vector at alignedEnd
      pbd.setUint32(alignedEnd, 2, Endian.little);
      pbd.setInt32(alignedEnd + 4, predTensorIdx, Endian.little);
      pbd.setInt32(alignedEnd + 8, convTensorIdx, Endian.little);

      // Update SubGraph.outputs uoffset relative to sgOutputsField
      final relOffset = alignedEnd - sgOutputsField;
      if (relOffset <= 0) return null;
      pbd.setUint32(sgOutputsField, relOffset, Endian.little);

      // Sanity-verify the patched outputs vector parses back cleanly
      final verifiedOutputs = readSubgraphOutputs(patched);
      if (verifiedOutputs == null ||
          verifiedOutputs.length != 2 ||
          verifiedOutputs[0] != predTensorIdx ||
          verifiedOutputs[1] != convTensorIdx) {
        return null;
      }

      return PatchedGradCamModel(
        dualOutputModelBytes: patched,
        classWeights: gradCamWeights,
        convTensorIndex: convTensorIdx,
        featureMapShape: fmapShape,
      );
    } catch (_) {
      return null;
    }
  }

  /// Reads subgraph 0's output tensor indices from a TFLite FlatBuffer.
  static List<int>? readSubgraphOutputs(Uint8List modelBytes) {
    if (modelBytes.length < 16) return null;
    try {
      final bd = ByteData.sublistView(modelBytes);
      final root = _u32(bd, 0);
      final subgraphsOff = _fieldOff(bd, root, 2);
      if (subgraphsOff == 0) return null;
      final sgVec = _readVec(bd, subgraphsOff);
      if (sgVec.len == 0) return null;
      final sg = _tableElem(bd, sgVec.base, 0);
      final sgOutputsField = _fieldOff(bd, sg, 2);
      if (sgOutputsField == 0) return null;
      return _readIntVec(bd, sgOutputsField);
    } catch (_) {
      return null;
    }
  }

  static int _u32(ByteData bd, int offset) => bd.getUint32(offset, Endian.little);
  static int _i32(ByteData bd, int offset) => bd.getInt32(offset, Endian.little);
  static int _u16(ByteData bd, int offset) => bd.getUint16(offset, Endian.little);

  static int _fieldOff(ByteData bd, int table, int fieldIdx) {
    final vtable = table - _i32(bd, table);
    final vlen = _u16(bd, vtable);
    final pos = 4 + fieldIdx * 2;
    if (pos >= vlen) return 0;
    final off = _u16(bd, vtable + pos);
    return off == 0 ? 0 : table + off;
  }

  static ({int base, int len}) _readVec(ByteData bd, int fieldOffset) {
    final vec = fieldOffset + _u32(bd, fieldOffset);
    final len = _u32(bd, vec);
    return (base: vec + 4, len: len);
  }

  static int _tableElem(ByteData bd, int vecBase, int index) {
    final elemOff = vecBase + index * 4;
    return elemOff + _u32(bd, elemOff);
  }

  static List<int> _readIntVec(ByteData bd, int fieldOffset) {
    final vec = _readVec(bd, fieldOffset);
    return List<int>.generate(
      vec.len,
      (i) => _i32(bd, vec.base + i * 4),
      growable: false,
    );
  }
}

class _OpInfo {
  final int code;
  final List<int> inputs;
  final List<int> outputs;

  const _OpInfo({
    required this.code,
    required this.inputs,
    required this.outputs,
  });
}
