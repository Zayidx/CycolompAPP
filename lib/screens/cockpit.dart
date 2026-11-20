import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../models/ride.dart';
import '../providers/cyclo.dart';
import '../widgets/outdoor.dart';
import '../widgets/climb.dart';
import 'dialogs.dart';

class Cockpit extends StatelessWidget {
  const Cockpit({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<Cyclo>();
    final idle = app.state == RideState.idle,
        paused = app.state == RideState.paused;
    final turn = app.turn;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            children: [
              if (app.route != null) ...[
                Panel(
                  border: green,
                  child: Row(
                    children: [
                      Icon(
                        app.offRoute
                            ? LucideIcons.alertTriangle
                            : turn == null
                            ? LucideIcons.navigation
                            : turn.right
                            ? LucideIcons.cornerUpRight
                            : LucideIcons.cornerUpLeft,
                        color: green,
                        size: 30,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              app.offRoute
                                  ? 'Return to route'
                                  : turn?.instruction ?? 'Follow route',
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 17,
                              ),
                            ),
                            Text(
                              app.route!.title,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: muted),
                            ),
                          ],
                        ),
                      ),
                      if (turn != null && !app.offRoute)
                        Text(
                          '${app.turnMeters.round()} m',
                          style: digits(22, green),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                ClimbCard(
                  app.profile(app.route!),
                  position: app.gpsReady && !app.offRoute
                      ? app.routeProgress
                      : null,
                ),
                const SizedBox(height: 10),
              ],
              if (!app.gpsReady)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      const Icon(LucideIcons.satellite, size: 15, color: amber),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          app.gpsError == null
                              ? 'Acquiring a precise GPS fix'
                              : errorText(app.gpsError!),
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                      ),
                      if (app.gpsError != null)
                        TextButton(
                          onPressed: () => app.ensureGps(),
                          child: const Text('ENABLE GPS'),
                        ),
                    ],
                  ),
                ),
              Metric(
                'SPEED',
                decimal(app.speed),
                'km/h',
                LucideIcons.gauge,
                size: 62,
                detail: Comparison(
                  decimal(app.avgSpeed),
                  decimal(app.maxSpeed),
                  'km/h',
                ),
              ),
              const SizedBox(height: 9),
              Metric(
                'HEART RATE',
                app.bpm?.toString() ?? '--',
                'bpm',
                LucideIcons.heartPulse,
                accent: red,
                size: 50,
                detail: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            app.sensorName,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: muted),
                          ),
                        ),
                        if (app.bpm != null) Tag(app.zone, red),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Comparison(
                      app.avgHr == 0 ? '--' : app.avgHr.toStringAsFixed(0),
                      app.maxHr == 0 ? '--' : '${app.maxHr}',
                      'bpm',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: Metric(
                      'DISTANCE',
                      decimal(app.distance / 1000, 2),
                      'km',
                      LucideIcons.route,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Metric(
                      'RIDE TIME',
                      clock(app.seconds),
                      '',
                      LucideIcons.timer,
                      accent: green,
                      detail: Text(
                        'Moving ${clock(app.movingSeconds)} / Total ${clock(app.elapsedSeconds)}',
                        style: const TextStyle(fontSize: 10, color: muted),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: Metric(
                      'ELEVATION',
                      app.elevation?.toStringAsFixed(0) ?? '--',
                      'm',
                      LucideIcons.mountain,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Metric(
                      'CALORIES',
                      app.calories.toStringAsFixed(0),
                      'kcal',
                      LucideIcons.flame,
                      accent: amber,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 3, 14, 9),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: app.recording && !app.busy ? app.lap : null,
                  child: Text(app.laps == 0 ? 'LAP' : 'LAP ${app.laps}'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: idle ? green : amber,
                    foregroundColor: background,
                    minimumSize: const Size(0, 54),
                  ),
                  onPressed: app.busy
                      ? null
                      : app.recovered
                      ? () => perform(context, app.resumeRecovered)
                      : app.state == RideState.stopped
                      ? null
                      : idle
                      ? () => perform(context, app.start)
                      : paused
                      ? app.resume
                      : app.pause,
                  child: Text(
                    idle
                        ? 'START'
                        : paused || app.recovered
                        ? 'RESUME'
                        : 'PAUSE',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.4,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: red,
                    foregroundColor: background,
                  ),
                  onPressed: idle || app.busy
                      ? null
                      : () => perform(context, () async {
                          await app.stop();
                          if (context.mounted) {
                            await saveRideDialog(context, app);
                          }
                        }),
                  child: Text(app.state == RideState.stopped ? 'SAVE' : 'STOP'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class Comparison extends StatelessWidget {
  final String avg, max, unit;
  const Comparison(this.avg, this.max, this.unit, {super.key});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: _value('AVG', avg)),
      const SizedBox(width: 12),
      Expanded(child: _value('MAX', max)),
    ],
  );
  Widget _value(String label, String value) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Row(
      children: [
        Text(
          label,
          style: const TextStyle(
            color: muted,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(width: 7),
        Text(value, style: digits(15)),
        const SizedBox(width: 4),
        Text(unit, style: const TextStyle(color: muted, fontSize: 11)),
      ],
    ),
  );
}
