import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:forui/forui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'components/app_notifier.dart';
import 'components/app_theme.dart';
import 'components/pin_auth.dart';
import 'components/secret_store.dart';
import 'pages/home_page.dart';

// Batas skala font sistem. Mengikuti pengaturan font pengguna, tetapi dibatasi agar
// tata letak form padat tidak pecah.
const double _minTextScale = 0.85;
const double _maxTextScale = 1.5;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final key = kDebugMode ? 'SCRIPT_URL_DEV' : 'SCRIPT_URL';

  try {
    await dotenv.load(fileName: '.env', isOptional: true);

    if (kDebugMode) {
      // Semua halaman membaca SCRIPT_URL. Saat debug, arahkan key itu
      // ke server development. Nilai kosong juga harus menimpa URL produksi.
      final devUrl = dotenv.env[key]?.trim() ?? '';

      await dotenv.load(
        fileName: '.env',
        isOptional: true,
        mergeWith: {'SCRIPT_URL': devUrl},
      );
    }

    if ((dotenv.env['SCRIPT_URL'] ?? '').trim().isEmpty) {
      AppNotifier.error(
        '$key belum diisi di file .env. '
            'Sinkronisasi dan pengiriman ke server belum tersedia.',
        duration: const Duration(seconds: 10),
      );
    }
  } catch (e) {
    debugPrint('Gagal memuat konfigurasi server: $e');

    // Jika pemilihan server gagal, hentikan startup sebelum halaman
    // yang dapat mengirim request dibuka.
    runApp(
      MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Konfigurasi server gagal dimuat. '
                      'Periksa file .env dan nilai $key, lalu jalankan ulang aplikasi.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return;
  }

  // Token perangkat dan hash PIN lokal disimpan di Android Keystore, bukan
  // SharedPreferences. Nilai lama dipindahkan satu kali saat pertama dibuka.
  final secrets = SecureSecretStore();
  await secrets.init();
  try {
    await migrateSecretsFromPrefs(await SharedPreferences.getInstance(), secrets);
  } catch (e) {
    debugPrint('Migrasi token dan hash PIN gagal: $e');
  }
  PinAuth.store = secrets;

  runApp(const ChecklistGedungApp());
}

class ChecklistGedungApp extends StatelessWidget {
  const ChecklistGedungApp({super.key});

  static const Color primaryRed = Color(0xFFE71E26);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Checklist Gedung',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: primaryRed,
          primary: primaryRed,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: primaryRed,
          foregroundColor: Colors.white,
        ),
      ),
      builder: (context, child) {
        final mq = MediaQuery.of(context);

        return MediaQuery(
          data: mq.copyWith(
            textScaler: mq.textScaler.clamp(
              minScaleFactor: _minTextScale,
              maxScaleFactor: _maxTextScale,
            ),
          ),
          child: FTheme(
            data: AppTheme.forui,
            child: AppNotificationHost(child: child!),
          ),
        );
      },
      home: const HomePage(),
    );
  }
}