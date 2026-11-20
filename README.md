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

## Fitur gowes dan peta offline

- **Pemulihan ride:** Draft, statistik dan titik GPS baru ditulis ke SQLite setiap sekitar lima detik. Setelah aplikasi tertutup saat ride berlangsung, buka **Cockpit → Resume** untuk lanjut atau **Save** untuk menyimpan titik terakhir. Sesi setelah pemulihan memulai segmen GPX baru. Total waktu mencakup pause saat aplikasi berjalan; waktu selama aplikasi tertutup tidak ditambahkan.
- **Auto-pause:** Aktifkan **Settings → GPS auto-pause**. Ride dijeda setelah enam detik di bawah 2 km/jam dan dilanjutkan setelah dua detik pada 4 km/jam atau lebih. Pause manual tetap dilanjutkan lewat tombol **Resume**. **Moving** dihitung dari sampel GPS valid, **Ride** dari timer rekaman, dan **Total** mencakup jeda.
- **Peta offline:** Impor GPX di **Routes**, lalu pilih **Download Map** untuk memasukkan URL HTTPS XYZ raster dan atribusi dari penyedia yang mengizinkan prefetch offline. Alternatifnya, pilih **Import MBTiles** untuk file raster yang mencakup rute. CYCLO PRO menyalin tile sekitar rute pada zoom 12–15. File MBTiles yang cakupannya parsial hanya menampilkan area yang tersedia. Setelah paket siap, aktifkan rutenya dan buka **Map → Offline**. GPS dan garis GPX tetap bisa dipakai dalam mode ini. Tile Street publik OSM dan Esri yang sudah ada dipakai untuk tampilan online. URL/atribusi untuk dialog dapat dipraisi dengan `OFFLINE_TILE_URL` dan `OFFLINE_TILE_ATTRIBUTION`.
- **Profil tanjakan:** Pilih **Profile** pada rute untuk grafik elevasi GPX. Cockpit menampilkan posisi di grafik dan perkiraan kenaikan serta jarak ke puncak tanjakan berikutnya saat GPS mengikuti rute.
- **History:** Menu **Manage ride** menyediakan rename dan hapus lokal dengan konfirmasi. Aktivitas yang sudah diunggah tetap tersedia di Strava.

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

