import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/ride.dart';
import '../providers/cyclo.dart';
import '../services/gpx.dart';
import '../widgets/outdoor.dart';

class Routes extends StatefulWidget {
  const Routes({super.key});
  @override
  State<Routes> createState() => _RoutesState();
}

class _RoutesState extends State<Routes> {
  bool importing = false;
  @override
  Widget build(BuildContext context) {
    final app = context.watch<Cyclo>();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        FilledButton.icon(
          onPressed: importing
              ? null
              : () => perform(context, () async {
                  setState(() => importing = true);
                  try {
                    final result = await FilePicker.platform.pickFiles(
                      type: FileType.custom,
                      allowedExtensions: ['gpx'],
                    );
                    if (result == null) {
                      return;
                    }
                    final file = result.files.single;
                    if (file.size > 20 * 1024 * 1024) {
                      throw const FormatException('GPX limit is 20 MB');
                    }
                    final bytes =
                        file.bytes ?? await File(file.path!).readAsBytes();
                    await app.import(
                      bytes,
                      file.name.replaceFirst(
                        RegExp(r'\.gpx$', caseSensitive: false),
                        '',
                      ),
                    );
                  } finally {
                    if (mounted) {
                      setState(() => importing = false);
                    }
                  }
                }),
          icon: const Icon(LucideIcons.fileUp),
          label: Text(importing ? 'IMPORTING…' : 'IMPORT GPX FILE'),
        ),
        if (app.route != null)
          OutlinedButton(
            onPressed: () => perform(context, () => app.activate(null)),
            child: const Text('CANCEL ROUTE NAVIGATION'),
          ),
        if (app.routes.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text('No saved GPX routes', style: TextStyle(color: muted)),
          ),
        for (final route in app.routes)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Panel(
              child: Row(
                children: [
                  const Icon(LucideIcons.route, color: cyan),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          route.title,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${decimal(route.distance / 1000, 2)} km  ·  +${route.ascent.round()} m',
                          style: digits(13, muted),
                        ),
                      ],
                    ),
                  ),
                  if (app.route?.id == route.id)
                    const Tag('ACTIVE', green)
                  else
                    TextButton(
                      onPressed: () =>
                          perform(context, () => app.activate(route)),
                      child: const Text('NAVIGATE'),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class History extends StatelessWidget {
  const History({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<Cyclo>();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (app.rides.isEmpty)
          const Panel(
            child: Text(
              'Saved rides will appear here',
              style: TextStyle(color: muted),
            ),
          ),
        for (final ride in app.rides)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          ride.track.title,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      if (app.uploading(ride))
                        const Tag('UPLOADING…', amber)
                      else if (ride.activityId.isNotEmpty)
                        const Tag('STRAVA ✓', green)
                      else if (ride.uploadError.isNotEmpty)
                        const Tag('RETRY', red),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 14,
                    runSpacing: 5,
                    children: [
                      Text(
                        '${decimal(ride.distance / 1000, 2)} km',
                        style: digits(15),
                      ),
                      Text(clock(ride.seconds), style: digits(15)),
                      Text(
                        '${decimal(ride.avgSpeed)} km/h avg',
                        style: digits(14, muted),
                      ),
                      if (ride.avgHr > 0)
                        Text(
                          '${ride.avgHr.round()} bpm avg',
                          style: digits(14, red),
                        ),
                    ],
                  ),
                  if (ride.uploadError.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        errorText(ride.uploadError),
                        style: const TextStyle(color: amber),
                      ),
                    ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 8,
                    children: [
                      Builder(
                        builder: (buttonContext) => OutlinedButton.icon(
                          onPressed: ride.track.points.isEmpty
                              ? null
                              : () => perform(buttonContext, () async {
                                  final box =
                                      buttonContext.findRenderObject()!
                                          as RenderBox;
                                  await SharePlus.instance.share(
                                    ShareParams(
                                      files: [
                                        XFile.fromData(
                                          Uint8List.fromList(
                                            utf8.encode(Gpx.encode(ride.track)),
                                          ),
                                          mimeType: 'application/gpx+xml',
                                        ),
                                      ],
                                      fileNameOverrides: [
                                        'cyclo-${ride.track.id}.gpx',
                                      ],
                                      sharePositionOrigin:
                                          box.localToGlobal(Offset.zero) &
                                          box.size,
                                    ),
                                  );
                                }),
                          icon: const Icon(LucideIcons.share2, size: 16),
                          label: const Text('GPX'),
                        ),
                      ),
                      if (ride.activityId.isEmpty)
                        TextButton.icon(
                          onPressed:
                              app.uploading(ride) ||
                                  ride.track.points.length < 2
                              ? null
                              : () => perform(context, () => app.upload(ride)),
                          icon: const Icon(
                            LucideIcons.uploadCloud,
                            size: 16,
                            color: orange,
                          ),
                          label: const Text('UPLOAD'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
