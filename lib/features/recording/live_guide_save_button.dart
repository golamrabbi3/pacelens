import 'package:flutter/material.dart';

import '../../domain/entities/live_guide_result_record.dart';

enum _SaveState { ready, saving, saved, failed }

/// Explicit, retryable local write. A new result must have a different key.
class LiveGuideSaveButton extends StatefulWidget {
  const LiveGuideSaveButton({
    super.key,
    required this.record,
    required this.onSave,
  });

  final LiveGuideResultRecord record;
  final Future<void> Function(LiveGuideResultRecord) onSave;

  @override
  State<LiveGuideSaveButton> createState() => _LiveGuideSaveButtonState();
}

class _LiveGuideSaveButtonState extends State<LiveGuideSaveButton>
    with AutomaticKeepAliveClientMixin<LiveGuideSaveButton> {
  // RecordingScreen uses a lazy ListView; keep this attempt's state on scroll.
  @override
  bool get wantKeepAlive => true;

  _SaveState _state = _SaveState.ready;

  bool get _canSave => _state == _SaveState.ready || _state == _SaveState.failed;

  Future<void> _save() async {
    if (!_canSave) return;
    setState(() => _state = _SaveState.saving);
    try {
      await widget.onSave(widget.record);
      _finish(_SaveState.saved);
    } catch (_) {
      _finish(_SaveState.failed);
    }
  }

  void _finish(_SaveState state) {
    if (mounted) setState(() => _state = state);
  }

  String get _label => switch (_state) {
    _SaveState.ready => 'Save live result locally',
    _SaveState.saving => 'Saving live result...',
    _SaveState.saved => 'Live result saved',
    _SaveState.failed => 'Retry saving live result',
  };

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: _canSave ? _save : null,
          icon: const Icon(Icons.save_outlined),
          label: Text(_label),
        ),
        if (_state == _SaveState.failed)
          const Text('Could not save the live result. Retry to keep it locally.'),
      ],
    );
  }
}
