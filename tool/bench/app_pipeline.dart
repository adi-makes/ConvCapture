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
  Duration? half;
  final lines = <Line>[];
  await for (final piece in SherpaTranscriber().transcribe(
    args[0],
    modelDir: args[1],
    voices: voices,
  )) {
    lines.addAll(piece.lines);
    if (half == null && piece.progress >= .5) half = piece.end;
  }
  File(args[2]).writeAsStringSync(jsonEncode(lines));
  stdout.writeln(
    '${lines.length} lines in ${watch.elapsed.inSeconds} s, '
    'peak ${ProcessInfo.maxRss ~/ 1000000} MB',
  );

  final saved = Duration(milliseconds: half!.inMilliseconds);
  final resumed = [
    ...lines.where((l) => l.start < saved),
    await for (final piece in SherpaTranscriber().transcribe(
      args[0],
      modelDir: args[1],
      from: saved,
      voices: voices,
    ))
      ...piece.lines,
  ];
  final same = jsonEncode(resumed) == jsonEncode(lines);
  stdout.writeln(same ? 'Resuming gives the same text' : 'RESUME DIFFERS');
  exitCode = same ? 0 : 1;
}
