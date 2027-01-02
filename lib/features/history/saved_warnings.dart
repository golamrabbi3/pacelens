import 'package:flutter/material.dart';

class SavedWarnings extends StatelessWidget {
  const SavedWarnings({super.key, required this.warnings});

  final List<String> warnings;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Saved warnings', style: Theme.of(context).textTheme.titleMedium),
      if (warnings.isEmpty) const Text('No saved warnings.'),
      for (final warning in warnings)
        ListTile(leading: const Icon(Icons.warning_amber), title: Text(warning)),
    ],
  );
}
