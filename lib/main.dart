import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'models/ride.dart';
import 'providers/cyclo.dart';
import 'screens/cockpit.dart';
import 'screens/dialogs.dart';
import 'screens/heart_rate.dart';
import 'screens/library.dart';
import 'screens/map.dart';
import 'widgets/outdoor.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  runApp(
    ChangeNotifierProvider(
      create: (_) => Cyclo()..init(),
      child: const CycloPro(),
    ),
  );
}

class CycloPro extends StatelessWidget {
  const CycloPro({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'CYCLO PRO',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      colorScheme: const ColorScheme.dark(
        primary: cyan,
        onPrimary: background,
        surface: panel,
        error: red,
        onSurface: Colors.white,
        outline: outline,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: panel,
        indicatorColor: outline,
        height: 64,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected) ? cyan : muted,
          ),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: Colors.white,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    ),
    home: const _Home(),
  );
}

class _Home extends StatefulWidget {
  const _Home();
  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  int page = 0, lastReminder = 0;
  static const pages = [Cockpit(), RideMap(), Routes(), HeartRate(), History()];
  @override
  Widget build(BuildContext context) {
    final app = context.watch<Cyclo>();
    if (app.hydrationAlert != lastReminder) {
      lastReminder = app.hydrationAlert;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                Icon(LucideIcons.droplet, color: cyan),
                SizedBox(width: 10),
                Expanded(
                  child: Text('Hydration reminder · Time to drink water'),
                ),
              ],
            ),
            duration: Duration(seconds: 12),
          ),
        );
      });
    }
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 47,
        title: Row(
          children: [
            const Icon(LucideIcons.bike, color: cyan, size: 23),
            const SizedBox(width: 8),
            Text('CYCLO PRO', style: digits(18)),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(41),
          child: Container(
            height: 41,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: outline)),
            ),
            child: Row(
              children: [
                Icon(
                  LucideIcons.mapPin,
                  color: app.gpsReady ? green : muted,
                  size: 17,
                ),
                const SizedBox(width: 3),
                Text(
                  app.gpsReady ? '${app.position!.accuracy.round()}m' : '--m',
                  style: digits(12),
                ),
                const SizedBox(width: 6),
                if (app.recording)
                  const _RecordingTag()
                else
                  Tag(
                    app.state == RideState.paused
                        ? (app.autoPaused ? 'AUTO PAUSE' : 'PAUSE')
                        : app.gpsReady
                        ? 'READY'
                        : 'GPS',
                    app.state == RideState.paused
                        ? amber
                        : app.gpsReady
                        ? green
                        : muted,
                  ),
                const Spacer(),
                const Icon(LucideIcons.droplet, color: cyan, size: 17),
                const SizedBox(width: 4),
                Text(clock(app.drinkIn), style: digits(13)),
                const Spacer(),
                Tooltip(
                  message: app.sensor.device == null
                      ? 'Bluetooth sensor disconnected'
                      : app.sensorName,
                  child: Icon(
                    LucideIcons.bluetooth,
                    color: app.sensor.device != null ? cyan : muted,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                Tooltip(
                  message: app.strava.linked
                      ? 'Strava linked'
                      : 'Strava disconnected',
                  child: Icon(
                    LucideIcons.activity,
                    color: app.strava.linked ? orange : muted,
                    size: 19,
                  ),
                ),
                IconButton(
                  tooltip: 'Settings',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => settingsDialog(context),
                  icon: const Icon(LucideIcons.settings, size: 19),
                ),
              ],
            ),
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: !app.ready
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (app.recovered || app.recoveryError != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              app.recoveryError ??
                                  'Ride recovered · Resume or Save in Cockpit',
                              style: const TextStyle(color: amber),
                            ),
                          ),
                          if (app.recovered && page != 0)
                            TextButton(
                              onPressed: () => setState(() => page = 0),
                              child: const Text('COCKPIT'),
                            ),
                        ],
                      ),
                    ),
                  if (app.startupError != null)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        errorText(app.startupError!),
                        style: const TextStyle(color: amber),
                      ),
                    ),
                  Expanded(child: pages[page]),
                ],
              ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: page,
        onDestinationSelected: (i) {
          if (page != i) {
            app.press();
            setState(() => page = i);
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(LucideIcons.gauge),
            label: 'Cockpit',
          ),
          NavigationDestination(icon: Icon(LucideIcons.map), label: 'Map'),
          NavigationDestination(icon: Icon(LucideIcons.route), label: 'Routes'),
          NavigationDestination(
            icon: Icon(LucideIcons.heartPulse),
            label: 'HR Sensor',
          ),
          NavigationDestination(
            icon: Icon(LucideIcons.history),
            label: 'History',
          ),
        ],
      ),
    );
  }
}

class _RecordingTag extends StatefulWidget {
  const _RecordingTag();
  @override
  State<_RecordingTag> createState() => _RecordingTagState();
}

class _RecordingTagState extends State<_RecordingTag>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 750),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween<double>(begin: .43, end: 1).animate(_pulse),
    child: const Tag('● REC', red),
  );
}
