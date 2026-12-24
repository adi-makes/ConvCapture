import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'leveled_audio.dart';
import 'transcript.dart';

typedef _Hear = Pointer<Utf8> Function(Pointer<Void>, Pointer<Float>, int, int);

DynamicLibrary _open() {
  if (Platform.isWindows) return DynamicLibrary.open('convo_whisper.dll');
  // Running the fast one on an older processor would end the app.
  final processor = File('/proc/cpuinfo').readAsStringSync();
  final fast = processor.contains('asimddp') && processor.contains('asimdhp');
  return DynamicLibrary.open(
    fast ? 'libconvo_whisper_fast.so' : 'libconvo_whisper.so',
  );
}

void _close(DynamicLibrary library, Pointer<Void> model) => library
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'convo_close',
    )(model);

/// Tells by the sound whether speech is Malayalam. Needed where the English
/// model wrote little or nothing: a small Whisper model, through whisper.cpp.
class MalayalamDetector {
  MalayalamDetector(String model) : _library = _open() {
    final path = model.toNativeUtf8();
    try {
      _model = _library
          .lookupFunction<
            Pointer<Void> Function(Pointer<Utf8>, Int32),
            Pointer<Void> Function(Pointer<Utf8>, int)
          >('convo_open_detector')(path, 4);
    } finally {
      malloc.free(path);
    }
    if (_model == nullptr) throw StateError('The language model did not open');
  }

  final DynamicLibrary _library;
  late final Pointer<Void> _model;

  late final _indian = _library
      .lookupFunction<
        Float Function(Pointer<Void>, Pointer<Float>, Int32, Int32),
        double Function(Pointer<Void>, Pointer<Float>, int, int)
      >('convo_indian');

  /// From 0, English, to 1, Malayalam or a language close to it.
  double judge(Float32List speech) {
    final samples = malloc<Float>(speech.length);
    try {
      samples.asTypedList(speech.length).setAll(0, speech);
      final share = _indian(_model, samples, speech.length, 4);
      if (share < 0) throw StateError('The language model failed');
      return share;
    } finally {
      malloc.free(samples);
    }
  }

  void close() => _close(_library, _model);
}

/// Whisper trained for Malayalam, through whisper.cpp. The native side is
/// android/app/src/main/cpp/convo_whisper.cpp.
class Malayalam {
  Malayalam(String model) : _library = _open() {
    final path = model.toNativeUtf8();
    try {
      _model = _library
          .lookupFunction<
            Pointer<Void> Function(Pointer<Utf8>),
            Pointer<Void> Function(Pointer<Utf8>)
          >('convo_open')(path);
    } finally {
      malloc.free(path);
    }
    if (_model == nullptr) throw StateError('The Malayalam model did not open');
  }

  final DynamicLibrary _library;
  late final Pointer<Void> _model;

  late final _hear = _library
      .lookupFunction<
        Pointer<Utf8> Function(Pointer<Void>, Pointer<Float>, Int32, Int32),
        _Hear
      >('convo_hear');
  late final _free = _library
      .lookupFunction<
        Void Function(Pointer<Utf8>),
        void Function(Pointer<Utf8>)
      >('convo_free');

  /// Words in up to eight seconds of [speech]: the model stops writing after
  /// about nine. It gives no times, so they are spread by length.
  List<Word> hear(Float32List speech) {
    final samples = malloc<Float>(speech.length);
    try {
      samples.asTypedList(speech.length).setAll(0, speech);
      final text = _hear(_model, samples, speech.length, 4);
      if (text == nullptr) throw StateError('The Malayalam model failed');
      try {
        final bytes = text.cast<Uint8>().asTypedList(text.length);
        return spreadWords(
          // A letter can be cut in half at the very end.
          withoutRepeats(utf8.decode(bytes, allowMalformed: true)),
          speech.length / sampleRate,
        );
      } finally {
        _free(text);
      }
    } finally {
      malloc.free(samples);
    }
  }

  void close() => _close(_library, _model);
}

/// The model sometimes gets stuck on a syllable or word: keeps it once.
String withoutRepeats(String text) => text
    .replaceAll('\uFFFD', '')
    .replaceAllMapped(RegExp(r'(.{1,12}?)\1{4,}', dotAll: true), (m) => m[1]!)
    .trim();

List<Word> spreadWords(String text, double seconds) {
  final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  final letters = words.fold(0, (sum, w) => sum + w.length);
  var at = 0;
  return [for (final w in words) ((at += w.length) - w.length, w)]
      .map((w) => (w.$1 / letters * seconds, w.$2))
      .toList();
}
