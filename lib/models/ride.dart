import 'dart:math';
import 'package:latlong2/latlong.dart';

double meters(LatLng a, LatLng b) => const DistanceHaversine().distance(a, b);
double bearing(LatLng a, LatLng b) {
  final lat = a.latitudeInRad,
      end = b.latitudeInRad,
      lon = b.longitudeInRad - a.longitudeInRad;
  return atan2(
        sin(lon) * cos(end),
        cos(lat) * sin(end) - sin(lat) * cos(end) * cos(lon),
      ) *
      180 /
      pi;
}

String clock(int seconds) => [
  if (seconds >= 3600) seconds ~/ 3600,
  seconds ~/ 60 % 60,
  seconds % 60,
].map((v) => v.toString().padLeft(2, '0')).join(':');

class TrackPoint {
  final LatLng location;
  final double? elevation;
  final DateTime? time;
  final int? hr;
  final int segment;
  const TrackPoint(
    this.location,
    this.elevation, {
    this.time,
    this.hr,
    this.segment = 0,
  });
  List<Object?> toJson() => [
    location.latitude,
    location.longitude,
    elevation,
    time?.toIso8601String(),
    hr,
    segment,
  ];
  factory TrackPoint.fromJson(List<dynamic> p) => TrackPoint(
    LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble()),
    (p[2] as num?)?.toDouble(),
    time: DateTime.tryParse(p[3]?.toString() ?? ''),
    hr: p[4],
    segment: p[5],
  );
}

class Turn {
  final double distance;
  final bool right;
  const Turn(this.distance, this.right);
  String get instruction => right ? 'Turn right' : 'Turn left';
}

class RouteTrack {
  final String id, title;
  final List<TrackPoint> points;
  RouteTrack(this.id, this.title, this.points);
  late final List<double> cumulative = _cumulative();
  late final List<Turn> turns = _turns();
  double get distance => cumulative.last;
  List<double> _cumulative() {
    final values = [0.0];
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      values.add(
        values.last +
            (a.segment == b.segment ? meters(a.location, b.location) : 0),
      );
    }
    return values;
  }

  double get ascent {
    var total = 0.0;
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      if (a.segment == b.segment &&
          a.elevation != null &&
          b.elevation != null) {
        total += max(0.0, b.elevation! - a.elevation!);
      }
    }
    return total;
  }

  List<Turn> _turns() {
    final result = <Turn>[];
    var back = 0, ahead = 1;
    for (var i = 1; i < points.length - 1; i++) {
      while (back + 1 < i && cumulative[i] - cumulative[back + 1] >= 18) {
        back++;
      }
      ahead = max(ahead, i + 1);
      while (ahead < points.length - 1 &&
          cumulative[ahead] - cumulative[i] < 18) {
        ahead++;
      }
      final a = points[back], b = points[i], c = points[ahead];
      if (a.segment != b.segment ||
          b.segment != c.segment ||
          cumulative[i] - cumulative[back] < 12 ||
          cumulative[ahead] - cumulative[i] < 12 ||
          (result.isNotEmpty && cumulative[i] - result.last.distance < 35)) {
        continue;
      }
      final delta =
          (bearing(b.location, c.location) -
                  bearing(a.location, b.location) +
                  540) %
              360 -
          180;
      if (delta.abs() >= 42) {
        result.add(Turn(cumulative[i], delta > 0));
      }
    }
    return result;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'points': points.map((p) => p.toJson()).toList(),
  };
  factory RouteTrack.fromJson(Map<String, dynamic> j) => RouteTrack(
    j['id'],
    j['title'],
    (j['points'] as List).map((p) => TrackPoint.fromJson(p)).toList(),
  );
}

class Ride {
  final RouteTrack track;
  final DateTime started;
  final int elapsedSeconds, movingSeconds;
  final int seconds, laps, maxHr;
  final double distance, maxSpeed, avgHr, calories;
  final String uploadId, activityId, uploadError;
  Ride(
    this.track,
    this.started,
    this.seconds,
    this.laps,
    this.distance,
    this.maxSpeed,
    this.avgHr,
    this.maxHr,
    this.calories, {
    int? elapsedSeconds,
    int? movingSeconds,
    this.uploadId = '',
    this.activityId = '',
    this.uploadError = '',
  }) : elapsedSeconds = elapsedSeconds ?? seconds,
       movingSeconds = movingSeconds ?? seconds;
  Ride rename(String title) => Ride(
    RouteTrack(track.id, title, track.points),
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
    uploadId: uploadId,
    activityId: activityId,
    uploadError: uploadError,
  );
  double get avgSpeed => seconds == 0 ? 0 : distance * 3.6 / seconds;
  Ride upload({
    String? uploadId,
    String? activityId,
    String uploadError = '',
  }) => Ride(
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
    uploadId: uploadId ?? this.uploadId,
    activityId: activityId ?? this.activityId,
    uploadError: uploadError,
  );
  Map<String, dynamic> toJson() => {
    'track': track.toJson(),
    'started': started.toIso8601String(),
    'seconds': seconds,
    'elapsedSeconds': elapsedSeconds,
    'movingSeconds': movingSeconds,
    'laps': laps,
    'distance': distance,
    'maxSpeed': maxSpeed,
    'avgHr': avgHr,
    'maxHr': maxHr,
    'calories': calories,
    'uploadId': uploadId,
    'activityId': activityId,
    'uploadError': uploadError,
  };
  factory Ride.fromJson(Map<String, dynamic> j) => Ride(
    RouteTrack.fromJson(j['track']),
    DateTime.parse(j['started']),
    j['seconds'],
    j['laps'],
    (j['distance'] as num).toDouble(),
    (j['maxSpeed'] as num).toDouble(),
    (j['avgHr'] as num).toDouble(),
    j['maxHr'],
    (j['calories'] as num).toDouble(),
    elapsedSeconds: j['elapsedSeconds'],
    movingSeconds: j['movingSeconds'],
    uploadId: j['uploadId'] ?? '',
    activityId: j['activityId'] ?? '',
    uploadError: j['uploadError'] ?? '',
  );
}
