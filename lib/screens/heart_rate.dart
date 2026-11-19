import 'package:material_ui/material_ui.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../providers/cyclo.dart';
import '../widgets/outdoor.dart';

class HeartRate extends StatelessWidget {
  const HeartRate({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<Cyclo>();
    final connected = app.sensor.device;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Metric(
          'LIVE HEART RATE',
          app.bpm?.toString() ?? '--',
          'bpm',
          LucideIcons.heartPulse,
          size: 56,
          accent: red,
          detail: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(app.sensorName)),
                  if (connected != null) const Tag('CONNECTED', green),
                ],
              ),
              if (connected != null) ...[
                const SizedBox(height: 5),
                Text(connected.remoteId.str, style: digits(12, muted)),
                TextButton(
                  onPressed: app.sensorBusy
                      ? null
                      : () => perform(context, app.disconnect),
                  child: const Text('DISCONNECT'),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        StreamBuilder<bool>(
          stream: FlutterBluePlus.isScanning,
          initialData: FlutterBluePlus.isScanningNow,
          builder: (context, scan) {
            final scanning = scan.data ?? false;
            return FilledButton.icon(
              onPressed: app.sensorBusy
                  ? null
                  : () => perform(
                      context,
                      scanning ? FlutterBluePlus.stopScan : app.sensor.scan,
                    ),
              icon: const Icon(LucideIcons.bluetooth),
              label: Text(scanning ? 'STOP SCAN' : 'SCAN BLUETOOTH SENSORS'),
            );
          },
        ),
        StreamBuilder<List<ScanResult>>(
          stream: FlutterBluePlus.scanResults,
          initialData: FlutterBluePlus.lastScanResults,
          builder: (context, snapshot) {
            final results = [...snapshot.data ?? <ScanResult>[]]
              ..sort((a, b) => b.rssi.compareTo(a.rssi));
            return Column(
              children: [
                for (final result in results.where(
                  (r) => r.device != connected,
                ))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(LucideIcons.radio, color: cyan),
                    title: Text(
                      result.advertisementData.advName.isNotEmpty
                          ? result.advertisementData.advName
                          : result.device.platformName.isNotEmpty
                          ? result.device.platformName
                          : 'Heart rate sensor',
                    ),
                    subtitle: Text(
                      '${result.device.remoteId.str} · RSSI ${result.rssi} dBm',
                    ),
                    trailing: TextButton(
                      onPressed: app.sensorBusy
                          ? null
                          : () => perform(
                              context,
                              () => app.connect(result.device),
                            ),
                      child: const Text('Connect'),
                    ),
                  ),
              ],
            );
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Simulation Mode'),
          subtitle: const Text('Use simulated BPM for testing'),
          value: app.simulation,
          onChanged: app.sensorBusy
              ? null
              : (v) => perform(context, () => app.simulate(v)),
        ),
      ],
    );
  }
}
