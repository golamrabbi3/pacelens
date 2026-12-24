import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/platform/local_video_stamp_reader.dart';
import 'package:pacelens/domain/entities/local_video_stamp.dart';

void main() {
  late Directory directory;
  late File file;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('pacelens-stamp-');
    file = await File('${directory.path}/clip.mp4').writeAsBytes([1, 2, 3]);
  });
  tearDown(() => directory.delete(recursive: true));

  test('unchanged file retains stamp; changed size is rejected', () async {
    final initial = await readLocalVideoStamp(file.uri);
    expect(await readLocalVideoStamp(file.uri), initial);
    expect(initial.size, 3);
    await file.writeAsBytes([4, 5]);
    await expectLater(
      requireLocalVideoStamp(file.uri, initial, readLocalVideoStamp),
      throwsA(isA<LocalVideoSourceException>()),
    );
  });

  test('missing file fails without exposing its path', () async {
    await file.delete();
    await expectLater(
      readLocalVideoStamp(file.uri),
      throwsA(isA<LocalVideoSourceException>().having(
        (error) => error.toString(), 'message', isNot(contains(directory.path)),
      )),
    );
  });

  test('empty file and directory are rejected', () async {
    await file.writeAsBytes([]);
    await expectLater(readLocalVideoStamp(file.uri), throwsA(isA<LocalVideoSourceException>()));
    await expectLater(readLocalVideoStamp(directory.uri), throwsA(isA<LocalVideoSourceException>()));
  });
}
