import 'dart:convert';

import 'package:checklist_me_pamasuka/components/pin_auth.dart';
import 'package:checklist_me_pamasuka/components/secret_store.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _site = 'UPD-178';

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<T> _withServer<T>(
    http.Response Function(Map<String, dynamic> request) handler,
    Future<T> Function() body,
    ) {
  return http.runWithClient(
    body,
        () => MockClient((request) async {
      return handler(jsonDecode(request.body) as Map<String, dynamic>);
    }),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    PinAuth.store = MemorySecretStore();
    dotenv.loadFromString(envString: 'SCRIPT_URL=https://script.example.com/exec');
  });

  group('hash PIN lokal', () {
    test('PIN benar cocok, PIN salah tidak', () async {
      await PinAuth.saveLocal(_site, '1234');

      expect(PinAuth.hasLocal(_site), isTrue);
      expect(PinAuth.matchLocal(_site, '1234'), isTrue);
      expect(PinAuth.matchLocal(_site, '1235'), isFalse);
    });

    test('belum ada hash lokal', () {
      expect(PinAuth.hasLocal(_site), isFalse);
      expect(PinAuth.matchLocal(_site, '1234'), isFalse);
    });

    test('PIN tidak tersimpan sebagai teks biasa dan salt berbeda tiap simpan', () async {
      await PinAuth.saveLocal(_site, '1234');
      final first = PinAuth.store.read('pin_local_$_site')!;
      await PinAuth.saveLocal(_site, '1234');
      final second = PinAuth.store.read('pin_local_$_site')!;

      expect(first.contains('1234'), isFalse);
      expect(jsonDecode(first)['s'], isNot(jsonDecode(second)['s']));
    });
  });

  group('token perangkat', () {
    test('null bila belum ada atau kosong', () async {
      expect(PinAuth.getToken(_site), isNull);
      await PinAuth.store.write('device_token_$_site', '');
      expect(PinAuth.getToken(_site), isNull);
    });

    test('terbaca bila ada', () async {
      await PinAuth.store.write('device_token_$_site', 'abc');
      expect(PinAuth.getToken(_site), 'abc');
    });
  });

  group('verifyOnServer', () {
    test('sukses menyimpan token baru', () async {
      final result = await _withServer(
            (_) => _json({'status': 'success', 'token': 'token-baru'}),
            () => PinAuth.verifyOnServer(_site, '1234'),
      );

      expect(result?.status, PinServerStatus.ok);
      expect(PinAuth.getToken(_site), 'token-baru');
    });

    test('PIN salah tidak mengubah token', () async {
      await PinAuth.store.write('device_token_$_site', 'lama');

      final result = await _withServer(
            (_) => _json({'status': 'error', 'code': 'wrong_pin'}),
            () => PinAuth.verifyOnServer(_site, '0000'),
      );

      expect(result?.status, PinServerStatus.wrong);
      expect(PinAuth.getToken(_site), 'lama');
    });

    test('not_configured menghapus token dan hash lokal', () async {
      await PinAuth.store.write('device_token_$_site', 'lama');
      await PinAuth.saveLocal(_site, '1234');

      final result = await _withServer(
            (_) => _json({'status': 'error', 'code': 'not_configured'}),
            () => PinAuth.verifyOnServer(_site, '1234'),
      );

      expect(result?.status, PinServerStatus.notConfigured);
      expect(PinAuth.getToken(_site), isNull);
      expect(PinAuth.hasLocal(_site), isFalse);
    });

    test('terkunci meneruskan pesan server', () async {
      final result = await _withServer(
            (_) => _json({'status': 'error', 'code': 'locked', 'message': 'Tunggu 5 menit.'}),
            () => PinAuth.verifyOnServer(_site, '1234'),
      );

      expect(result?.status, PinServerStatus.locked);
      expect(result?.message, 'Tunggu 5 menit.');
    });
  });
}