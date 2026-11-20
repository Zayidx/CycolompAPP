import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../models/ride.dart';
import '../models/ride_motion.dart';
import '../models/elevation_profile.dart';
import '../services/offline_maps.dart';
import '../services/alerts.dart';
import '../services/gpx.dart';
import '../services/sensors.dart';
import '../services/storage.dart';
import '../services/strava.dart';

enum RideState { idle, recording, paused, stopped }

class Cyclo extends ChangeNotifier {
  final storage = Storage(), strava = Strava(), sensor = HrSensor();
  Alerts? _alerts;
  final offlineMaps = OfflineMaps();
  final offline = <String, OfflineMap>{};
  final mapProgress = <String, (int, int)>{};
  final _profiles = <String, ElevationProfile>{};
  ElevationProfile profile(RouteTrack route) =>
      _profiles.putIfAbsent(route.id, () => ElevationProfile(route));
  Future<void> importMap(RouteTrack route, String path) => _prepareMap(
    route,
    (progress) => offlineMaps.importMbtiles(route, path, progress),
  );
  Future<void> downloadMap(RouteTrack route, String url, String attribution) =>
      _prepareMap(
        route,
        (progress) => offlineMaps.download(route, url, attribution, progress),
      );
  Future<void> _prepareMap(
    RouteTrack route,
    Future<OfflineMap> Function(void Function(int, int)) prepare,
  ) async {
    if (offline.containsKey(route.id) || mapProgress.containsKey(route.id)) {
      return;
    }
    mapProgress[route.id] = (0, 0);
    _changed();
    try {
      offline[route.id] = await prepare((done, total) {
        mapProgress[route.id] = (done, total);
        _changed();
      });
    } finally {
      mapProgress.remove(route.id);
      _changed();
    }
  }

  Future<void> removeMap(RouteTrack route) async {
    if (mapProgress.containsKey(route.id)) return;
    mapProgress[route.id] = (0, 0);
    _changed();
    try {
      await offlineMaps.remove(route.id);
      offline.remove(route.id);
    } finally {
      mapProgress.remove(route.id);
      _changed();
    }
  }

  final _watch = Stopwatch(), _elapsed = Stopwatch();
  final _motion = RideMotion();
  final _editing = <String>{};
  Future<void>? _checkpoint;
  int _storedPoints = 0, _recordedBase = 0, _elapsedBase = 0, _ticks = 0;
  bool autoPause = false, autoPaused = false, recovered = false;
  String? recoveryError;
  int get elapsedSeconds => _elapsedBase + _elapsed.elapsed.inSeconds;
  int get movingSeconds => min(seconds, _motion.movingSeconds.floor());
  double get routeProgress => _routeProgress;
  bool editing(Ride ride) => _editing.contains(ride.track.id);
  final _points = <TrackPoint>[];
  final _uploads = <String>{};
  StreamSubscription<Position>? _gps;
  Timer? _timer;
  bool _disposed = false;
  bool ready = false, busy = false, sensorBusy = false, stravaBusy = false;
  bool beep = true,
      tts = true,
      vibration = true,
      keepAwake = true,
      simulation = false;
  int hydration = 15, maxHrSetting = 190, laps = 0, hydrationAlert = 0;
  double weight = 70;
  String? gpsError, startupError;
  List<RouteTrack> routes = [];
  List<Ride> rides = [];
  RouteTrack? route;
  RideState state = RideState.idle;
  Position? position;
  double speed = 0, distance = 0, maxSpeed = 0, gradient = 0, heading = 0;
  double? elevation, remaining;
  double _routeProgress = 0;
  bool offRoute = false;
  Turn? turn, _spoken;
  TrackPoint? _previous;
  DateTime? _started, _hrAt, _resumed;
  int? _bpm;
  int _hrTotal = 0,
      _hrSamples = 0,
      maxHr = 0,
      _segment = 0,
      _hydrationAt = 900,
      _lastSecond = -1;
  bool get recording => state == RideState.recording;
  int get seconds => _recordedBase + _watch.elapsed.inSeconds;
  int get drinkIn => max(0, _hydrationAt - seconds);
  int? get bpm =>
      _hrAt == null || DateTime.now().difference(_hrAt!).inSeconds > 8
      ? null
      : _bpm;
  String get sensorName => simulation
      ? 'Simulation'
      : sensor.device == null
      ? 'No sensor'
      : sensor.device!.platformName.isEmpty
      ? 'Heart rate sensor'
      : sensor.device!.platformName;
  double get avgHr => _hrSamples == 0 ? 0 : _hrTotal / _hrSamples;
  double get avgSpeed => seconds == 0 ? 0 : distance * 3.6 / seconds;
  double get calories => distance == 0
      ? 0
      : seconds /
            3600 *
            weight *
            (avgSpeed < 16
                ? 4
                : avgSpeed < 22
                ? 6.8
                : 8);
  bool get gpsReady =>
      gpsError == null &&
      position != null &&
      position!.accuracy <= 25 &&
      DateTime.now().difference(position!.timestamp).inSeconds < 12;
  bool uploading(Ride ride) => _uploads.contains(ride.track.id);
  String get zone {
    final value = bpm;
    if (value == null) {
      return '—';
    }
    final ratio = value / maxHrSetting;
    return ratio < .6
        ? 'Z1 Recovery'
        : ratio < .7
        ? 'Z2 Endurance'
        : ratio < .8
        ? 'Z3 Tempo'
        : ratio < .9
        ? 'Z4 Threshold'
        : 'Z5 Maximum';
  }

  Future<void> init() async {
    try {
      final data = await storage.settings();
      autoPause = data['autoPause'] ?? false;
      beep = data['beep'] ?? true;
      tts = data['tts'] ?? true;
      vibration = data['vibration'] ?? true;
      keepAwake = data['keepAwake'] ?? true;
      hydration = data['hydration'] ?? 15;
      maxHrSetting = data['maxHr'] ?? 190;
      weight = (data['weight'] as num?)?.toDouble() ?? 70;
      _hydrationAt = hydration * 60;
      routes = await storage.routes();
      rides = await storage.rides();
      for (final item in routes) {
        try {
          final pack = await offlineMaps.load(item.id);
          if (pack != null) offline[item.id] = pack;
        } catch (error) {
          debugPrint('Cannot read offline map for ${item.id}: $error');
        }
      }
      route = routes.where((r) => r.id == data['route']).firstOrNull;
      remaining = route?.distance;
      final saved = await storage.draft();
      if (saved != null) {
        final (data, points) = saved;
        _points.addAll(points);
        _storedPoints = points.length;
        _started = DateTime.parse(data['started'] as String);
        _recordedBase = data['seconds'] as int;
        _elapsedBase = data['elapsed'] as int;
        _motion.movingSeconds = (data['moving'] as num).toDouble();
        distance = (data['distance'] as num).toDouble();
        maxSpeed = (data['maxSpeed'] as num).toDouble();
        laps = data['laps'] as int;
        _hrTotal = data['hrTotal'] as int;
        _hrSamples = data['hrSamples'] as int;
        maxHr = data['maxHr'] as int;
        _segment = (points.lastOrNull?.segment ?? 0) + 1;
        _hydrationAt = data['hydrationAt'] as int;
        state = RideState.stopped;
        recovered = true;
      }
      await strava.init();
    } catch (e) {
      startupError = e.toString();
    }
    if (_disposed) {
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    await ensureGps(prompt: false);
    if (_disposed) {
      return;
    }
    ready = true;
    _changed();
    if (strava.linked) {
      for (final ride in rides.where(
        (r) =>
            r.uploadId.isNotEmpty &&
            r.activityId.isEmpty &&
            r.uploadError.isEmpty,
      )) {
        unawaited(upload(ride));
      }
    }
  }

  Future<void> ensureGps({bool prompt = true}) async {
    try {
      await Gps.permission(prompt: prompt);
      await _listen(recording || state == RideState.paused);
    } catch (e) {
      gpsError = e.toString();
      _changed();
    }
  }

  Future<void> _listen(bool active) async {
    await _gps?.cancel();
    if (_disposed) {
      return;
    }
    gpsError = null;
    _gps = Gps.stream(recording: active).listen(
      _position,
      onError: (Object e) {
        gpsError = e.toString();
        _previous = null;
        if (recording) {
          _segment++;
        }
        speed = 0;
        _changed();
      },
    );
    _changed();
  }

  void _position(Position point) {
    final lastFix = position;
    position = point;
    gpsError = null;
    if (!gpsReady) {
      speed = 0;
      _changed();
      return;
    }
    final location = LatLng(point.latitude, point.longitude),
        previous = _previous;
    elevation = point.altitude.isFinite ? point.altitude : null;
    speed = point.speed.isFinite ? max(0.0, point.speed * 3.6) : 0;
    if (speed == 0 &&
        point.speedAccuracy <= 0 &&
        lastFix != null &&
        lastFix.accuracy <= 25) {
      final dt =
          point.timestamp.difference(lastFix.timestamp).inMilliseconds / 1000;
      final step = meters(
        LatLng(lastFix.latitude, lastFix.longitude),
        location,
      );
      if (dt > 0 &&
          dt <= 5 &&
          step > max(3, point.accuracy * .6) &&
          step / dt <= 35) {
        speed = step / dt * 3.6;
      }
    }
    if (point.heading.isFinite && point.heading >= 0 && speed > 3) {
      heading = point.heading;
    }
    _navigate(location);
    if (!busy &&
        (recording || autoPaused) &&
        !point.timestamp.isBefore(_resumed!)) {
      final transition = _motion.update(
        point.timestamp,
        speed,
        enabled: autoPause,
        paused: autoPaused,
      );
      if (transition == true) {
        pause(automatic: true);
      } else if (transition == false) {
        resume(automatic: true);
      }
    }
    if (recording && !point.timestamp.isBefore(_resumed!)) {
      final lastSample = _points.lastOrNull;
      if (lastSample != null && !point.timestamp.isAfter(lastSample.time!)) {
        _changed();
        return;
      }
      final gap =
          previous != null &&
          lastSample != null &&
          point.timestamp.difference(lastSample.time!) >
              const Duration(seconds: 30);
      final step = previous == null ? 0.0 : meters(previous.location, location);
      final dt = previous == null
          ? 0.0
          : point.timestamp.difference(previous.time!).inMilliseconds / 1000;
      if (previous != null && (dt <= 0 || (!gap && step / dt > 35))) {
        _changed();
        return;
      }
      if (gap) {
        _segment++;
        gradient = 0;
      }
      final moved = step >= max(3.0, point.accuracy * .55);
      if (previous != null && !gap && moved) {
        distance += step;
        if (speed == 0) {
          speed = step / dt * 3.6;
        }
        final old = previous.elevation;
        if (old != null && elevation != null && step >= 8) {
          gradient =
              gradient * .65 +
              ((elevation! - old) / step * 100).clamp(-35, 35) * .35;
        }
      }
      maxSpeed = max(maxSpeed, min(speed, 126));
      final sample = TrackPoint(
        location,
        elevation,
        time: point.timestamp,
        hr: bpm,
        segment: _segment,
      );
      if (previous == null || gap || moved) {
        _previous = sample;
      }
      _points.add(sample);
    }
    _changed();
  }

  void _navigate(LatLng location) {
    final current = route;
    if (current == null) {
      return;
    }
    var best = double.infinity, bestProgress = 0.0, bestScore = double.infinity;
    final xScale = 111320 * cos(location.latitudeInRad);
    for (var i = 1; i < current.points.length; i++) {
      final a = current.points[i - 1], b = current.points[i];
      if (a.segment != b.segment) {
        continue;
      }
      double x(LatLng p) =>
          ((p.longitude - location.longitude + 540) % 360 - 180) * xScale;
      double y(LatLng p) => (p.latitude - location.latitude) * 111320;
      final ax = x(a.location),
          ay = y(a.location),
          dx = x(b.location) - ax,
          dy = y(b.location) - ay;
      final norm = dx * dx + dy * dy;
      if (norm == 0) {
        continue;
      }
      final t = (-(ax * dx + ay * dy) / norm).clamp(0.0, 1.0);
      final error = sqrt(pow(ax + t * dx, 2) + pow(ay + t * dy, 2));
      final progress =
          current.cumulative[i - 1] +
          (current.cumulative[i] - current.cumulative[i - 1]) * t;
      final score =
          error +
          (_routeProgress > 0
              ? min(25.0, (progress - _routeProgress).abs() * .01)
              : progress * .00001);
      if (score < bestScore) {
        bestScore = score;
        best = error;
        bestProgress = progress;
      }
    }
    offRoute = best > 65;
    if (offRoute) {
      return;
    }
    _routeProgress = bestProgress;
    remaining = max(0.0, current.distance - bestProgress);
    turn = current.turns
        .where((t) => t.distance >= bestProgress - 7)
        .firstOrNull;
    if (recording && turn != null && turn != _spoken && turnMeters <= 85) {
      _spoken = turn;
      unawaited(_alert('${turn!.instruction} in ${turnMeters.round()} meters'));
    }
  }

  double get turnMeters => max(0.0, (turn?.distance ?? 0) - _routeProgress);
  void _tick() {
    if (simulation) {
      _receiveHr(135 + (sin(DateTime.now().second / 8) * 20).round());
    }
    if (!gpsReady) {
      speed = 0;
      gradient = 0;
    }
    if (recording && _lastSecond != seconds) {
      _lastSecond = seconds;
      final sample = bpm;
      if (sample != null) {
        _hrTotal += sample;
        _hrSamples++;
        maxHr = max(maxHr, sample);
      }
      if (seconds >= _hydrationAt) {
        _hydrationAt = seconds + hydration * 60;
        hydrationAlert++;
        unawaited(_alert('Time to drink water'));
      }
    }
    if (!busy &&
        _started != null &&
        state != RideState.idle &&
        state != RideState.stopped &&
        ++_ticks % 5 == 0) {
      _checkpointSoon();
    }
    _changed();
  }

  void _checkpointSoon() {
    if (_checkpoint != null) return;
    unawaited(
      _writeCheckpoint().then<void>(
        (_) {
          if (recoveryError != null) {
            recoveryError = null;
            _changed();
          }
        },
        onError: (Object error) {
          recoveryError = 'Ride backup failed: $error';
          _changed();
        },
      ),
    );
  }

  Future<void> _writeCheckpoint() async {
    final pending = _checkpoint;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {
        /* Retry the uncommitted points. */
      }
    }
    final offset = _storedPoints;
    final points = _points.sublist(offset);
    final write = storage
        .checkpoint(
          {
            'started': started.toIso8601String(),
            'seconds': seconds,
            'elapsed': elapsedSeconds,
            'moving': _motion.movingSeconds,
            'distance': distance,
            'maxSpeed': maxSpeed,
            'laps': laps,
            'hrTotal': _hrTotal,
            'hrSamples': _hrSamples,
            'maxHr': maxHr,
            'hydrationAt': _hydrationAt,
          },
          offset,
          points,
        )
        .then((_) => _storedPoints = offset + points.length);
    final task = write.then<void>((_) {});
    _checkpoint = task;
    try {
      await task;
    } finally {
      if (identical(_checkpoint, task)) _checkpoint = null;
    }
  }

  Future<void> resumeRecovered() async {
    if (!recovered || busy) return;
    busy = true;
    _changed();
    try {
      await Gps.permission(prompt: true);
      await _listen(true);
      recovered = false;
      _resumed = DateTime.now();
      state = RideState.recording;
      _watch.start();
      _elapsed.start();
      await _wake();
    } finally {
      busy = false;
      _changed();
    }
  }

  void _receiveHr(int value) {
    _bpm = value;
    _hrAt = DateTime.now();
    _changed();
  }

  Future<void> _alert([String? message]) async {
    final speech = tts ? message : null;
    if (beep || vibration || speech != null) {
      await (_alerts ??= Alerts()).play(
        beep: beep,
        haptic: vibration,
        speech: speech,
      );
    }
  }

  void press() => unawaited(_alert());
  Future<void> start() async {
    if (busy || state != RideState.idle) {
      return;
    }
    busy = true;
    _changed();
    try {
      await Gps.permission(prompt: true);
      _points.clear();
      _storedPoints = _recordedBase = _elapsedBase = _ticks = 0;
      _motion.resetFix();
      _motion.movingSeconds = 0;
      _previous = null;
      _segment = 0;
      _lastSecond = -1;
      distance = 0;
      maxSpeed = 0;
      gradient = 0;
      laps = 0;
      maxHr = 0;
      _hrTotal = 0;
      _hrSamples = 0;
      _hydrationAt = hydration * 60;
      _spoken = null;
      _started = _resumed = DateTime.now();
      await _writeCheckpoint();
      _elapsed
        ..reset()
        ..start();
      _watch
        ..reset()
        ..start();
      state = RideState.recording;
      await _listen(true);
      await _wake();
      press();
    } finally {
      busy = false;
      _changed();
    }
  }

  void pause({bool automatic = false}) {
    if (!recording) {
      return;
    }
    state = RideState.paused;
    autoPaused = automatic;
    _motion.resetFix();
    _watch.stop();
    _checkpointSoon();
    _previous = null;
    _segment++;
    gradient = 0;
    press();
    _changed();
  }

  void resume({bool automatic = false}) {
    if (state != RideState.paused) {
      return;
    }
    autoPaused = false;
    _motion.resetFix();
    _resumed = automatic ? position!.timestamp : DateTime.now();
    state = RideState.recording;
    _watch.start();
    press();
    _changed();
  }

  void lap() {
    if (recording) {
      laps++;
      _checkpointSoon();
      press();
      _changed();
    }
  }

  Future<void> stop() async {
    if (busy || (state != RideState.paused && !recording)) {
      return;
    }
    busy = true;
    state = RideState.stopped;
    autoPaused = false;
    _watch.stop();
    _elapsed.stop();
    press();
    _changed();
    try {
      await _wake();
      await ensureGps(prompt: false);
      await _writeCheckpoint();
    } catch (error) {
      recoveryError = 'Ride backup failed: $error';
    } finally {
      busy = false;
      _changed();
    }
  }

  DateTime get started => _started ?? DateTime.now();
  Future<void> save(String title, {required bool autoUpload}) async {
    if (state != RideState.stopped) {
      return;
    }
    final track = RouteTrack(
      started.microsecondsSinceEpoch.toString(),
      title,
      List.of(_points),
    );
    final ride = Ride(
      track,
      started,
      seconds,
      laps,
      distance,
      maxSpeed,
      avgHr,
      maxHr,
      calories,
      elapsedSeconds: elapsedSeconds,
      movingSeconds: movingSeconds,
    );
    await _waitForCheckpoint();
    await storage.clearDraft(ride: ride);
    rides = [ride, ...rides];
    _resetRide();
    if (autoUpload) {
      unawaited(upload(ride));
    }
  }

  Future<void> _waitForCheckpoint() async {
    try {
      await _checkpoint;
    } catch (_) {
      /* The final action owns persistence. */
    }
  }

  Future<void> discard() async {
    await _waitForCheckpoint();
    await storage.clearDraft();
    _resetRide();
  }

  void _resetRide() {
    state = RideState.idle;
    recovered = autoPaused = false;
    recoveryError = null;
    _started = null;
    _storedPoints = _recordedBase = _elapsedBase = 0;
    _motion.movingSeconds = 0;
    _motion.resetFix();
    _watch
      ..stop()
      ..reset();
    _elapsed
      ..stop()
      ..reset();
    _points.clear();
    _previous = null;
    distance = 0;
    maxSpeed = 0;
    gradient = 0;
    laps = 0;
    maxHr = 0;
    _hrTotal = 0;
    _hrSamples = 0;
    _hydrationAt = hydration * 60;
    _changed();
  }

  Future<void> import(List<int> bytes, String name) async {
    final imported = await compute((data) => Gpx.parse(data.$1, data.$2), (
      bytes,
      name,
    ));
    await storage.saveRoute(imported);
    routes = [imported, ...routes];
    _changed();
  }

  Future<void> activate(RouteTrack? selected) async {
    route = selected;
    remaining = selected?.distance;
    offRoute = false;
    _routeProgress = 0;
    turn = null;
    _spoken = null;
    final fix = position;
    if (selected != null && fix != null && gpsReady) {
      _navigate(LatLng(fix.latitude, fix.longitude));
    }
    await settings();
  }

  Future<void> settings() async {
    _changed();
    await storage.saveSettings({
      'autoPause': autoPause,
      'beep': beep,
      'tts': tts,
      'vibration': vibration,
      'keepAwake': keepAwake,
      'hydration': hydration,
      'maxHr': maxHrSetting,
      'weight': weight,
      'route': route?.id,
    });
    await _wake();
  }

  void changeHydration(int value) {
    hydration = value;
    _hydrationAt = seconds + value * 60;
  }

  Future<void> _wake() async {
    try {
      await WakelockPlus.toggle(
        enable: keepAwake && (recording || state == RideState.paused),
      );
    } catch (e) {
      debugPrint('Wakelock unavailable: $e');
    }
  }

  Future<void> connect(BluetoothDevice device) async {
    if (sensorBusy) {
      return;
    }
    sensorBusy = true;
    simulation = false;
    _hrAt = null;
    _changed();
    try {
      await sensor.connect(device, _receiveHr, () {
        _hrAt = null;
        _changed();
      });
    } finally {
      sensorBusy = false;
      _changed();
    }
  }

  Future<void> disconnect() async {
    await sensor.disconnect();
    _hrAt = null;
    _changed();
  }

  Future<void> simulate(bool enabled) async {
    if (enabled) {
      await disconnect();
    }
    simulation = enabled;
    _hrAt = null;
    _tick();
  }

  Future<void> connectStrava() async {
    if (stravaBusy) {
      return;
    }
    stravaBusy = true;
    _changed();
    try {
      await strava.connect();
    } finally {
      stravaBusy = false;
      _changed();
    }
  }

  Future<void> setAutoPause(bool value) async {
    autoPause = value;
    _motion.resetFix();
    if (!value && autoPaused) resume();
    await settings();
  }

  Future<void> manageRide(Ride ride, {String? title}) async {
    final id = ride.track.id;
    if (_uploads.contains(id) || !_editing.add(id)) return;
    _changed();
    try {
      final current = rides.where((item) => item.track.id == id).firstOrNull;
      if (current == null) return;
      if (title == null) {
        await storage.deleteRide(id);
        rides = rides.where((item) => item.track.id != id).toList();
      } else {
        await _updateRide(current.rename(title));
      }
    } finally {
      _editing.remove(id);
      _changed();
    }
  }

  Future<void> _updateRide(Ride ride) async {
    await storage.saveRide(ride);
    rides = [
      for (final r in rides)
        if (r.track.id == ride.track.id) ride else r,
    ];
    _changed();
  }

  Future<void> upload(Ride original) async {
    final id = original.track.id;
    if (_editing.contains(id) || !rides.any((r) => r.track.id == id)) return;
    var ride = rides.firstWhere((r) => r.track.id == id);
    if (ride.activityId.isNotEmpty || !_uploads.add(id)) {
      return;
    }
    _changed();
    try {
      ride = ride.upload(
        uploadId: ride.uploadId.isEmpty ? await strava.submit(ride) : null,
      );
      await _updateRide(ride);
      for (var i = 0; i < 20 && !_disposed; i++) {
        await Future<void>.delayed(const Duration(seconds: 3));
        if (_disposed) {
          return;
        }
        final activity = await strava.status(ride.uploadId);
        if (activity != null) {
          await _updateRide(ride.upload(activityId: activity));
          return;
        }
      }
      if (!_disposed) {
        await _updateRide(
          ride.upload(uploadError: 'Still processing. Check again to resume.'),
        );
      }
    } catch (e) {
      final updated = ride.upload(
        uploadId: e is StravaProcessingError ? '' : null,
        uploadError: e.toString(),
      );
      try {
        await _updateRide(updated);
      } catch (_) {
        rides = [
          for (final r in rides)
            if (r.track.id == id) updated else r,
        ];
      }
    } finally {
      _uploads.remove(id);
      _changed();
    }
  }

  void _changed() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_gps?.cancel());
    unawaited(sensor.disconnect());
    unawaited(_alerts?.dispose());
    super.dispose();
  }
}
