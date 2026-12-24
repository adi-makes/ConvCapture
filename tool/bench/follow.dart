// Runs the app's own sentence follower on recordings of the consent sentence, written bit by bit
// as the recorder does. dart run tool/bench/follow.dart <model folder> <name> <wav> [wav ...]
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:convocapture/core/speech/sentence_follower.dart';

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
  final words =
      "I'm ${args[1]}. I agree to this conversation being recorded and turned "
              'into text.'
          .split(' ');
  await Future.wait([
    for (final path in args.skip(2)) _one(path, args[0], words),
  ]);
}

Future<void> _one(String path, String models, List<String> words) async {
  final bytes = File(path).readAsBytesSync();
  final live = File('$path.live')..writeAsBytesSync(bytes.sublist(0, 44));
  final steps = <String>[];
  var last = const Heard(speech: Duration.zero, words: 0);
  var at = 44;
  final listening = SherpaFollower()
      .follow(live.path, modelDir: models, words: words)
      .listen((h) {
        if (h.words != last.words) {
          steps.add('${((at - 44) / 32000).toStringAsFixed(1)}s:${h.words}');
        }
        last = h;
      });
  while (at < bytes.length) {
    final to = at + 3200 < bytes.length ? at + 3200 : bytes.length;
    live.writeAsBytesSync(bytes.sublist(at, to), mode: FileMode.append);
    at = to;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  await Future<void>.delayed(const Duration(milliseconds: 500));
  await listening.cancel();
  await Future<void>.delayed(const Duration(milliseconds: 300));
  live.deleteSync();
  stdout.writeln(
    '${path.split(RegExp(r'[/\\]')).last}: ${last.words}/${words.length} words, '
    '${(last.speech.inMilliseconds / 1000).toStringAsFixed(1)} s of speech in '
    '${((bytes.length - 44) / 32000).toStringAsFixed(1)} s  ${steps.join(' ')}',
  );
}
