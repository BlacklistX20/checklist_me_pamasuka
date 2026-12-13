import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Awalan kunci rahasia perangkat (diikuti ID site).
const String deviceTokenKeyPrefix = 'device_token_';
const String localPinKeyPrefix = 'pin_local_';

bool isSecretKey(String key) =>
    key.startsWith(deviceTokenKeyPrefix) || key.startsWith(localPinKeyPrefix);

/// Tempat menyimpan rahasia perangkat (token perangkat, hash PIN lokal).
/// Pembacaan sinkron dari cache memori supaya pemanggil tidak perlu async.
abstract class SecretStore {
  String? read(String key);

  /// Menyimpan [value]. Mengembalikan true bila tersimpan permanen, false bila
  /// hanya bertahan di memori selama aplikasi berjalan.
  Future<bool> write(String key, String value);

  Future<void> delete(String key);
}

/// Penyimpanan di memori saja; dipakai untuk tes.
class MemorySecretStore implements SecretStore {
  final Map<String, String> _data;
  MemorySecretStore([Map<String, String>? initial]) : _data = {...?initial};

  @override
  String? read(String key) => _data[key];

  @override
  Future<bool> write(String key, String value) async {
    _data[key] = value;
    return true;
  }

  @override
  Future<void> delete(String key) async => _data.remove(key);
}

/// Android Keystore lewat flutter_secure_storage. Seluruh isi dibaca ke memori
/// saat [init]. Bila Keystore tidak bisa dipakai, rahasia hanya disimpan di
/// memori (tidak pernah ke penyimpanan biasa); PIN harus diverifikasi online
/// lagi setelah aplikasi dibuka ulang.
class SecureSecretStore implements SecretStore {
  final FlutterSecureStorage _storage;
  final Map<String, String> _cache = {};
  bool _persistent = true;

  SecureSecretStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  /// False bila Keystore gagal dipakai dan penyimpanan hanya di memori.
  bool get persistent => _persistent;

  Future<void> init() async {
    try {
      _cache
        ..clear()
        ..addAll(await _storage.readAll());
    } catch (e) {
      _persistent = false;
      debugPrint('Penyimpanan aman tidak tersedia, memakai memori saja: $e');
    }
  }

  @override
  String? read(String key) => _cache[key];

  @override
  Future<bool> write(String key, String value) async {
    _cache[key] = value;
    if (!_persistent) return false;
    try {
      await _storage.write(key: key, value: value);
      return true;
    } catch (e) {
      debugPrint('Gagal menyimpan rahasia ke penyimpanan aman: $e');
      return false;
    }
  }

  @override
  Future<void> delete(String key) async {
    _cache.remove(key);
    if (!_persistent) return;
    try {
      await _storage.delete(key: key);
    } catch (e) {
      debugPrint('Gagal menghapus rahasia dari penyimpanan aman: $e');
    }
  }
}

/// Memindahkan token dan hash PIN lama dari SharedPreferences ke [store].
/// Nilai di SharedPreferences baru dihapus setelah tersimpan permanen di [store];
/// bila belum bisa permanen, nilai lama dibiarkan dan dicoba lagi saat berikutnya.
/// Mengembalikan jumlah nilai yang dipindahkan.
Future<int> migrateSecretsFromPrefs(SharedPreferences prefs, SecretStore store) async {
  var moved = 0;
  for (final key in prefs.getKeys().toList()) {
    if (!isSecretKey(key)) continue;
    final value = prefs.getString(key);
    if (value == null) continue;

    // Nilai yang sudah ada di store lebih baru daripada salinan lama di prefs.
    final persisted = store.read(key) != null || await store.write(key, value);
    if (persisted && await prefs.remove(key)) moved++;
  }
  return moved;
}
