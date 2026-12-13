import 'package:checklist_me_pamasuka/components/secret_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Penyimpanan aman yang selalu gagal (Keystore rusak).
class _BrokenStorage implements FlutterSecureStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('keystore rusak');
}

/// Penyimpanan yang tidak pernah berhasil menyimpan permanen (Keystore rusak).
class _VolatileStore implements SecretStore {
  final Map<String, String> data = {};

  @override
  String? read(String key) => data[key];

  @override
  Future<bool> write(String key, String value) async {
    data[key] = value;
    return false;
  }

  @override
  Future<void> delete(String key) async => data.remove(key);
}

Future<SharedPreferences> _prefs(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('isSecretKey', () {
    test('mengenali kunci token dan hash PIN saja', () {
      expect(isSecretKey('device_token_UPD-178'), isTrue);
      expect(isSecretKey('pin_local_UPD-178'), isTrue);
      expect(isSecretKey('ttc_sudiang_photos'), isFalse);
      expect(isSecretKey('draft_UPD-178'), isFalse);
    });
  });

  group('MemorySecretStore', () {
    test('baca, tulis, hapus', () async {
      final store = MemorySecretStore({'a': '1'});
      expect(store.read('a'), '1');
      expect(await store.write('b', '2'), isTrue);
      expect(store.read('b'), '2');
      await store.delete('a');
      expect(store.read('a'), isNull);
    });
  });

  group('migrateSecretsFromPrefs', () {
    test('memindahkan token dan hash PIN lalu menghapusnya dari prefs', () async {
      final prefs = await _prefs({
        'device_token_UPD-1': 'tok',
        'pin_local_UPD-1': '{"s":"a","h":"b"}',
        'draft_UPD-1': 'isi draf',
      });
      final store = MemorySecretStore();

      final moved = await migrateSecretsFromPrefs(prefs, store);

      expect(moved, 2);
      expect(store.read('device_token_UPD-1'), 'tok');
      expect(store.read('pin_local_UPD-1'), '{"s":"a","h":"b"}');
      expect(prefs.getString('device_token_UPD-1'), isNull);
      expect(prefs.getString('pin_local_UPD-1'), isNull);
      expect(prefs.getString('draft_UPD-1'), 'isi draf');
    });

    test('nilai yang sudah ada di store lebih baru dan tidak ditimpa', () async {
      final prefs = await _prefs({'device_token_UPD-1': 'lama'});
      final store = MemorySecretStore({'device_token_UPD-1': 'baru'});

      await migrateSecretsFromPrefs(prefs, store);

      expect(store.read('device_token_UPD-1'), 'baru');
      expect(prefs.getString('device_token_UPD-1'), isNull);
    });

    test('bila belum tersimpan permanen, nilai lama dibiarkan di prefs', () async {
      final prefs = await _prefs({'device_token_UPD-1': 'tok'});
      final store = _VolatileStore();

      final moved = await migrateSecretsFromPrefs(prefs, store);

      expect(moved, 0);
      expect(prefs.getString('device_token_UPD-1'), 'tok');
      // Tetap bisa dibaca selama aplikasi berjalan.
      expect(store.read('device_token_UPD-1'), 'tok');
    });

    test('tanpa kunci rahasia tidak ada yang berubah', () async {
      final prefs = await _prefs({'draft_UPD-1': 'x'});
      expect(await migrateSecretsFromPrefs(prefs, MemorySecretStore()), 0);
      expect(prefs.getString('draft_UPD-1'), 'x');
    });
  });

  group('SecureSecretStore', () {
    test('init memuat isi penyimpanan aman ke cache', () async {
      FlutterSecureStorage.setMockInitialValues({'device_token_A': 't'});
      final store = SecureSecretStore();

      await store.init();

      expect(store.persistent, isTrue);
      expect(store.read('device_token_A'), 't');
    });

    test('write tersimpan permanen dan terbaca instance lain', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final store = SecureSecretStore();
      await store.init();

      expect(await store.write('pin_local_A', 'hash'), isTrue);

      final other = SecureSecretStore();
      await other.init();
      expect(other.read('pin_local_A'), 'hash');
    });

    test('Keystore rusak: hanya di memori, tidak melempar error', () async {
      final store = SecureSecretStore(_BrokenStorage());

      await store.init();

      expect(store.persistent, isFalse);
      expect(await store.write('device_token_A', 't'), isFalse);
      expect(store.read('device_token_A'), 't');
      await store.delete('device_token_A');
      expect(store.read('device_token_A'), isNull);
    });

    test('delete menghapus dari cache dan penyimpanan', () async {
      FlutterSecureStorage.setMockInitialValues({'device_token_A': 't'});
      final store = SecureSecretStore();
      await store.init();

      await store.delete('device_token_A');

      expect(store.read('device_token_A'), isNull);
      final other = SecureSecretStore();
      await other.init();
      expect(other.read('device_token_A'), isNull);
    });
  });
}
