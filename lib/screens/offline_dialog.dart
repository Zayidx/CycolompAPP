import 'package:material_ui/material_ui.dart';

Future<(String, String)?> offlineSourceDialog(BuildContext context) =>
    showDialog<(String, String)>(
      context: context,
      builder: (_) => const _OfflineSource(),
    );

class _OfflineSource extends StatefulWidget {
  const _OfflineSource();
  @override
  State<_OfflineSource> createState() => _OfflineSourceState();
}

class _OfflineSourceState extends State<_OfflineSource> {
  String url = const String.fromEnvironment('OFFLINE_TILE_URL');
  String attribution = const String.fromEnvironment('OFFLINE_TILE_ATTRIBUTION');

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Download route map'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Use a raster XYZ source that allows offline downloads. The app saves the corridor around this GPX at zoom 12–15.',
          ),
          const SizedBox(height: 10),
          TextFormField(
            initialValue: url,
            onChanged: (v) => url = v,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'HTTPS XYZ URL',
              hintText: 'https://tiles.example.com/{z}/{x}/{y}.png',
            ),
          ),
          TextFormField(
            initialValue: attribution,
            onChanged: (v) => attribution = v,
            decoration: const InputDecoration(labelText: 'Map attribution'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('CANCEL'),
      ),
      FilledButton(
        onPressed: () =>
            Navigator.pop(context, (url.trim(), attribution.trim())),
        child: const Text('DOWNLOAD'),
      ),
    ],
  );
}
