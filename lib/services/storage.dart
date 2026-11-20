import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/ride.dart';

class Storage {
  late final Future<Database> _database = _open();
  Future<Database> _open() async => openDatabase(
    p.join(await getDatabasesPath(), 'cyclo_pro.db'),
    version: 2,
    onUpgrade: (db, old, _) async {
      if (old < 2) await _createDraft(db);
    },
    onCreate: (db, version) async {
      await _createDraft(db);
      for (final table in ['rides', 'routes', 'settings']) {
        await db.execute(
          'CREATE TABLE $table (id TEXT PRIMARY KEY, payload TEXT NOT NULL)',
        );
      }
    },
  );
  static Future<void> _createDraft(Database db) async {
    await db.execute(
      'CREATE TABLE draft (id INTEGER PRIMARY KEY, payload TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE draft_points (id INTEGER PRIMARY KEY, payload TEXT NOT NULL)',
    );
  }

  Future<(Map<String, dynamic>, List<TrackPoint>)?> draft() async {
    return (await _database).transaction((txn) async {
      final rows = await txn.query('draft');
      if (rows.isEmpty) return null;
      final points = await txn.query('draft_points', orderBy: 'id');
      return (
        jsonDecode(rows.single['payload'] as String) as Map<String, dynamic>,
        points
            .map(
              (row) =>
                  TrackPoint.fromJson(jsonDecode(row['payload'] as String)),
            )
            .toList(),
      );
    });
  }

  Future<void> checkpoint(
    Map<String, dynamic> data,
    int offset,
    List<TrackPoint> points,
  ) async {
    await (await _database).transaction((txn) async {
      final batch = txn.batch();
      batch.insert('draft', {
        'id': 1,
        'payload': jsonEncode(data),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      for (final (index, point) in points.indexed) {
        batch.insert('draft_points', {
          'id': offset + index,
          'payload': jsonEncode(point.toJson()),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> clearDraft({Ride? ride}) async {
    await (await _database).transaction((txn) async {
      if (ride != null) {
        await txn.insert('rides', {
          'id': ride.track.id,
          'payload': jsonEncode(ride.toJson()),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await txn.delete('draft');
      await txn.delete('draft_points');
    });
  }

  Future<void> deleteRide(String id) async {
    await (await _database).delete('rides', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> _read(String table) async =>
      (await (await _database).query(table, orderBy: 'id DESC'))
          .map(
            (row) =>
                jsonDecode(row['payload'] as String) as Map<String, dynamic>,
          )
          .toList();
  Future<void> _write(
    String table,
    String id,
    Map<String, dynamic> payload,
  ) async {
    await (await _database).insert(table, {
      'id': id,
      'payload': jsonEncode(payload),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Ride>> rides() async =>
      (await _read('rides')).map(Ride.fromJson).toList();
  Future<List<RouteTrack>> routes() async =>
      (await _read('routes')).map(RouteTrack.fromJson).toList();
  Future<Map<String, dynamic>> settings() async =>
      (await _read('settings')).firstOrNull ?? {};
  Future<void> saveRide(Ride ride) =>
      _write('rides', ride.track.id, ride.toJson());
  Future<void> saveRoute(RouteTrack route) =>
      _write('routes', route.id, route.toJson());
  Future<void> saveSettings(Map<String, dynamic> values) =>
      _write('settings', 'app', values);
}
