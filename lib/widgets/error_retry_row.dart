import 'package:flutter/material.dart';

/// An inline error with Retry and an optional dismiss action.
class ErrorRetryRow extends StatelessWidget {
  const ErrorRetryRow({
    super.key,
    required this.message,
    required this.onRetry,
    this.onDismiss,
    this.dismissKey,
    this.padding = const EdgeInsets.fromLTRB(16, 4, 8, 4),
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onDismiss;
  final Key? dismissKey;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
          if (onDismiss != null)
            IconButton(
              key: dismissKey,
              tooltip: 'Dismiss',
              onPressed: onDismiss,
              icon: const Icon(Icons.close),
            ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}
