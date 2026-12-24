// Runs the app's own transcription code on the computer.
// dart run tool/bench/app_pipeline.dart <wav> <model folder> <output.json> [folder with one voice sample per person]
// Also stops half way and resumes, and fails if that changes the text.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:convocapture/core/speech/transcriber.dart';
import 'package:convocapture/core/speech/transcript.dart';

Future<void> main(List<String> args) async {
  if (Platform.isWindows) {
    // Windows has its own older onnxruntime.dll, which would be found first.
    final package = await Isolate.resolvePackageUri(
      Uri.parse('package:sherpa_onnx_windows/any.dart'),
    );
    DynamicLibrary.open(
      package!.resolve('../windows/x64/onnxruntime.dll').toFilePath(),
    );
  }
  final voices = {
    if (args.length > 3)
      for (final f in Directory(args[3]).listSync().whereType<File>())
        f.uri.pathSegments.last.split('.').first: f.path,
  };
  final watch = Stopwatch()..start();
  // Two places to stop: half way, and while hearing Malayalam.
  final stops = <Transcript>[];
  var written = const Transcript();
  await for (final piece in SherpaTranscriber().transcribe(
    args[0],
    modelDir: args[1],
    voices: voices,
  )) {
    written = addPiece(written, piece);
    if (stops.isEmpty && piece.progress >= .5 ||
        stops.length < 2 && piece is HeardAgain) {
      stops.add(written);
    }
  }
  File(args[2]).writeAsStringSync(jsonEncode(written.lines));
  stdout.writeln(
    '${written.lines.length} lines in ${watch.elapsed.inSeconds} s, '
    'peak ${ProcessInfo.maxRss ~/ 1000000} MB',
  );

  for (final stop in stops) {
    // As saved and read again.
    var resumed = Transcript.fromJson(
      jsonDecode(jsonEncode(stop)) as Map<String, dynamic>,
    );
    await for (final piece in SherpaTranscriber().transcribe(
      args[0],
      modelDir: args[1],
      from: resumed.doneUntil,
      voices: voices,
      waiting: resumed.again,
    )) {
      resumed = addPiece(resumed, piece);
    }
    final same = jsonEncode(resumed) == jsonEncode(written);
    stdout.writeln(same ? 'Resuming gives the same text' : 'RESUME DIFFERS');
    if (!same) exitCode = 1;
  }
}
