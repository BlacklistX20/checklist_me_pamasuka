import 'dart:convert';
import 'dart:io';

import 'package:checklist_me_pamasuka/components/apps_script_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _url = 'https://script.example.com/exec';

Map<String, dynamic> _payload() => {
      'site_target': 'TTC Uji',
      'token': 'tok',
      'data': {'Site ID': 'UPD-1', 'ID': 'R-1'},
    };

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _decode(http.Response r) =>
    jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;

/// Menjalankan [body] dengan server palsu. [handler] menerima isi JSON
/// permintaan; [requests] mencatat nama aksi tiap permintaan.
Future<T> _withServer<T>(
  List<String> requests,
  Future<http.Response> Function(Map<String, dynamic> request) handler,
  Future<T> Function() body,
) {
  return http.runWithClient(
    body,
    () => MockClient((request) async {
      final json = jsonDecode(request.body) as Map<String, dynamic>;
      requests.add((json['action'] ?? 'kirim').toString());
      return handler(json);
    }),
  );
}

Map<String, dynamic> _stored(bool stored) => {
      'status': 'success',
      'siteId': 'UPD-1',
      'reportId': 'R-1',
      'stored': stored,
    };

void main() {
  group('AppsScriptClient.postJson', () {
    test('balasan sukses dikembalikan apa adanya tanpa cek status', () async {
      final requests = <String>[];
      final response = await _withServer(
        requests,
        (_) async => _json({'status': 'success', 'message': 'ok'}),
        () => AppsScriptClient.postJson(_url, _payload()),
      );
      expect(_decode(response)['message'], 'ok');
      expect(requests, ['kirim']);
    });

    test('auth_required dikembalikan langsung agar PIN diminta ulang', () async {
      final requests = <String>[];
      final response = await _withServer(
        requests,
        (_) async => _json({'status': 'error', 'code': 'auth_required'}),
        () => AppsScriptClient.postJson(_url, _payload()),
      );
      expect(_decode(response)['code'], 'auth_required');
      expect(requests, ['kirim']);
    });

    test('error server + status belum tersimpan -> error asli dikembalikan', () async {
      final requests = <String>[];
      final response = await _withServer(
        requests,
        (json) async => json['action'] == 'checkReportStatus'
            ? _json(_stored(false))
            : _json({'status': 'error', 'message': 'Validasi gagal'}),
        () => AppsScriptClient.postJson(_url, _payload()),
      );
      expect(_decode(response)['message'], 'Validasi gagal');
      expect(requests, ['kirim', 'checkReportStatus']);
    });

    test('respons terputus tetapi baris sudah tersimpan -> sukses', () async {
      final requests = <String>[];
      final response = await _withServer(
        requests,
        (json) async {
          if (json['action'] == 'checkReportStatus') return _json(_stored(true));
          throw const SocketException('putus');
        },
        () => AppsScriptClient.postJson(_url, _payload()),
      );
      expect(_decode(response)['status'], 'success');
      expect(_decode(response)['message'], 'Laporan sudah tersimpan di spreadsheet.');
    });

    test('error server tidak ditimpa pesan umum saat cek status gagal', () async {
      final requests = <String>[];
      final response = await _withServer(
        requests,
        (json) async {
          if (json['action'] == 'checkReportStatus') {
            throw const SocketException('putus');
          }
          return _json({'status': 'error', 'message': 'Validasi gagal'});
        },
        () => AppsScriptClient.postJson(_url, _payload()),
      );
      expect(_decode(response)['message'], 'Validasi gagal');
    });

    test('tanpa jawaban sama sekali -> StateError status belum terkonfirmasi', () async {
      final requests = <String>[];
      await expectLater(
        _withServer(
          requests,
          (_) async => throw const SocketException('putus'),
          () => AppsScriptClient.postJson(_url, _payload()),
        ),
        throwsA(isA<StateError>()),
      );
    });
  });
}
