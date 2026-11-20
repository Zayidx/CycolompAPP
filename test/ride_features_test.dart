import 'package:cyclo_pro/models/elevation_profile.dart';
import 'package:cyclo_pro/models/ride.dart';
import 'package:cyclo_pro/models/ride_motion.dart';
import 'package:cyclo_pro/services/offline_maps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('GPS auto-pause requires sustained slow and fast samples', () {
    final motion = RideMotion();
    final start = DateTime.utc(2026);
    bool? sample(int seconds, double speed, {bool paused = false}) =>
        motion.update(
          start.add(Duration(seconds: seconds)),
          speed,
          enabled: true,
          paused: paused,
        );

    expect(sample(0, 10), isNull);
    expect(sample(1, 12), isNull);
    expect(motion.movingSeconds, 1);
    for (var i = 2; i < 8; i++) {
      expect(sample(i, 1), isNull);
    }
    expect(sample(8, 1), isTrue);
    expect(sample(9, 4), isNull);
    expect(sample(10, 3, paused: true), isNull);
    expect(sample(11, 4, paused: true), isNull);
    expect(sample(12, 5, paused: true), isNull);
    expect(sample(13, 5, paused: true), isFalse);
    expect(sample(30, 1), isNull);
    expect(sample(50, 1), isNull);
  });

  test('legacy rides retain duration and Strava metadata on rename', () {
    final start = DateTime.utc(2026);
    final route = RouteTrack('1', 'Before', []);
    final legacy =
        Ride(
            route,
            start,
            60,
            0,
            500,
            35,
            140,
            160,
            15,
            uploadId: '123',
            activityId: '456',
          ).toJson()
          ..remove('movingSeconds')
          ..remove('elapsedSeconds');
    final ride = Ride.fromJson(legacy).rename('After');
    expect(ride.track.title, 'After');
    expect(ride.track.id, '1');
    expect(ride.movingSeconds, 60);
    expect(ride.elapsedSeconds, 60);
    expect(ride.activityId, '456');
    expect(ride.uploadId, '123');
  });

  test('climb estimate detects the upcoming summit after a descent', () {
    final profile = ElevationProfile(
      RouteTrack('1', 'Hills', const [
        TrackPoint(LatLng(0, 0), 100),
        TrackPoint(LatLng(0, .001), 50),
        TrackPoint(LatLng(0, .002), 80),
        TrackPoint(LatLng(0, .003), 50),
      ]),
    );
    final climb = profile.ahead(0);
    expect(climb.gain, inInclusiveRange(20, 35));
    expect(climb.summit, inInclusiveRange(180, 260));
  });

  test('offline corridor wraps the dateline and preserves segment gaps', () {
    final route = RouteTrack('1', 'Dateline', const [
      TrackPoint(LatLng(1, 179.999), null),
      TrackPoint(LatLng(1, -179.999), null),
      TrackPoint(LatLng(-7, 110), null, segment: 1),
    ]);
    final tiles = routeTiles(route);
    expect(tiles.length, lessThan(200));
    for (final z in [12, 13, 14, 15]) {
      final atZoom = tiles.where((tile) => tile.$1 == z);
      expect(atZoom.any((tile) => tile.$2 == 0), isTrue);
      expect(atZoom.any((tile) => tile.$2 == (1 << z) - 1), isTrue);
    }
  });
}
