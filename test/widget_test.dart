import 'dart:convert';
import 'dart:ui' show Size;
import 'package:cyclo_pro/main.dart';
import 'package:cyclo_pro/models/ride.dart';
import 'package:cyclo_pro/providers/cyclo.dart';
import 'package:cyclo_pro/services/gpx.dart';
import 'package:cyclo_pro/services/sensors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:xml/xml.dart';

void main() {
  testWidgets('cockpit and ride library render at phone width', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    GoogleFonts.config.allowRuntimeFetching = false;
    final app = Cyclo()
      ..ready = true
      ..beep = false
      ..vibration = false;
    addTearDown(app.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: app, child: const CycloPro()),
    );
    expect(find.text('CYCLO PRO'), findsOneWidget);
    expect(find.text('START'), findsOneWidget);
    expect(find.text('HEART RATE'), findsOneWidget);
    await tester.runAsync(GoogleFonts.pendingFonts);
    await tester.tap(find.text('Routes'));
    await tester.pumpAndSettle();
    expect(find.text('IMPORT GPX FILE'), findsOneWidget);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Saved rides will appear here'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('GPX round trip preserves segment boundaries and Garmin heart rate', () {
    final track = RouteTrack('ride', 'Coffee & climb', [
      TrackPoint(
        const LatLng(-6, 106),
        100,
        time: DateTime.utc(2026, 11, 20),
        hr: 151,
      ),
      TrackPoint(
        const LatLng(-6, 106.001),
        117,
        time: DateTime.utc(2026, 11, 20, 0, 1),
      ),
      TrackPoint(
        const LatLng(-5, 106),
        200,
        time: DateTime.utc(2026, 11, 20, 0, 2),
        segment: 1,
      ),
    ]);
    final xml = Gpx.encode(track);
    final doc = XmlDocument.parse(xml);
    final hr = doc.descendants.whereType<XmlElement>().singleWhere(
      (e) => e.name.local == 'hr',
    );
    expect(
      hr.namespaceUri,
      'http://www.garmin.com/xmlschemas/TrackPointExtension/v1',
    );
    expect(hr.innerText, '151');
    final result = Gpx.parse(utf8.encode(xml), 'Fallback');
    expect(result.title, track.title);
    expect(result.points.map((p) => p.segment), [0, 0, 1]);
    expect(result.points.first.hr, 151);
    expect(result.points.first.time, DateTime.utc(2026, 11, 20));
    expect(result.ascent, 17);
    expect(result.distance, inInclusiveRange(100, 120));
  });

  test(
    'GPX rte points produce a turn and malformed coordinates are rejected',
    () {
      final route = Gpx.parse(
        utf8.encode(
          '<gpx><rte><rtept lat="0" lon="0"/>'
          '<rtept lat=".001" lon="0"/><rtept lat=".001" lon=".001"/></rte></gpx>',
        ),
        'Route',
      );
      expect(route.title, 'Route');
      expect(route.turns.single.right, isTrue);
      expect(
        () => Gpx.parse(
          utf8.encode('<gpx><rte><rtept lat="NaN" lon="0"/></rte></gpx>'),
          'Bad',
        ),
        throwsFormatException,
      );
    },
  );

  test('BLE Heart Rate Measurement decodes 8-bit and 16-bit BPM', () {
    expect(HrSensor.decode([0, 148]), 148);
    expect(HrSensor.decode([1, 44, 1]), 300);
    expect(HrSensor.decode([1, 44]), isNull);
  });
}
