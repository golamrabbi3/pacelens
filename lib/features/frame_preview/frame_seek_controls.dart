import 'package:flutter/material.dart';

String previewTimeLabel(Duration time) =>
    (time.inMicroseconds / 1000).toStringAsFixed(3);

Duration? parsePreviewTime(String text, Duration duration) {
  final milliseconds = double.tryParse(text.trim());
  if (milliseconds == null ||
      !milliseconds.isFinite ||
      milliseconds < 0 ||
      milliseconds >= duration.inMicroseconds / 1000) {
    return null;
  }
  final target = Duration(microseconds: (milliseconds * 1000).round());
  return target < duration ? target : null;
}

class FrameSeekControls extends StatefulWidget {
  const FrameSeekControls({
    super.key,
    required this.duration,
    required this.isBusy,
    required this.onSeek,
    this.requestedTime = Duration.zero,
    this.seekRevision = 0,
  });

  final Duration duration;
  final bool isBusy;
  final ValueChanged<Duration> onSeek;
  final Duration requestedTime;
  final int seekRevision;

  @override
  State<FrameSeekControls> createState() => _FrameSeekControlsState();
}

class _FrameSeekControlsState extends State<FrameSeekControls> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: previewTimeLabel(widget.requestedTime));
  }

  @override
  void didUpdateWidget(covariant FrameSeekControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.requestedTime != widget.requestedTime ||
        oldWidget.seekRevision != widget.seekRevision) {
      _controller.text = previewTimeLabel(widget.requestedTime);
    }
  }

  Duration? get _target => parsePreviewTime(_controller.text, widget.duration);
  int get _maxUs => widget.duration.inMicroseconds - 1;

  double get _fraction => _maxUs <= 0
      ? 0
      : ((_target?.inMicroseconds ?? 0) / _maxUs).clamp(0.0, 1.0).toDouble();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _slide(double fraction) {
    final target = Duration(microseconds: (fraction * _maxUs).round());
    setState(() => _controller.text = previewTimeLabel(target));
  }

  @override
  Widget build(BuildContext context) {
    final target = _target;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _controller,
          enabled: !widget.isBusy,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Seek time (ms)',
            helperText: 'Video duration: ${previewTimeLabel(widget.duration)} ms',
            errorText: target == null ? 'Choose a time inside the video.' : null,
          ),
        ),
        Slider(
          value: _fraction,
          onChanged: widget.isBusy || _maxUs <= 0 ? null : _slide,
        ),
        FilledButton.icon(
          onPressed: widget.isBusy || target == null
              ? null
              : () => widget.onSeek(target),
          icon: const Icon(Icons.image_search),
          label: const Text('Load selected time'),
        ),
      ],
    );
  }
}
