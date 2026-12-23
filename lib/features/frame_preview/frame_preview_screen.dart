import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/platform_providers.dart';
import '../../domain/entities/preview_calibration.dart';
import '../../domain/entities/video_frame.dart';
import '../analysis/analysis_controller.dart';
import 'decoded_frame_preview.dart';
import 'frame_preview_session.dart';
import 'frame_seek_controls.dart';
import 'preview_calibration_editor.dart';

class FramePreviewScreen extends ConsumerStatefulWidget {
  const FramePreviewScreen({super.key, required this.metadata});

  final VideoMetadata metadata;

  @override
  ConsumerState<FramePreviewScreen> createState() => _FramePreviewScreenState();
}

class _FramePreviewScreenState extends ConsumerState<FramePreviewScreen> {
  late final FramePreviewSession _session;

  @override
  void initState() {
    super.initState();
    _session = FramePreviewSession(
      metadata: widget.metadata,
      source: ref.read(selectedVideoFrameSourceProvider),
    );
    unawaited(_session.seek(Duration.zero));
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  bool _save(PreviewCalibration draft) => ref
      .read(analysisWorkflowProvider.notifier)
      .storePreviewCalibration(widget.metadata, draft);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Video preview & calibration')),
    body: ListenableBuilder(
      listenable: _session,
      builder: (context, _) => _content(),
    ),
  );

  Widget _content() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      const Text(
        'Experimental preview only. Native timing and orientation still need '
        'device validation. Calibration is retained in preview pixels; '
        'no speed is calculated.',
      ),
      const SizedBox(height: 12),
      FrameSeekControls(
        duration: widget.metadata.duration,
        isBusy: _session.isBusy,
        onSeek: (target) => unawaited(_session.seek(target)),
      ),
      const SizedBox(height: 12),
      if (_session.isBusy) const LinearProgressIndicator(),
      if (_session.error != null) Text(_session.error!),
      if (_session.preview != null) _loaded(_session.preview!),
    ],
  );

  Widget _loaded(DecodedFramePreview preview) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Requested: ${previewTimeLabel(_session.requestedTime)} ms'),
      Text('Decoded frame: ${previewTimeLabel(preview.frame.timestamp)} ms'),
      Text('Preview: ${preview.frame.width} × ${preview.frame.height} px'),
      const SizedBox(height: 12),
      PreviewCalibrationEditor(
        key: ObjectKey(preview),
        metadata: widget.metadata,
        preview: preview,
        saved: ref.read(analysisWorkflowProvider).previewCalibration,
        onSave: _save,
      ),
    ],
  );
}
