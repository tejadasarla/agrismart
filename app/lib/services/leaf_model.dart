import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_litert/flutter_litert.dart';
import 'package:image/image.dart' as img;

const _modelPath = 'assets/models/leaf_model.tflite';
const _labelsPath = 'assets/models/labels.txt';
const _inputSize = 224;

// Crops the phone model was trained on, mapped to the prefix used in labels.txt:
// PlantVillage (maize, tomato, potato) and Indian field photos (rice, groundnut,
// chilli). Other crops are checked by Gemini only.
const _modelCrops = {
  'maize': 'Corn (maize)',
  'tomato': 'Tomato',
  'potato': 'Potato',
  'rice': 'Rice',
  'groundnut': 'Groundnut',
  'chilli': 'Chilli',
};

class LeafPrediction {
  final String label;
  final double confidence;
  final List<(String, double)> top3;

  LeafPrediction(this.label, this.confidence, this.top3);

  Map<String, dynamic> toJson() => {
        'label': label,
        'confidence': double.parse(confidence.toStringAsFixed(4)),
        'top3': [
          for (final (label, p) in top3)
            {'label': label, 'p': double.parse(p.toStringAsFixed(4))},
        ],
      };
}

class LeafModel {
  static Interpreter? _interpreter;
  static List<String> _labels = [];

  static bool supports(String crop) => _modelCrops.containsKey(crop);

  static Future<void> _load() async {
    if (_interpreter != null) return;
    _interpreter = await Interpreter.fromAsset(_modelPath);
    final text = await rootBundle.loadString(_labelsPath);
    _labels = text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }

  /// Runs the model on each photo and averages the scores.
  /// Returns null when the crop isn't one the model knows.
  static Future<LeafPrediction?> predict(
    String crop,
    List<Uint8List> photos,
  ) async {
    final prefix = _modelCrops[crop];
    if (prefix == null || photos.isEmpty) return null;
    await _load();

    final sums = List<double>.filled(_labels.length, 0);
    for (final photo in photos) {
      final input = await compute(_toInput, photo);
      final output = [List<double>.filled(_labels.length, 0)];
      _interpreter!.run([input], output);
      for (var i = 0; i < sums.length; i++) {
        sums[i] += output[0][i];
      }
    }

    // Keep only this crop's classes. Scores are not renormalised, so a photo
    // of the wrong plant gets a low confidence instead of a confident guess.
    final scores = <(String, double)>[
      for (var i = 0; i < _labels.length; i++)
        if (_labels[i].startsWith('$prefix:'))
          (_labels[i], sums[i] / photos.length),
    ]..sort((a, b) => b.$2.compareTo(a.$2));

    final best = scores.first;
    return LeafPrediction(best.$1, best.$2, scores.take(3).toList());
  }
}

// Decode, centre-crop to a square and resize to 224x224.
// The model rescales pixels itself, so values stay in 0-255.
// Runs in a background isolate via compute().
List<List<List<double>>> _toInput(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('Could not read the photo.');
  }
  final square = img.copyResizeCropSquare(
    img.bakeOrientation(decoded),
    size: _inputSize,
    interpolation: img.Interpolation.linear,
  );

  final rows = <List<List<double>>>[];
  for (var y = 0; y < _inputSize; y++) {
    final row = <List<double>>[];
    for (var x = 0; x < _inputSize; x++) {
      final p = square.getPixel(x, y);
      row.add([p.r.toDouble(), p.g.toDouble(), p.b.toDouble()]);
    }
    rows.add(row);
  }
  return rows;
}
