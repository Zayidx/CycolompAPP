import 'dart:async';
import 'dart:io';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

class Gps {
  static Future<void> permission({bool prompt = false}) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw StateError('Enable device location');
    }
    var permission = await Geolocator.checkPermission();
    if (prompt && permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw StateError('Allow precise location in system settings');
    }
  }

  static Stream<Position> stream({required bool recording}) =>
      Geolocator.getPositionStream(
        locationSettings: Platform.isAndroid
            ? AndroidSettings(
                accuracy: LocationAccuracy.bestForNavigation,
                intervalDuration: const Duration(seconds: 1),
                foregroundNotificationConfig: recording
                    ? const ForegroundNotificationConfig(
                        notificationTitle: 'CYCLO PRO',
                        notificationText: 'Ride GPS tracking active',
                        enableWakeLock: true,
                        setOngoing: true,
                      )
                    : null,
              )
            : AppleSettings(
                accuracy: LocationAccuracy.bestForNavigation,
                activityType: ActivityType.fitness,
                pauseLocationUpdatesAutomatically: false,
                allowBackgroundLocationUpdates: recording,
                showBackgroundLocationIndicator: recording,
              ),
      );
}

class HrSensor {
  static final service = Guid('180d'), measurement = Guid('2a37');
  BluetoothDevice? device;
  StreamSubscription<List<int>>? _data;
  StreamSubscription<BluetoothConnectionState>? _state;
  static int? decode(List<int> data) {
    if (data.length < 2) {
      return null;
    }
    if ((data.first & 1) == 0) {
      return data[1];
    }
    return data.length < 3 ? null : data[1] | (data[2] << 8);
  }

  Future<void> scan() async {
    if (Platform.isAndroid) {
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
      ].request();
      if (statuses.values.any((status) => status.isPermanentlyDenied)) {
        throw StateError('Allow Nearby devices in system settings');
      }
    }
    if (await FlutterBluePlus.adapterState.firstWhere(
          (s) => s != BluetoothAdapterState.unknown,
        ) !=
        BluetoothAdapterState.on) {
      throw StateError('Enable Bluetooth');
    }
    await FlutterBluePlus.startScan(
      withServices: [service],
      timeout: const Duration(seconds: 12),
    );
  }

  Future<void> connect(
    BluetoothDevice target,
    void Function(int) onHr,
    void Function() onDisconnected,
  ) async {
    await FlutterBluePlus.stopScan();
    await disconnect();
    await target.connect(timeout: const Duration(seconds: 15));
    device = target;
    _state = target.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected && device == target) {
        device = null;
        unawaited(_data?.cancel());
        unawaited(_state?.cancel());
        onDisconnected();
      }
    });
    try {
      final services = await target.discoverServices();
      final characteristic = services
          .firstWhere((s) => s.uuid == service)
          .characteristics
          .firstWhere((c) => c.uuid == measurement);
      _data = characteristic.onValueReceived.listen((bytes) {
        final bpm = decode(bytes);
        if (bpm != null && bpm > 0) {
          onHr(bpm);
        }
      });
      await characteristic.setNotifyValue(true);
    } catch (_) {
      await disconnect();
      rethrow;
    }
  }

  Future<void> disconnect() async {
    final current = device;
    device = null;
    await _state?.cancel();
    await _data?.cancel();
    await current?.disconnect();
  }
}
