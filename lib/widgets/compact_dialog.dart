import 'package:flutter/material.dart';

/// A short dialog whose padding and title fit brief notices and pickers.
class CompactDialog extends StatelessWidget {
  const CompactDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
    this.actionsAlignment,
    this.insetPadding,
    this.horizontalPadding = 12,
    this.contentTextStyle,
    this.maxWidth = 320,
  });

  final Widget title;
  final Widget content;
  final List<Widget> actions;
  final MainAxisAlignment? actionsAlignment;
  final EdgeInsets? insetPadding;
  final double horizontalPadding;
  final TextStyle? contentTextStyle;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      insetPadding: insetPadding,
      constraints: BoxConstraints(minWidth: 280, maxWidth: maxWidth),
      actionsAlignment: actionsAlignment,
      titlePadding: EdgeInsets.fromLTRB(
        horizontalPadding,
        12,
        horizontalPadding,
        0,
      ),
      contentPadding: EdgeInsets.fromLTRB(
        horizontalPadding,
        4,
        horizontalPadding,
        4,
      ),
      actionsPadding: EdgeInsets.fromLTRB(
        horizontalPadding,
        0,
        horizontalPadding,
        4,
      ),
      titleTextStyle: theme.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      contentTextStyle: contentTextStyle ?? theme.textTheme.bodyMedium,
      title: title,
      content: content,
      actions: actions,
    );
  }
}
