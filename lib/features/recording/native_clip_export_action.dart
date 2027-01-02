import 'package:flutter/material.dart';

class NativeClipExportAction extends StatelessWidget {
  const NativeClipExportAction({
    super.key, required this.enabled, required this.busy, required this.onExport,
  });

  final bool enabled;
  final bool busy;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Save a copy of the collected video for independent timing checks. '
          'Choose a local document destination; the provider may sync the video.'),
      OutlinedButton.icon(
        onPressed: enabled && !busy ? onExport : null,
        icon: const Icon(Icons.save_alt),
        label: Text(busy ? 'Saving MP4…' : 'Save MP4 copy'),
      ),
    ],
  );
}
