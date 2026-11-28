import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Pushes the credit page.
void showAbout(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const AboutScreen()));

/// Where the map's credit leads: who the data belongs to, and every licence.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  static final _copyright = Uri.parse(
    'https://www.openstreetmap.org/copyright',
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.map_outlined),
            title: const Text('Map data'),
            subtitle: const Text(
              '© OpenStreetMap contributors, under the ODbL',
            ),
            onTap: () =>
                launchUrl(_copyright, mode: LaunchMode.externalApplication),
          ),
          ListTile(
            leading: const Icon(Icons.gavel_outlined),
            title: const Text('Licences'),
            subtitle: const Text(
              'Flutter and every package the app is built on',
            ),
            onTap: () =>
                showLicensePage(context: context, applicationName: 'geocache'),
          ),
        ],
      ),
    );
  }
}
