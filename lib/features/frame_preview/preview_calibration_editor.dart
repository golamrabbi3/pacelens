import 'package:flutter/material.dart';

import '../../domain/entities/preview_calibration.dart';
import '../../domain/entities/video_frame.dart';
import 'decoded_frame_preview.dart';
import 'zoomable_frame_preview.dart';

enum _Endpoint { a, b }

class PreviewCalibrationEditor extends StatefulWidget {
  const PreviewCalibrationEditor({
    super.key,
    required this.metadata,
    required this.preview,
    required this.onSave,
    this.saved,
  });

  final VideoMetadata metadata;
  final DecodedFramePreview preview;
  final PreviewCalibration? saved;
  final bool Function(PreviewCalibration) onSave;

  @override
  State<PreviewCalibrationEditor> createState() => _PreviewCalibrationEditorState();
}

class _PreviewCalibrationEditorState extends State<PreviewCalibrationEditor> {
  Offset? _pointA;
  Offset? _pointB;
  _Endpoint _endpoint = _Endpoint.a;
  late final TextEditingController _distance;
  String? _message;
  PreviewCalibration? _lastSavedDraft;

  @override
  void initState() {
    super.initState();
    _distance = TextEditingController();
    _loadSaved();
  }

  @override
  void didUpdateWidget(covariant PreviewCalibrationEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changedFrame = !identical(oldWidget.metadata, widget.metadata) ||
        oldWidget.preview.frame.identity != widget.preview.frame.identity;
    if (!changedFrame && identical(oldWidget.saved, widget.saved)) return;
    if (changedFrame || _lastSavedDraft == null || !identical(widget.saved, _lastSavedDraft)) {
      _loadSaved();
    }
    _lastSavedDraft = null;
  }

  void _loadSaved() {
    final saved = widget.saved;
    final calibration = saved != null &&
            saved.matches(widget.metadata, widget.preview.frame)
        ? saved.calibration
        : null;
    _pointA = calibration?.pointA;
    _pointB = calibration?.pointB;
    _distance.text = calibration?.knownDistanceMetres.toString() ?? '';
    _endpoint = _Endpoint.a;
    _message = null;
  }

  @override
  void dispose() {
    _distance.dispose();
    super.dispose();
  }

  void _place(Offset point) {
    setState(() {
      if (_endpoint == _Endpoint.a) {
        _pointA = point;
        _endpoint = _Endpoint.b;
      } else {
        _pointB = point;
      }
      _message = null;
    });
  }

  void _clear() {
    setState(() {
      _pointA = null;
      _pointB = null;
      _endpoint = _Endpoint.a;
      _message = null;
    });
  }

  void _save() {
    try {
      final draft = _createDraft();
      final saved = widget.onSave(draft);
      if (saved) _lastSavedDraft = draft;
      setState(() {
        _message = saved
            ? 'Preview calibration saved for this video session.'
            : 'Calibration conflicts with this session or its saved points. Reopen the video if needed.';
      });
    } catch (_) {
      setState(() {
        _message = 'Use two distinct, well-separated points and a positive measured distance.';
      });
    }
  }

  PreviewCalibration _createDraft() => PreviewCalibration.create(
    metadata: widget.metadata,
    frame: widget.preview.frame,
    pointA: _pointA!,
    pointB: _pointB!,
    knownDistanceMetres: double.tryParse(_distance.text) ?? 0,
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Mark two points on a measured distance parallel to the motion path. '
        'Use a stationary side-on camera.',
      ),
      _endpointControls(),
      ZoomableFramePreview(
        preview: widget.preview,
        pointA: _pointA,
        pointB: _pointB,
        onPoint: _place,
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _distance,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => setState(() => _message = null),
        decoration: const InputDecoration(labelText: 'Known distance (metres)'),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: _pointA == null || _pointB == null ? null : _save,
        child: const Text('Save preview calibration'),
      ),
      if (_message != null) Text(_message!),
    ],
  );

  Widget _endpointControls() => Wrap(
    spacing: 8,
    children: [
      _endpointChip(_Endpoint.a, 'Point A', _pointA),
      _endpointChip(_Endpoint.b, 'Point B', _pointB),
      TextButton(onPressed: _clear, child: const Text('Reset editor points')),
    ],
  );

  Widget _endpointChip(_Endpoint endpoint, String label, Offset? point) {
    return ChoiceChip(
      avatar: Icon(
        Icons.circle,
        size: 14,
        color: endpoint == _Endpoint.a ? Colors.cyanAccent : Colors.amberAccent,
      ),
      label: Text(point == null ? label : '$label placed'),
      selected: _endpoint == endpoint,
      onSelected: (_) => setState(() => _endpoint = endpoint),
    );
  }
}
