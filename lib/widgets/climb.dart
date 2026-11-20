import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../models/elevation_profile.dart';
import 'outdoor.dart';

class ClimbCard extends StatelessWidget {
  final ElevationProfile profile;
  final double? position;
  const ClimbCard(this.profile, {super.key, this.position});

  @override
  Widget build(BuildContext context) {
    final elevations = profile.samples
        .map((sample) => sample.$2)
        .whereType<double>()
        .toList();
    if (elevations.length < 2) {
      return const Panel(child: Text('GPX elevation data unavailable'));
    }
    final climb = profile.ahead(position ?? 0);
    final low = elevations.reduce(min), high = elevations.reduce(max);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'ELEVATION PROFILE',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 72,
            child: CustomPaint(
              painter: _ProfilePainter(profile, position, low, high),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              Text(
                '${low.round()}–${high.round()} m',
                style: digits(12, muted),
              ),
              if (climb.gain != null)
                Text(
                  'Climb +${climb.gain!.round()} m · Summit in ${decimal(climb.summit! / 1000, 2)} km',
                  style: digits(12, cyan),
                )
              else
                const Text('No climb ahead', style: TextStyle(color: muted)),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProfilePainter extends CustomPainter {
  final ElevationProfile profile;
  final double? position;
  final double low, high;
  const _ProfilePainter(this.profile, this.position, this.low, this.high);
  @override
  void paint(Canvas canvas, Size size) {
    final distance = max(1.0, profile.route.distance);
    final path = Path();
    var fresh = true;
    for (final (at, elevation) in profile.samples) {
      if (elevation == null) {
        fresh = true;
        continue;
      }
      final x = at / distance * size.width;
      final y =
          size.height -
          4 -
          (elevation - low) / max(1, high - low) * (size.height - 8);
      if (fresh) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
      fresh = false;
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = cyan
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
    if (position case final p?) {
      final x = (p / distance).clamp(0, 1) * size.width;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = green
          ..strokeWidth = 3,
      );
    }
  }

  @override
  bool shouldRepaint(_ProfilePainter oldDelegate) =>
      oldDelegate.profile != profile || oldDelegate.position != position;
}
