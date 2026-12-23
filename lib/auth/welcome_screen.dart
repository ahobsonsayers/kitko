import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../map/cache_pin.dart';
import 'session_store.dart';

typedef LoginBuilder = Widget Function(
  BuildContext context,
  SessionStore session,
  VoidCallback onLoggedIn,
);

/// Boot screen shown when no session exists: app mark, name + joke, and the
/// button that opens the geocaching.com login WebView on demand.
class WelcomeScreen extends StatefulWidget {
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
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance;
  late final CurvedAnimation _markFade;
  late final CurvedAnimation _markScale;
  late final CurvedAnimation _name;
  late final CurvedAnimation _headline;
  late final CurvedAnimation _button;
  late final CurvedAnimation _footer;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    _markFade = _curve(0, 0.22);
    _markScale = _curve(0, 0.5, Curves.easeOutBack);
    _name = _curve(0.12, 0.45);
    _headline = _curve(0.24, 0.62);
    _button = _curve(0.4, 0.8);
    _footer = _curve(0.55, 0.9);
  }

  CurvedAnimation _curve(
    double begin,
    double end, [
    Curve curve = Curves.easeOutCubic,
  ]) => CurvedAnimation(
    parent: _entrance,
    curve: Interval(begin, end, curve: curve),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _entrance.value = 1;
    } else {
      _entrance.forward();
    }
  }

  @override
  void dispose() {
    _markFade.dispose();
    _markScale.dispose();
    _name.dispose();
    _headline.dispose();
    _button.dispose();
    _footer.dispose();
    _entrance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final headline = theme.textTheme.headlineMedium ?? const TextStyle();

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    children: [
                      const Spacer(flex: 3),
                      _rise(
                        _name,
                        Text(
                          'Kitko',
                          style: theme.textTheme.displayLarge?.copyWith(
                            fontFamily: 'StardosStencil',
                            color: scheme.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      FadeTransition(
                        key: const ValueKey('welcome-mark'),
                        opacity: _markFade,
                        child: ScaleTransition(
                          scale: Tween(
                            begin: 0.5,
                            end: 1.0,
                          ).animate(_markScale),
                          child: PinMark(
                            height: 196,
                            color: const Color(0xFFD32F2F),
                            child: SvgPicture.asset(
                              'assets/branding/logo_mark.svg',
                              fit: BoxFit.contain,
                              semanticsLabel: 'Kitko logo',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      _rise(
                        _headline,
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Transform.rotate(
                            angle: -0.06,
                            child: Text(
                              'Gotta Cache \u2019em All!',
                              textAlign: TextAlign.center,
                              style: headline.copyWith(
                                fontStyle: FontStyle.italic,
                                fontWeight: FontWeight.w800,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const Spacer(flex: 3),
                      _rise(
                        _button,
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                              iconSize: 22,
                            ),
                            icon: const Icon(Icons.map_outlined),
                            label: const Text('Log in to Geocaching'),
                            onPressed: () => _openLogin(context),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      FadeTransition(
                        opacity: _footer,
                        child: Text(
                          'Not affiliated with or endorsed by Groundspeak, Inc.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _rise(Animation<double> animation, Widget child) {
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.3),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    );
  }

  void _openLogin(BuildContext context) {
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => widget.loginBuilder(
              context,
              widget.sessionStore,
              () => _finish(context),
            ),
          ),
        )
        .ignore();
  }

  void _finish(BuildContext context) {
    Navigator.of(context, rootNavigator: true).pop();
    widget.onLoggedIn();
  }
}
