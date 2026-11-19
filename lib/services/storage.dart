import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/ride.dart';

class Storage {
  late final Future<Database> _database = _open();
  Future<Database> _open() async => openDatabase(
    p.join(await getDatabasesPath(), 'cyclo_pro.db'),
    version: 1,
    onCreate: (db, version) async {
      for (final table in ['rides', 'routes', 'settings']) {
        await db.execute(
          'CREATE TABLE $table (id TEXT PRIMARY KEY, payload TEXT NOT NULL)',
        );
      }
    },
  );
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
