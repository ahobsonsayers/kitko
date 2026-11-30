import 'package:flutter/material.dart';

import '../map/cache_pin.dart';
import 'session_store.dart';

typedef LoginBuilder = Widget Function(
  BuildContext context,
  SessionStore session,
  VoidCallback onLoggedIn,
);

/// Boot screen shown when no session exists: app name + a button that opens
/// the geocaching.com login WebView on demand.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({
    super.key,
    required this.sessionStore,
    required this.onLoggedIn,
    required this.loginBuilder,
  });

  final SessionStore sessionStore;
  final VoidCallback onLoggedIn;
  final LoginBuilder loginBuilder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const PinMark(),
            const SizedBox(height: 24),
            Transform.rotate(
              angle: -0.08,
              child: Text(
                'Gotta\u2019 Cache \u2019em All!',
                style:
                    Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontStyle: FontStyle.italic,
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).colorScheme.primary,
                    ) ??
                    const TextStyle(fontSize: 28),
              ),
            ),
            const SizedBox(height: 8),
            Text('Geocache', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 32),
            FilledButton.icon(
              icon: const Icon(Icons.map_outlined),
              label: const Text('Log in to Geocaching'),
              onPressed: () => _openLogin(context),
            ),
          ],
        ),
      ),
    );
  }

  void _openLogin(BuildContext context) {
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) =>
                loginBuilder(context, sessionStore, () => _finish(context)),
          ),
        )
        .ignore();
  }

  void _finish(BuildContext context) {
    Navigator.of(context, rootNavigator: true).pop();
    onLoggedIn();
  }
}
