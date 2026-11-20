import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../providers/cyclo.dart';
import '../widgets/outdoor.dart';
import '../services/offline_maps.dart';

class RideMap extends StatefulWidget {
  const RideMap({super.key});
  @override
  State<RideMap> createState() => _RideMapState();
}

class _RideMapState extends State<RideMap> {
  final _controller = MapController();
  bool _follow = true, _ready = false;
  String? _layer;
  Cyclo? _app;
  LatLng? _last;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = context.read<Cyclo>();
    if (_app == app) {
      return;
    }
    _app?.removeListener(_move);
    _app = app;
    app.addListener(_move);
  }

  LatLng? _fix(Cyclo app) {
    final p = app.position;
    return p == null || !app.gpsReady ? null : LatLng(p.latitude, p.longitude);
  }

  void _move() {
    if (!_ready || !_follow || _app == null) {
      return;
    }
    final fix = _fix(_app!);
    if (fix == null || fix == _last) {
      return;
    }
    final first = _last == null;
    _last = fix;
    _controller.move(fix, first ? 16 : _controller.camera.zoom);
  }

  @override
  void dispose() {
    _app?.removeListener(_move);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<Cyclo>();
    final pack = app.offline[app.route?.id];
    final layer = _layer ?? (pack == null ? 'street' : 'offline');
    final local = layer == 'offline' ? pack : null;
    final satellite = layer == 'satellite';
    final fix = _fix(app), route = app.route;
    final segments = <int, List<LatLng>>{};
    for (final point in route?.points ?? const []) {
      segments.putIfAbsent(point.segment, () => []).add(point.location);
    }
    return Stack(
      children: [
        Positioned.fill(
          child: FlutterMap(
            mapController: _controller,
            options: MapOptions(
              initialCenter:
                  fix ??
                  route?.points.first.location ??
                  const LatLng(-6.1754, 106.8272),
              initialZoom: fix == null && route == null ? 11 : 15,
              onMapReady: () {
                _ready = true;
                _move();
              },
              onPositionChanged: (_, gesture) {
                if (gesture && _follow) {
                  setState(() => _follow = false);
                }
              },
            ),
            children: [
              TileLayer(
                key: ValueKey((local?.folder.path, satellite)),
                tileProvider: local == null ? null : LocalMapTiles(),
                minNativeZoom: local?.minZoom ?? 0,
                userAgentPackageName: 'id.cyclopro.cyclo_pro',
                maxNativeZoom: local?.maxZoom ?? 19,
                urlTemplate:
                    local?.template ??
                    (satellite
                        ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'
                        : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'),
              ),
              if (segments.isNotEmpty)
                PolylineLayer(
                  polylines: [
                    for (final points in segments.values.where(
                      (p) => p.length > 1,
                    ))
                      Polyline(
                        points: points,
                        strokeWidth: 5,
                        borderStrokeWidth: 2,
                        borderColor: background,
                        color: cyan,
                      ),
                  ],
                ),
              if (fix != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: fix,
                      width: 44,
                      height: 44,
                      child: Transform.rotate(
                        angle: app.heading * pi / 180,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            color: background,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.navigation_rounded,
                            color: cyan,
                            size: 31,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        Positioned(
          left: 12,
          top: 12,
          child: Panel(
            padding: const EdgeInsets.all(4),
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 7),
                ),
              ),
              segments: [
                const ButtonSegment(value: 'street', label: Text('STREET')),
                const ButtonSegment(value: 'satellite', label: Text('SATELIT')),
                if (pack != null)
                  const ButtonSegment(value: 'offline', label: Text('OFFLINE')),
              ],
              selected: {pack == null && layer == 'offline' ? 'street' : layer},
              onSelectionChanged: (v) => setState(() => _layer = v.first),
            ),
          ),
        ),
        Positioned(
          right: 12,
          top: 12,
          child: IconButton.filled(
            tooltip: 'Follow GPS',
            onPressed: () {
              if (fix == null) {
                app.ensureGps();
                return;
              }
              setState(() => _follow = true);
              _last = null;
              _move();
            },
            icon: Icon(LucideIcons.locateFixed, color: _follow ? cyan : muted),
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 25,
          child: Container(
            decoration: BoxDecoration(
              color: background.withValues(alpha: .88),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: outline),
            ),
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    _value('SPEED', '${decimal(app.speed)} km/h'),
                    _value('HR', '${app.bpm ?? '--'} bpm', red),
                    _value('GRADIENT', '${decimal(app.gradient)}%'),
                  ],
                ),
                const SizedBox(height: 9),
                Row(
                  children: [
                    Tag(
                      app.gpsReady ? 'GPS: ACTIVE' : 'GPS: WAIT',
                      app.gpsReady ? green : amber,
                    ),
                    const Spacer(),
                    if (route != null)
                      Text(
                        app.offRoute
                            ? 'Off route'
                            : 'Route: ${decimal((app.remaining ?? route.distance) / 1000)} km',
                        style: const TextStyle(
                          color: cyan,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Positioned(
          bottom: 2,
          right: 4,
          child: ColoredBox(
            color: background.withValues(alpha: .86),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              child: Text(
                local?.attribution ??
                    (satellite
                        ? 'Imagery © Esri, Maxar, Earthstar Geographics and GIS contributors'
                        : '© OpenStreetMap contributors'),
                style: const TextStyle(fontSize: 10, color: Colors.white),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _value(String label, String value, [Color color = cyan]) => Expanded(
    child: Column(
      children: [
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 10,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, style: digits(19)),
        ),
      ],
    ),
  );
}
