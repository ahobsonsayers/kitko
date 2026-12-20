import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Pushes the licences and copyright page.
void showLicences(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const LicencesScreen()));

/// The map's attribution and every open source licence the app is built on.
class LicencesScreen extends StatelessWidget {
  const LicencesScreen({super.key});

  static final _copyright = Uri.parse(
    'https://www.openstreetmap.org/copyright',
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Licences & copyright')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.map_outlined),
            title: const Text('Map data'),
            subtitle: const Text(
              'Map tiles by OpenFreeMap · © OpenMapTiles · '
              '© OpenStreetMap contributors, under the ODbL',
            ),
            trailing: const Icon(Icons.open_in_new),
            onTap: () =>
                launchUrl(_copyright, mode: LaunchMode.externalApplication),
          ),
          ListTile(
            leading: const Icon(Icons.gavel_outlined),
            title: const Text('Open source licences'),
            subtitle: const Text(
              'Flutter and every package the app is built on',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                showLicensePage(context: context, applicationName: 'geocache'),
          ),
        ],
      ),
    );
  }
}
