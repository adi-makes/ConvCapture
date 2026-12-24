import 'dart:io';
import 'dart:typed_data';

const _header = 44;

/// Rewrites the size fields of a 16 kHz mono 16-bit WAV from the real file
/// length, and returns its duration. A recording cut short by a crash has
/// stale sizes. Returns zero when there is no audio.
Future<Duration> repairWav(File file) async {
  if (!await file.exists()) return Duration.zero;
  final length = await file.length();
  // A crash can leave half a sample at the end.
  final data = (length - _header) ~/ 2 * 2;
  if (data <= 0) return Duration.zero;

  final header = ByteData(_header);
  void text(int at, String value) {
    for (var i = 0; i < 4; i++) {
      header.setUint8(at + i, value.codeUnitAt(i));
    }
  }

  void u32(int at, int value) => header.setUint32(at, value, Endian.little);
  void u16(int at, int value) => header.setUint16(at, value, Endian.little);
  text(0, 'RIFF');
  u32(4, 36 + data);
  text(8, 'WAVE');
  text(12, 'fmt ');
  u32(16, 16);
  u16(20, 1);
  u16(22, 1);
  u32(24, 16000);
  u32(28, 32000);
  u16(32, 2);
  u16(34, 16);
  text(36, 'data');
  u32(40, data);

  final raf = await file.open(mode: FileMode.append);
  try {
    await raf.truncate(_header + data);
    await raf.setPosition(0);
    await raf.writeFrom(header.buffer.asUint8List());
    await raf.flush();
  } finally {
    await raf.close();
  }
  return Duration(milliseconds: data ~/ 32);
}
