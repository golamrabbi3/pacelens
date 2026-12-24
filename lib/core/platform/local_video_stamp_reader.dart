import 'dart:io';

import '../../domain/entities/local_video_stamp.dart';

/// Reads filesystem metadata only, without retaining or hashing media bytes.
Future<LocalVideoStamp> readLocalVideoStamp(Uri uri) async {
  try {
    final path = await File.fromUri(uri).resolveSymbolicLinks();
    final stat = await FileStat.stat(path);
    if (stat.type != FileSystemEntityType.file || stat.size <= 0) {
      throw const LocalVideoSourceException();
    }
    return _stamp(path, stat);
  } catch (_) {
    throw const LocalVideoSourceException();
  }
}

LocalVideoStamp _stamp(String path, FileStat stat) => LocalVideoStamp(
  resolvedPath: path,
  size: stat.size,
  modifiedUs: stat.modified.microsecondsSinceEpoch,
  changedUs: stat.changed.microsecondsSinceEpoch,
);

Future<void> requireLocalVideoStamp(
  Uri uri,
  LocalVideoStamp expected,
  LocalVideoStampReader reader,
) async {
  if (await reader(uri) != expected) {
    throw const LocalVideoSourceException();
  }
}
