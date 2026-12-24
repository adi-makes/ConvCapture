import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef Playback = ({bool playing, Duration at});

abstract interface class Player {
  /// Returns false if the recording cannot be played.
  Future<bool> play(String path, Duration from);

  /// Moves without starting to play.
  Future<void> seek(String path, Duration at);
  Future<void> pause();
  Future<void> close();
  Stream<Playback> get playback;
}

final playerProvider = Provider<Player>((_) => NativePlayer());

class NativePlayer implements Player {
  static const _channel = MethodChannel('convocapture/recorder');

  @override
  final Stream<Playback> playback = const EventChannel('convocapture/player')
      .receiveBroadcastStream()
      .map((event) {
        final m = event as Map<Object?, Object?>;
        return (
          playing: m['playing']! as bool,
          at: Duration(milliseconds: m['ms']! as int),
        );
      });

  @override
  Future<bool> play(String path, Duration from) async => (await _channel
      .invokeMethod<bool>('play', {'path': path, 'ms': from.inMilliseconds}))!;
  @override
  Future<void> seek(String path, Duration at) => _channel.invokeMethod<bool>(
    'playerSeek',
    {'path': path, 'ms': at.inMilliseconds},
  );
  @override
  Future<void> pause() => _channel.invokeMethod<void>('playerPause');
  @override
  Future<void> close() => _channel.invokeMethod<void>('playerClose');
}
