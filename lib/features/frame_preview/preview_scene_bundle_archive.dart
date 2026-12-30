import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/platform/saved_result_file_exporter.dart';
import '../../domain/entities/preview_archive_plan.dart';
import '../../domain/entities/preview_frame_identity.dart';
import '../../domain/entities/selected_video_frame.dart';
import '../../domain/services/preview_validation_report.dart';

/// A small, uncompressed USTAR subset: regular files, fixed names, no links,
/// extensions or filesystem metadata. One bounded PNG is held at a time.
class PreviewSceneBundleArchive {
  const PreviewSceneBundleArchive();

  static const filename = 'PaceLens-preview.tar';

  Future<File> build({
    required Directory bundle,
    required PreviewValidationReport report,
    required bool Function() shouldContinue,
    PreviewArchivePlan? archive,
  }) async {
    final selected = archive ?? PreviewArchivePlan.select(report.plan);
    _checkRequest(report, selected, shouldContinue);
    final directory = await bundle.createTemp('transfer-');
    try {
      final file = File(p.join(directory.path, filename));
      await _writeArchive(file, bundle, report, selected, shouldContinue);
      return file;
    } catch (_) {
      await directory.delete(recursive: true);
      rethrow;
    }
  }

  void _checkRequest(PreviewValidationReport report, PreviewArchivePlan archive,
      bool Function() shouldContinue) {
    final plan = report.plan;
    if (!kDebugMode || !shouldContinue() || !report.recheck.matchesPlan(plan) ||
        !identical(archive.evidence, plan) || plan.metadata.localSource == null ||
        archive.frames.isEmpty || archive.frames.any((frame) =>
            frame.nativeTime?.matchesRounded(frame.timestamp) != true)) {
      throw StateError('Preview archive unavailable.');
    }
  }

  Future<void> _writeArchive(File file, Directory bundle, PreviewValidationReport report,
      PreviewArchivePlan archive, bool Function() shouldContinue) async {
    final writer = _TarWriter(await file.open(mode: FileMode.writeOnly));
    try {
      await _writeReport(writer, bundle, report, archive);
      for (final identity in archive.frames) {
        if (!shouldContinue()) throw StateError('Preview archive interrupted.');
        await _writeFrame(writer, bundle, identity);
      }
      await writer.finish();
      if (!shouldContinue()) throw StateError('Preview archive interrupted.');
    } finally {
      await writer.close();
    }
  }

  Future<void> _writeReport(_TarWriter writer, Directory bundle,
      PreviewValidationReport report, PreviewArchivePlan archive) async {
    final expected = utf8.encode(report.toArchiveJson(archive));
    final data = await _read(bundle, 'report.json', SavedResultFileExporter.maxBytes);
    if (!listEquals(data, expected)) throw StateError('Staged report changed.');
    await writer.add('report.json', data);
  }

  Future<void> _writeFrame(_TarWriter writer, Directory bundle,
      PreviewFrameIdentity identity) async {
    final name = '${identity.timestamp.inMicroseconds}.png';
    final data = await _read(bundle, name, SelectedVideoFrame.maxEncodedBytes);
    if (sha256.convert(data).toString() != identity.pngSha256) {
      throw StateError('Staged image changed.');
    }
    await writer.add(name, data);
  }

  Future<Uint8List> _read(Directory bundle, String name, int limit) async {
    final file = File(p.join(bundle.path, name));
    if (await FileSystemEntity.type(file.path, followLinks: false) != FileSystemEntityType.file) {
      throw StateError('Missing regular staged file.');
    }
    final handle = await file.open();
    try {
      return await _readBounded(handle, limit);
    } finally {
      await handle.close();
    }
  }

  Future<Uint8List> _readBounded(RandomAccessFile handle, int limit) async {
    final length = await handle.length();
    if (length <= 0 || length > limit) throw const FormatException('Staged file exceeds budget.');
    final data = await handle.read(length + 1);
    if (data.length != length || await handle.length() != length) {
      throw StateError('Staged file changed during read.');
    }
    return data;
  }

}

class _TarWriter {
  _TarWriter(this.file);
  final RandomAccessFile file;
  static const _block = 512;

  Future<void> add(String name, Uint8List data) async {
    await file.writeFrom(_header(name, data.length));
    await file.writeFrom(data);
    final padding = (_block - data.length % _block) % _block;
    if (padding != 0) await file.writeFrom(Uint8List(padding));
  }

  Future<void> finish() async {
    await file.writeFrom(Uint8List(_block * 2));
    await file.flush();
  }

  Future<void> close() async {
    await file.close();
  }

  Uint8List _header(String name, int size) {
    final bytes = Uint8List(_block);
    _text(bytes, 0, name);
    _text(bytes, 100, '0000600');
    _text(bytes, 108, '0000000');
    _text(bytes, 116, '0000000');
    _text(bytes, 124, size.toRadixString(8).padLeft(11, '0'));
    _text(bytes, 136, '00000000000'); // Archive metadata only, not a frame time.
    bytes.fillRange(148, 156, 32);
    bytes[156] = 48; // Regular file.
    _text(bytes, 257, 'ustar');
    _text(bytes, 263, '00');
    _checksum(bytes);
    return bytes;
  }

  void _checksum(Uint8List bytes) {
    final sum = bytes.fold<int>(0, (total, value) => total + value);
    _text(bytes, 148, sum.toRadixString(8).padLeft(6, '0'));
    bytes[154] = 0;
  }

  void _text(Uint8List bytes, int offset, String value) {
    final encoded = ascii.encode(value);
    bytes.setRange(offset, offset + encoded.length, encoded);
  }
}
