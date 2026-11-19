import 'dart:convert';
import 'package:latlong2/latlong.dart';
import 'package:xml/xml.dart';
import '../models/ride.dart';

class Gpx {
  static RouteTrack parse(List<int> bytes, String fallback) {
    final root = XmlDocument.parse(utf8.decode(bytes)).rootElement;
    if (root.name.local != 'gpx') {
      throw const FormatException('File is not GPX');
    }
    Iterable<XmlElement> children(XmlElement e, String name) =>
        e.childElements.where((c) => c.name.local == name);
    String? value(XmlElement e, String name) =>
        children(e, name).firstOrNull?.innerText.trim();
    final tracks = children(root, 'trk').toList(),
        routes = children(root, 'rte').toList();
    final groups = tracks
        .expand((t) => children(t, 'trkseg').map((s) => children(s, 'trkpt')))
        .toList();
    if (groups.every((g) => g.isEmpty)) {
      groups.addAll(routes.map((r) => children(r, 'rtept')));
    }
    final points = <TrackPoint>[];
    for (final (index, group) in groups.indexed) {
      for (final node in group) {
        final lat = double.tryParse(node.getAttribute('lat') ?? '');
        final lon = double.tryParse(node.getAttribute('lon') ?? '');
        if (lat == null ||
            lon == null ||
            !lat.isFinite ||
            !lon.isFinite ||
            lat.abs() > 90 ||
            lon.abs() > 180) {
          throw const FormatException('Invalid GPX coordinates');
        }
        final altitude = double.tryParse(value(node, 'ele') ?? '');
        points.add(
          TrackPoint(
            LatLng(lat, lon),
            altitude?.isFinite == true ? altitude : null,
            time: DateTime.tryParse(value(node, 'time') ?? ''),
            segment: index,
            hr: int.tryParse(
              node.descendants
                      .whereType<XmlElement>()
                      .where((n) => n.name.local == 'hr')
                      .firstOrNull
                      ?.innerText ??
                  '',
            ),
          ),
        );
      }
    }
    if (!points.indexed
        .skip(1)
        .any((entry) => points[entry.$1 - 1].segment == entry.$2.segment)) {
      throw const FormatException(
        'GPX needs at least two points in one segment',
      );
    }
    final named = (tracks + routes).firstOrNull;
    final name = named == null ? null : value(named, 'name');
    return RouteTrack(
      DateTime.now().microsecondsSinceEpoch.toString(),
      name == null || name.isEmpty ? fallback : name,
      points,
    );
  }

  static String encode(RouteTrack track) {
    final b = XmlBuilder()..processing('xml', 'version="1.0" encoding="UTF-8"');
    final segments = <int, List<TrackPoint>>{};
    for (final p in track.points) {
      segments.putIfAbsent(p.segment, () => []).add(p);
    }
    b.element(
      'gpx',
      attributes: {
        'xmlns': 'http://www.topografix.com/GPX/1/1',
        'xmlns:gpxtpx':
            'http://www.garmin.com/xmlschemas/TrackPointExtension/v1',
        'version': '1.1',
        'creator': 'CYCLO PRO',
      },
      nest: () {
        b.element(
          'trk',
          nest: () {
            b.element('name', nest: track.title);
            b.element('type', nest: 'cycling');
            for (final points in segments.values) {
              b.element(
                'trkseg',
                nest: () {
                  for (final p in points) {
                    b.element(
                      'trkpt',
                      attributes: {
                        'lat': p.location.latitude.toStringAsFixed(8),
                        'lon': p.location.longitude.toStringAsFixed(8),
                      },
                      nest: () {
                        if (p.elevation != null) {
                          b.element(
                            'ele',
                            nest: p.elevation!.toStringAsFixed(2),
                          );
                        }
                        if (p.time != null) {
                          b.element(
                            'time',
                            nest: p.time!.toUtc().toIso8601String(),
                          );
                        }
                        if (p.hr != null) {
                          b.element(
                            'extensions',
                            nest: () {
                              b.element(
                                'gpxtpx:TrackPointExtension',
                                nest: () => b.element('gpxtpx:hr', nest: p.hr),
                              );
                            },
                          );
                        }
                      },
                    );
                  }
                },
              );
            }
          },
        );
      },
    );
    return b.buildDocument().toXmlString(pretty: true);
  }
}
