import 'dart:math';
import 'ride.dart';

class ElevationProfile {
  final RouteTrack route;
  ElevationProfile(this.route);
  late final samples = _resample();
  List<(double, double?)> _resample() {
    final output = <(double, double?)>[];
    final resolution = max(20.0, route.distance / 800);
    var next = 0.0;
    for (var i = 1; i < route.points.length; i++) {
      final from = route.cumulative[i - 1], to = route.cumulative[i];
      final a = route.points[i - 1], b = route.points[i];
      if (a.segment != b.segment) {
        output.add((from, null));
        continue;
      }
      if (to <= from) continue;
      while (next <= to) {
        final elevation =
            a.elevation == null || b.elevation == null || a.segment != b.segment
            ? null
            : a.elevation! +
                  (b.elevation! - a.elevation!) * (next - from) / (to - from);
        output.add((next, elevation));
        next += resolution;
      }
    }
    if (output.isEmpty || output.last.$1 < route.distance) {
      output.add((route.distance, route.points.last.elevation));
    }
    return output;
  }

  ({double? gain, double? summit}) ahead(double distance) {
    double? top, bottom, summit;
    var gain = 0.0;
    for (final (at, elevation) in samples) {
      if (at < distance) continue;
      if (elevation == null) {
        if (summit != null) break;
        bottom = top = null;
        continue;
      }
      bottom ??= elevation;
      top ??= elevation;
      if (elevation < top - 8 && summit != null) break;
      if (elevation < bottom) bottom = top = elevation;
      if (elevation > top) {
        top = elevation;
        if (top - bottom >= 10) {
          summit = at;
          gain = top - bottom;
        }
      }
    }
    return (
      gain: summit == null ? null : gain,
      summit: summit == null ? null : summit - distance,
    );
  }
}
