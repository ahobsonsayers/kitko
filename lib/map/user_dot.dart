import 'package:flutter/material.dart';

/// The user's position on the map: a dot, no accuracy circle.
class UserDot extends StatelessWidget {
  const UserDot({super.key});

  static const _blue = Color(0xFF1E88E5);

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        key: const ValueKey('user-dot'),
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          color: _blue,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3)],
        ),
      ),
    );
  }
}
