import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens [url] in another app, or shows [failure] when that is not possible.
Future<void> openExternalUrl(
  BuildContext context,
  Uri url, {
  Future<bool> Function(Uri url)? open,
  String failure = 'Could not open the link',
}) async {
  final launcher =
      open ??
      (Uri target) => launchUrl(target, mode: LaunchMode.externalApplication);
  bool opened;
  try {
    opened = await launcher(url);
  } on Exception {
    opened = false;
  }
  if (opened || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failure)));
}
