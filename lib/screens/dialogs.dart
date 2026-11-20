import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../models/ride.dart';
import '../providers/cyclo.dart';
import '../widgets/outdoor.dart';

Future<void> settingsDialog(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => const _Settings(),
);

class _Settings extends StatelessWidget {
  const _Settings();
  @override
  Widget build(BuildContext context) {
    final app = context.watch<Cyclo>();
    void update(VoidCallback change) {
      change();
      perform(context, app.settings);
    }

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Settings', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: orange,
                foregroundColor: background,
              ),
              onPressed: app.stravaBusy
                  ? null
                  : () => perform(context, app.connectStrava),
              icon: const Icon(LucideIcons.activity),
              label: Text(
                app.stravaBusy
                    ? 'CONNECTING…'
                    : app.strava.linked
                    ? 'STRAVA LINKED · RECONNECT'
                    : 'CONNECT WITH STRAVA',
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Button & alert beeps'),
              value: app.beep,
              onChanged: (v) => update(() => app.beep = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Voice guidance & reminders'),
              value: app.tts,
              onChanged: (v) => update(() => app.tts = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Haptic vibration'),
              value: app.vibration,
              onChanged: (v) => update(() => app.vibration = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Keep screen awake during rides'),
              value: app.keepAwake,
              onChanged: (v) => update(() => app.keepAwake = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('GPS auto-pause'),
              subtitle: const Text(
                'Pause below 2 km/h for 6 seconds. Resume at 4 km/h for 2 seconds.',
              ),
              value: app.autoPause,
              onChanged: (value) =>
                  perform(context, () => app.setAutoPause(value)),
            ),
            const Text(
              'Hydration reminder',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final n in [10, 15, 20, 30])
                  ChoiceChip(
                    label: Text('${n}m'),
                    selected: app.hydration == n,
                    onSelected: (_) => update(() => app.changeHydration(n)),
                  ),
              ],
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Maximum heart rate'),
              trailing: Text('${app.maxHrSetting} bpm', style: digits(16)),
              onTap: () => _number(
                context,
                'Maximum heart rate (bpm)',
                app.maxHrSetting,
                80,
                240,
                (v) => update(() => app.maxHrSetting = v),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Rider weight'),
              trailing: Text('${app.weight.round()} kg', style: digits(16)),
              onTap: () => _number(
                context,
                'Rider weight (kg)',
                app.weight.round(),
                25,
                250,
                (v) => update(() => app.weight = v.toDouble()),
              ),
            ),
            OutlinedButton.icon(
              onPressed: Geolocator.openAppSettings,
              icon: const Icon(LucideIcons.mapPin),
              label: const Text('SYSTEM LOCATION PERMISSIONS'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _number(
    BuildContext context,
    String label,
    int initial,
    int min,
    int max,
    ValueChanged<int> save,
  ) async {
    final result = await showDialog<int>(
      context: context,
      builder: (_) => _NumberDialog(label, initial, min, max),
    );
    if (context.mounted && result != null) {
      save(result);
    }
  }
}

class _NumberDialog extends StatefulWidget {
  final String label;
  final int initial, min, max;
  const _NumberDialog(this.label, this.initial, this.min, this.max);
  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  late final controller = TextEditingController(text: '${widget.initial}');
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = int.tryParse(controller.text);
    return AlertDialog(
      title: Text(widget.label),
      content: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(helperText: '${widget.min}–${widget.max}'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('CANCEL'),
        ),
        FilledButton(
          onPressed: value != null && value >= widget.min && value <= widget.max
              ? () => Navigator.pop(context, value)
              : null,
          child: const Text('SAVE'),
        ),
      ],
    );
  }
}

Future<void> saveRideDialog(BuildContext context, Cyclo app) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SaveRide(app),
    );

class _SaveRide extends StatefulWidget {
  final Cyclo app;
  const _SaveRide(this.app);
  @override
  State<_SaveRide> createState() => _SaveRideState();
}

class _SaveRideState extends State<_SaveRide> {
  late final TextEditingController controller;
  bool auto = false, saving = false;
  String? error;
  @override
  void initState() {
    super.initState();
    final date = widget.app.started.toLocal();
    String pad(int n) => n.toString().padLeft(2, '0');
    controller = TextEditingController(
      text:
          'Ride ${date.year}-${pad(date.month)}-${pad(date.day)}, ${pad(date.hour)}:${pad(date.minute)}',
    );
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        title: const Text('SAVE RIDE ACTIVITY'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (label, value) in [
                ('Distance', '${decimal(app.distance / 1000, 2)} km'),
                ('Ride time', clock(app.seconds)),
                ('Moving time', clock(app.movingSeconds)),
                ('Total time', clock(app.elapsedSeconds)),
                ('Avg Speed', '${decimal(app.avgSpeed)} km/h'),
                ('Max Speed', '${decimal(app.maxSpeed)} km/h'),
                ('Avg HR', app.avgHr == 0 ? '--' : '${app.avgHr.round()} bpm'),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(label),
                      Text(value, style: digits(14)),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                enabled: !saving,
                maxLength: 100,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Ride Title',
                  border: OutlineInputBorder(),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Strava: Auto upload after save'),
                subtitle: app.strava.linked
                    ? null
                    : const Text('Connect Strava in Settings'),
                value: auto,
                onChanged: !app.strava.linked || saving
                    ? null
                    : (v) => setState(() => auto = v),
              ),
              if (error != null)
                Text(error!, style: const TextStyle(color: red)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving
                ? null
                : () async {
                    setState(() {
                      saving = true;
                      error = null;
                    });
                    try {
                      await app.discard();
                      if (context.mounted) Navigator.pop(context);
                    } catch (e) {
                      if (mounted) {
                        setState(() {
                          saving = false;
                          error = errorText(e);
                        });
                      }
                    }
                  },
            child: const Text('Discard'),
          ),
          FilledButton(
            onPressed: saving || controller.text.trim().isEmpty
                ? null
                : () async {
                    setState(() {
                      saving = true;
                      error = null;
                    });
                    try {
                      await app.save(controller.text.trim(), autoUpload: auto);
                      if (context.mounted) {
                        Navigator.pop(context);
                      }
                    } catch (e) {
                      if (mounted) {
                        setState(() {
                          saving = false;
                          error = errorText(e);
                        });
                      }
                    }
                  },
            child: Text(saving ? 'SAVING…' : 'SAVE'),
          ),
        ],
      ),
    );
  }
}
