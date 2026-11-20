import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/ride.dart';

typedef OfflineTile = (int z, int x, int y);
const offlineMinZoom = 12;
const offlineMaxZoom = 15;
const offlineTileLimit = 2200;

Set<OfflineTile> routeTiles(RouteTrack route) {
  final result = <OfflineTile>{};
  for (var z = offlineMinZoom; z <= offlineMaxZoom; z++) {
    final n = 1 << z;
    Point<double>? previous;
    int? segment;
    for (final point in route.points) {
      final lat =
          point.location.latitude.clamp(-85.05112878, 85.05112878) * pi / 180;
      final current = Point(
        (point.location.longitude + 180) / 360 * n,
        (1 - log(tan(lat) + 1 / cos(lat)) / pi) / 2 * n,
      );
      final start = segment == point.segment ? previous ?? current : current;
      var dx = current.x - start.x;
      if (dx.abs() > n / 2) dx -= n * dx.sign;
      final dy = current.y - start.y;
      final steps = max(1, (2 * max(dx.abs(), dy.abs())).ceil());
      for (var i = 0; i <= steps; i++) {
        final x = (start.x + dx * i / steps).floor();
        final y = (start.y + dy * i / steps).floor();
        for (var oy = -1; oy <= 1; oy++) {
          if (y + oy < 0 || y + oy >= n) continue;
          for (var ox = -1; ox <= 1; ox++) {
            result.add((z, (x + ox) % n, y + oy));
          }
        }
        if (result.length > offlineTileLimit) {
          throw StateError(
            'Offline area is too large. Import a shorter GPX segment.',
          );
        }
      }
      previous = current;
      segment = point.segment;
    }
  }
  return result;
}

class OfflineMap {
  final Directory folder;
  final String attribution;
  final int minZoom, maxZoom;
  const OfflineMap(this.folder, this.attribution, this.minZoom, this.maxZoom);
  String get template => p.join(folder.path, '{z}', '{x}', '{y}.tile');
}

class OfflineMaps {
  late final Future<Directory> _root = getDatabasesPath().then(
    (path) => Directory(p.join(path, 'route_maps')).create(recursive: true),
  );
  Future<Directory> _folder(String id) async =>
      Directory(p.join((await _root).path, id));
  Future<OfflineMap?> load(String id) async {
    final dir = await _folder(id);
    final info = File(p.join(dir.path, 'complete.json'));
    if (!await info.exists()) {
      await _removeFolder(Directory('${dir.path}.partial'));
      return null;
    }
    final json = jsonDecode(await info.readAsString()) as Map<String, dynamic>;
    return OfflineMap(
      dir,
      json['attribution'] as String,
      json['minZoom'] as int? ?? offlineMinZoom,
      json['maxZoom'] as int? ?? offlineMaxZoom,
    );
  }

  static Uri _tileUrl(String template, OfflineTile tile) {
    final (z, x, y) = tile;
    return Uri.parse(
      template
          .replaceAll('{z}', '$z')
          .replaceAll('{x}', '$x')
          .replaceAll('{y}', '$y'),
    );
  }

  Future<OfflineMap> download(
    RouteTrack route,
    String template,
    String attribution,
    void Function(int, int) progress,
  ) async {
    if (!['{z}', '{x}', '{y}'].every(template.contains) ||
        attribution.trim().isEmpty) {
      throw const FormatException(
        'Enter an XYZ URL with {z}, {x}, {y}, and map attribution.',
      );
    }
    final probe = _tileUrl(template, (12, 0, 0));
    if (probe.scheme != 'https' ||
        probe.host.isEmpty ||
        probe.host == 'openstreetmap.org' ||
        probe.host.endsWith('.openstreetmap.org') ||
        probe.host == 'arcgisonline.com' ||
        probe.host.endsWith('.arcgisonline.com')) {
      throw const FormatException(
        'Use an HTTPS raster tile source that permits offline downloads.',
      );
    }
    final client = http.Client();
    try {
      return await _store(route, attribution, progress, (tile) async {
        final request = http.Request('GET', _tileUrl(template, tile))
          ..followRedirects = false
          ..headers['User-Agent'] = 'CYCLO PRO (id.cyclopro.cyclo_pro)';
        final response = await client
            .send(request)
            .timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) {
          throw StateError('Tile server returned HTTP ${response.statusCode}.');
        }
        final mime = response.headers['content-type']
            ?.split(';')
            .first
            .toLowerCase();
        if (!['image/png', 'image/jpeg', 'image/webp'].contains(mime)) {
          throw StateError(
            'Offline maps require PNG, JPEG or WebP raster tiles.',
          );
        }
        final buffer = <int>[];
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 20),
        )) {
          if (buffer.length + chunk.length > 2 * 1024 * 1024) {
            throw StateError('A map tile exceeded 2 MB.');
          }
          buffer.addAll(chunk);
        }
        return buffer;
      });
    } finally {
      client.close();
    }
  }

  Future<OfflineMap> importMbtiles(
    RouteTrack route,
    String path,
    void Function(int, int) progress,
  ) async {
    final db = await openDatabase(path, readOnly: true, singleInstance: false);
    try {
      final rows = await db.query('metadata');
      final meta = {for (final row in rows) row['name']: row['value']};
      if (!['png', 'jpg', 'jpeg', 'webp'].contains(meta['format'])) {
        throw const FormatException(
          'Select a raster MBTiles file (PNG, JPG, WebP).',
        );
      }
      final credit = (meta['attribution'] ?? meta['name'] ?? 'Local MBTiles')
          .toString()
          .replaceAll(RegExp(r'<[^>]*>'), '')
          .trim();
      return await _store(route, credit, progress, (tile) async {
        final (z, x, y) = tile;
        final rows = await db.query(
          'tiles',
          columns: ['tile_data'],
          where: 'zoom_level = ? AND tile_column = ? AND tile_row = ?',
          whereArgs: [z, x, (1 << z) - 1 - y],
          limit: 1,
        );
        return rows.isEmpty ? null : rows.single['tile_data'] as List<int>;
      });
    } finally {
      await db.close();
    }
  }

  Future<OfflineMap> _store(
    RouteTrack route,
    String attribution,
    void Function(int, int) progress,
    Future<List<int>?> Function(OfflineTile) read,
  ) async {
    final tiles = routeTiles(route);
    final dir = await _folder(route.id);
    final work = Directory('${dir.path}.partial');
    await _removeFolder(work);
    await work.create(recursive: true);
    var count = 0, bytes = 0;
    final zooms = <int>{};
    try {
      for (final tile in tiles) {
        final (z, x, y) = tile;
        final buffer = await read(tile);
        if (buffer != null) {
          if (buffer.isEmpty || buffer.length > 2 * 1024 * 1024) {
            throw const FormatException('Invalid raster tile size.');
          }
          bytes += buffer.length;
          if (bytes > 150 * 1024 * 1024) {
            throw StateError('Offline map exceeded 150 MB.');
          }
          final file = File(p.join(work.path, '$z', '$x', '$y.tile'));
          await file.parent.create(recursive: true);
          await file.writeAsBytes(buffer);
          zooms.add(z);
        }
        progress(++count, tiles.length);
      }
      if (zooms.isEmpty) {
        throw const FormatException(
          'No map tiles overlap this route at zoom 12–15.',
        );
      }
      final minZoom = zooms.reduce(min), maxZoom = zooms.reduce(max);
      await File(p.join(work.path, 'complete.json')).writeAsString(
        jsonEncode({
          'attribution': attribution,
          'minZoom': minZoom,
          'maxZoom': maxZoom,
        }),
      );
      await work.rename(dir.path);
      return OfflineMap(dir, attribution, minZoom, maxZoom);
    } finally {
      await _removeFolder(work);
    }
  }

  Future<void> remove(String id) async => _removeFolder(await _folder(id));
  Future<void> _removeFolder(Directory dir) async {
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}

class LocalMapTiles extends TileProvider {
  static final _empty = MemoryImage(TileProvider.transparentImage);
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final file = File(getTileUrl(coordinates, options));
    return file.existsSync() ? FileImage(file) : _empty;
  }
}
