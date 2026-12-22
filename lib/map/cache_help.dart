import 'package:flutter/material.dart';
import 'package:geocache/widgets/compact_dialog.dart';

/// A small help affordance for a jargon-laden heading.
///
/// Material's outline question mark, not Phosphor's filled one: that glyph is
/// already the mystery-cache type on the map.
class CacheHelpButton extends StatelessWidget {
  const CacheHelpButton({super.key, required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.help_outline),
      tooltip: 'About $title',
      onPressed: () => showDialog<void>(
        context: context,
        builder: (context) => CompactDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }
}
