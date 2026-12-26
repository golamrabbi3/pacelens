import 'package:flutter/material.dart';

import '../../domain/entities/manual_preview_point.dart';
import '../../domain/entities/preview_calibration.dart';
import '../../domain/entities/preview_frame_identity.dart';
import '../../domain/entities/preview_track.dart';
import '../../domain/entities/video_frame.dart';
import '../../domain/services/preview_continuity_gate.dart';
import '../../domain/services/preview_motion_candidates.dart';
import 'decoded_frame_preview.dart';
import 'motion_candidate_panel.dart';
import 'preview_tracking_proposal.dart';
import 'zoomable_frame_preview.dart';

class ManualPreviewPointEditor extends StatefulWidget {
  const ManualPreviewPointEditor({
    super.key,
    required this.metadata,
    required this.preview,
    required this.calibration,
    required this.track,
    required this.onSave,
    required this.onDelete,
    this.proposal,
    this.onSuggestNext,
    this.motionResult,
    this.onScanMotion,
    this.onSaveMotion,
  });

  final VideoMetadata metadata;
  final DecodedFramePreview preview;
  final PreviewCalibration calibration;
  final PreviewTrack track;
  final PreviewTrackWriteStatus Function(ManualPreviewPoint) onSave;
  final bool Function(PreviewFrameIdentity) onDelete;
  final PreviewTrackingProposal? proposal;
  final VoidCallback? onSuggestNext;
  final PreviewMotionResult? motionResult;
  final VoidCallback? onScanMotion;
  final PreviewTrackWriteStatus Function(ManualPreviewPoint)? onSaveMotion;

  @override
  State<ManualPreviewPointEditor> createState() => _ManualPreviewPointEditorState();
}

class _ManualPreviewPointEditorState extends State<ManualPreviewPointEditor> {
  Offset? _point;
  PreviewPointStatus _status = PreviewPointStatus.accepted;
  String? _message;
  bool _motionDraft = false;
  PreviewMotionRegion? _selectedRegion;

  PreviewFrameIdentity get _identity => widget.preview.frame.identity;
  ManualPreviewPoint? get _saved => widget.track.forFrame(_identity);

  bool get _conflicts =>
      widget.track.conflicts(_identity) ||
      (widget.calibration.timestamp == _identity.timestamp &&
          widget.calibration.frameIdentity != _identity);

  bool get _sameRaster => widget.calibration.frameIdentity.hasSameRaster(_identity);
  bool get _canEdit => _sameRaster && !_conflicts;

  PreviewMotionResult? get _visibleMotion =>
      _canEdit && _saved == null && widget.motionResult?.frame == _identity
          ? widget.motionResult : null;

  @override
  void initState() {
    super.initState();
    _point = _saved?.imagePoint ?? widget.proposal?.point;
    _status = _saved?.status ?? (widget.proposal == null
        ? PreviewPointStatus.accepted : PreviewPointStatus.uncertain);
  }

  @override
  void didUpdateWidget(covariant ManualPreviewPointEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final staleMotion = _motionDraft && !identical(oldWidget.motionResult, widget.motionResult);
    if (staleMotion || _saved != null) {
      _motionDraft = false;
      _selectedRegion = null;
    }
    if (_saved == null && (staleMotion || oldWidget.track.forFrame(_identity) != null ||
        (oldWidget.proposal != null && widget.proposal == null))) {
      _point = null;
      _status = PreviewPointStatus.accepted;
      _message = null;
    }
  }

  void _place(Offset point) {
    setState(() {
      _point = point;
      _message = null;
    });
  }

  void _chooseMotion(PreviewMotionRegion region) {
    if (!_canEdit || _saved != null || widget.motionResult?.frame != _identity ||
        widget.motionResult?.regions.contains(region) != true) return;
    setState(() {
      _point = region.centre;
      _status = PreviewPointStatus.uncertain;
      _motionDraft = true;
      _selectedRegion = region;
      _message = null;
    });
  }

  void _changeStatus(PreviewPointStatus? status) {
    if (status == null) return;
    setState(() {
      _status = status;
      _message = null;
    });
  }

  ManualPreviewPoint _draft() => ManualPreviewPoint.create(
    metadata: widget.metadata,
    frame: widget.preview.frame,
    imagePoint: _point!,
    status: _status,
  );

  void _save() {
    if (!_canEdit || _point == null) return;
    try {
      final save = _motionDraft ? widget.onSaveMotion : widget.onSave;
      final result = save?.call(_draft()) ?? PreviewTrackWriteStatus.staleSession;
      setState(() => _message = _writeMessage(result));
    } on FormatException {
      setState(() => _message = 'Point is outside the decoded preview.');
    }
  }

  void _delete() {
    if (!widget.onDelete(_identity)) {
      setState(() => _message = 'Point could not be deleted for this session.');
      return;
    }
    setState(() {
      _point = null;
      _motionDraft = false;
      _selectedRegion = null;
      _status = PreviewPointStatus.accepted;
      _message = 'Point deleted.';
    });
  }

  String _writeMessage(PreviewTrackWriteStatus status) => switch (status) {
    PreviewTrackWriteStatus.saved => 'Point saved for this actual preview.',
    PreviewTrackWriteStatus.staleSession => 'Video session changed. Reopen the video.',
    PreviewTrackWriteStatus.calibrationRequired => 'Save preview calibration first.',
    PreviewTrackWriteStatus.incompatibleRaster => 'Preview geometry or dimensions changed.',
    PreviewTrackWriteStatus.timestampConflict => 'Timestamp matches different imagery. Point not changed.',
    PreviewTrackWriteStatus.capacityReached => 'Point limit reached. Delete a saved point before adding more.',
  };

  Color get _markerColor => switch (_status) {
    PreviewPointStatus.accepted => Colors.lightGreenAccent,
    PreviewPointStatus.uncertain => Colors.amberAccent,
    PreviewPointStatus.rejected => Colors.redAccent,
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Tap the centre of the same moving object in each preview.'),
      if (widget.proposal != null && _saved == null)
        const Text('Suggested position — review or correct it before saving. Not accepted automatically.'),
      if (widget.proposal?.continuity?.status == PreviewContinuityStatus.consistent && _saved == null)
        const Text('Earlier reviewed patch and recent movement also agree (heuristics, not identity proof).'),
      if (widget.proposal?.continuity?.status == PreviewContinuityStatus.appearanceOnly && _saved == null)
        const Text('Appearance only; no adjacent reviewed movement history.'),
      if (!_sameRaster) const Text('Preview geometry or dimensions differ from calibration; editing is disabled.'),
      if (_conflicts) const Text('This timestamp returned different imagery; editing is disabled.'),
      ZoomableFramePreview(
        preview: widget.preview,
        objectPoint: _canEdit ? _point : null,
        objectColor: _markerColor,
        motionResult: _visibleMotion,
        selectedMotionRegion: _selectedRegion,
        onPoint: _canEdit ? _place : null,
      ),
      if (_canEdit) ...[
        if (_visibleMotion != null)
          MotionCandidatePanel(
            result: _visibleMotion!, selected: _selectedRegion, onChoose: _chooseMotion,
          ),
        if (_point == null && widget.onScanMotion != null && widget.proposal == null)
          OutlinedButton(onPressed: widget.onScanMotion, child: const Text('Find motion regions')),
        _reviewControls(),
        if (_message != null) Text(_message!),
      ],
    ],
  );

  Widget _reviewControls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DropdownButton<PreviewPointStatus>(
        value: _status,
        onChanged: _point == null ? null : _changeStatus,
        items: [
          for (final status in PreviewPointStatus.values)
            DropdownMenuItem(value: status, child: Text(status.name)),
        ],
      ),
      FilledButton(
        onPressed: _point == null ? null : _save,
        child: const Text('Save object point'),
      ),
      if (widget.onSuggestNext != null && _saved?.imagePoint == _point &&
          _status == PreviewPointStatus.accepted)
        OutlinedButton(
          onPressed: widget.onSuggestNext,
          child: const Text('Suggest on next sample'),
        ),
      if (_saved != null)
        OutlinedButton(
          onPressed: _delete,
          child: const Text('Delete saved point'),
        ),
    ],
  );
}
