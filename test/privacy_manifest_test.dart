import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the promises in docs/PRIVACY.md at source level. The merged release
/// manifest is checked separately, because plugins can add permissions.
void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync();

  test('the app strips internet access, including from plugins', () {
    expect(
      manifest,
      contains(RegExp(r'android\.permission\.INTERNET"\s+tools:node="remove"')),
    );
  });

  test('only the permissions docs/PRIVACY.md explains are requested', () {
    final asked = RegExp(r'<uses-permission[^>]*?permission\.(\w+)"\s*/>')
        .allMatches(manifest)
        .map((m) => m[1]);
    expect(
      asked,
      unorderedEquals([
        'RECORD_AUDIO',
        'FOREGROUND_SERVICE',
        'FOREGROUND_SERVICE_MICROPHONE',
        'FOREGROUND_SERVICE_DATA_SYNC',
        'POST_NOTIFICATIONS',
        'WAKE_LOCK',
      ]),
    );
  });

  test('only finished exports can be shared', () {
    expect(
      File('android/app/src/main/res/xml/shared_files.xml').readAsStringSync(),
      isNot(contains(RegExp(r'path="(?!shared/")'))),
    );
    expect(manifest, contains(RegExp(r'\.shared"\s+android:exported="false"')));
  });

  test('recordings are excluded from backups', () {
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, contains('android:dataExtractionRules='));
  });
}
