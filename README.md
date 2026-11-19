# CYCLO PRO

Bike computer Flutter untuk Android dan iOS. Cockpit menampilkan metrik GPS dan detak jantung. Map memuat tile OpenStreetMap atau Esri World Imagery, dengan garis rute GPX dan posisi sepeda. Routes menyimpan rute impor. HR Sensor mendukung BLE Heart Rate Service dan simulasi. History menyimpan ride ke SQLite, mengekspor GPX, dan menampilkan hasil upload Strava.

## Menjalankan

Gunakan Flutter stable 3.50 atau lebih baru, Android SDK yang sesuai dengan Flutter, dan perangkat dengan GPS. iOS memerlukan macOS dan Xcode. Buka folder yang berisi `pubspec.yaml` sebagai proyek Flutter.

```sh
flutter pub get
flutter analyze
flutter test
flutter run
flutter build apk --debug
```

Pada Android, mulai ride saat aplikasi terlihat agar Geolocator bisa memulai foreground service. Izinkan lokasi presisi dan Nearby devices jika memasangkan perangkat BLE. Izin background bisa dikelola dari tombol **System Location Permissions** di Settings. Matikan **Keep screen awake during rides** untuk menguji layar terkunci. Di iOS, izinkan lokasi dan Bluetooth, lalu uji tracking pada iPhone fisik. Sistem operasi dapat menghentikan sesi ketika pengguna memaksa aplikasi tutup. Aktivitas ditulis ke database ketika tombol **Save** ditekan.

## Strava

1. Daftarkan aplikasi di [Strava API Settings](https://www.strava.com/settings/api). Gunakan domain HTTPS broker sebagai **Authorization Callback Domain**, tanpa skema atau path.
2. Setel variabel lingkungan `STRAVA_CLIENT_ID` dan `STRAVA_CLIENT_SECRET` di server. Jalankan `dart run tool/strava_token_broker.dart` di server dan arahkan HTTPS `POST /token` ke broker loopback (port 8080 secara default, bisa diatur dengan `PORT`). Terapkan rate limit pada reverse proxy dan hindari mencatat badan permintaan atau respons token.
3. Jalankan Flutter dengan client ID dan URL endpoint broker. Client secret hanya digunakan oleh broker.
4. Buka **Settings → Connect with Strava** dan setujui izin upload. Saat menyimpan ride, aktifkan auto-upload atau gunakan **Upload** di History.

```sh
flutter run --dart-define=STRAVA_CLIENT_ID=12345 --dart-define=STRAVA_TOKEN_BROKER=https://strava.example.org/token
```

Callback OAuth menggunakan `id.cyclopro.oauth://<domain-broker>/callback`. Aplikasi memvalidasi state dan scope, menyimpan token di secure storage, serta me-refresh token sebelum kedaluwarsa. Status upload diperbarui setelah Strava mengembalikan activity ID. Retry melanjutkan pemeriksaan upload yang sudah memiliki ID.

## Struktur

```text
lib/
  main.dart
  models/ride.dart
  providers/cyclo.dart
  screens/
    cockpit.dart
    dialogs.dart
    heart_rate.dart
    library.dart
    map.dart
  services/
    alerts.dart
    gpx.dart
    sensors.dart
    storage.dart
    strava.dart
  widgets/outdoor.dart
android/app/src/main/AndroidManifest.xml
ios/Runner/Info.plist
tool/strava_token_broker.dart
```

Instruksi belokan diturunkan dari geometri GPX. Aplikasi memberi indikator saat keluar dari rute dan menggunakan tile peta online. Jarak difilter berdasarkan akurasi dan perpindahan GPS, gradien diperhalus dari perubahan ketinggian, dan kalori diperkirakan dari durasi, kecepatan rata-rata, dan berat pengendara. Zona HR menggunakan nilai Max HR yang bisa diubah di Settings.

