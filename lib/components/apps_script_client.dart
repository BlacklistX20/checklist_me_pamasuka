import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class AppsScriptClient {
  AppsScriptClient._();

  static const defaultTimeout = Duration(seconds: 25);

  /// Baca isi respons sebagai UTF-8. `response.body` memakai charset dari
  /// header sehingga huruf non-ASCII bisa rusak bila charset tidak dikirim.
  static String decode(http.Response response) =>
      utf8.decode(response.bodyBytes, allowMalformed: true);

  static Future<http.Response> get(
      String url, {
        Duration timeout = defaultTimeout,
      }) async {
    final uri = Uri.parse(url);
    final response = await http.get(uri).timeout(timeout);
    if (uri.queryParameters['action'] != 'getConfig') {
      return response;
    }
    if (response.statusCode != 200) {
      throw FormatException('Gagal mengambil konfigurasi (HTTP ${response.statusCode}). Periksa URL dan akses deployment Apps Script.');
    }
    final body = decode(response).trimLeft();
    if (body.isEmpty) {
      throw const FormatException('Respons getConfig kosong. Periksa fungsi doGet pada deployment aktif.');
    }
    if (body.startsWith('<')) {
      throw const FormatException('Respons getConfig berupa HTML. Periksa URL /exec dan izin akses deployment Apps Script.');
    }
    Object? result;
    try {
      result = jsonDecode(body);
    } on FormatException {
      throw const FormatException('Respons getConfig berisi JSON yang tidak valid. Periksa keluaran doGet pada deployment aktif.');
    }
    if (result is! Map<String, dynamic>) {
      throw const FormatException('Respons getConfig harus berupa objek JSON.');
    }
    if (result['status'] == 'error') {
      final message = result['message'];
      if (message is String && message.trim().isNotEmpty) {
        throw FormatException('Server menolak konfigurasi. ${message.trim()}');
      }
    }
    return response;
  }

  static Future<http.Response> _post(
      String url,
      Map<String, dynamic> payload,
      Duration timeout,
      ) async {
    final uri = Uri.parse(url);
    final request = http.Request('POST', uri)
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode(payload)
      ..followRedirects = false;
    final streamed = await request.send().timeout(timeout);
    var response = await http.Response.fromStream(streamed).timeout(timeout);
    var current = uri;
    for (var i = 0; i < 3 && (response.statusCode == 302 || response.statusCode == 303); i++) {
      final location = response.headers['location'];
      if (location == null) {
        break;
      }
      current = current.resolve(location);
      response = await http.get(current).timeout(timeout);
    }
    return response;
  }

  static Map<String, dynamic>? _reply(http.Response response) {
    if (response.statusCode != 200) {
      return null;
    }
    try {
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      return value is Map<String, dynamic> ? value : null;
    } on FormatException {
      return null;
    }
  }

  static Future<http.Response> postJson(
      String url,
      Map<String, dynamic> payload, {
        Duration timeout = defaultTimeout,
      }) async {
    final row = payload['data'];
    if (payload['action'] != null || row is! Map ||
        row['Site ID'] == null || row['ID'] == null) {
      return _post(url, payload, timeout);
    }

    final site = row['Site ID'].toString();
    final id = row['ID'].toString();
    http.Response? original;
    try {
      original = await _post(url, payload, timeout);
      final reply = _reply(original);
      if (reply?['status'] == 'success' || reply?['code'] == 'auth_required' ||
          reply?['code'] == 'cooldown') {
        return original;
      }
    } on Exception {
      // Server mungkin sudah menyimpan baris sebelum respons terputus.
    }

    for (final delay in [Duration.zero, const Duration(seconds: 3)]) {
      if (delay != Duration.zero) {
        await Future<void>.delayed(delay);
      }
      try {
        final response = await _post(url, {
          'action': 'checkReportStatus',
          'site_target': payload['site_target'],
          'siteId': site,
          'reportId': id,
          'token': payload['token'],
        }, timeout);
        final reply = _reply(response);
        if (reply == null || reply['status'] != 'success' ||
            reply['siteId'] != site || reply['reportId'] != id) {
          continue;
        }
        if (reply['stored'] == true) {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'message': 'Laporan sudah tersimpan di spreadsheet.',
              'warnings': reply['warnings'] ?? [],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (reply['stored'] == false && original != null &&
            _reply(original)?['status'] == 'error') {
          return original;
        }
      } on Exception {
        // Draf pending tetap dipegang halaman Report dengan ID semula.
      }
    }
    // Status tidak bisa dipastikan, tetapi server sudah menjawab dengan error
    // yang jelas (mis. validasi). Tampilkan jawaban itu, jangan pesan umum.
    // Aman: kirim ulang memakai ID yang sama, server menjawab idempoten.
    if (original != null && _reply(original)?['status'] == 'error') {
      return original;
    }
    throw StateError('Status pengiriman belum terkonfirmasi. Periksa koneksi lalu tekan Kirim ulang.');
  }
}