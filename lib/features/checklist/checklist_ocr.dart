import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:forui/forui.dart';
import 'package:http/http.dart' as http;

import '../../models/site_checklist_config.dart';
import '../../shared/app_dialog.dart';
import '../../core/apps_script_client.dart';

/// Pilihan pengguna di jendela hasil OCR.
enum OcrReviewAction { apply, retake }

class ChecklistOcrError implements Exception {
  final String message;
  final bool requiresPin;

  const ChecklistOcrError(this.message, {this.requiresPin = false});

  @override
  String toString() => message;
}

class ChecklistOcr {
  static Future<({String model, Map<String, num> values})> read({
    required String url,
    required String siteName,
    required String siteId,
    required String token,
    required String kind,
    required String path,
  }) async {
    final jpeg = await FlutterImageCompress.compressWithFile(
      path,
      minWidth: 1600,
      minHeight: 1600,
      quality: 85,
      format: CompressFormat.jpeg,
    );

    if (jpeg == null || jpeg.isEmpty || jpeg.length > 5 * 1024 * 1024) {
      throw const ChecklistOcrError(
        'Foto gagal disiapkan. Ambil ulang bagian layar perangkat.',
      );
    }

    late http.Response response;
    try {
      response = await AppsScriptClient.postJson(
        url,
        {
          'action': 'readChecklistPhoto',
          'site_target': siteName,
          'siteId': siteId,
          'token': token,
          'kind': kind,
          'image': base64Encode(jpeg),
        },
        timeout: const Duration(seconds: 135),
      );
    } on TimeoutException {
      throw const ChecklistOcrError('Waktu tunggu hasil OCR habis. Coba lagi.');
    } on IOException {
      throw const ChecklistOcrError(
        'Gagal terhubung ke Apps Script. Periksa koneksi internet.',
      );
    } on http.ClientException {
      throw const ChecklistOcrError(
        'Koneksi ke Apps Script terputus. Coba lagi.',
      );
    }

    if (response.statusCode != 200) {
      throw ChecklistOcrError(
        'Apps Script mengembalikan HTTP ${response.statusCode}. '
            'Periksa deployment dan koneksi.',
      );
    }

    Object? reply;
    try {
      reply = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const ChecklistOcrError(
        'Respons OCR dari Apps Script tidak valid. Periksa deployment.',
      );
    }

    if (reply is! Map) {
      throw const ChecklistOcrError('Respons OCR tidak dikenali.');
    }

    if (reply['status'] != 'success') {
      throw ChecklistOcrError(
        reply['message']?.toString() ?? 'OCR ditolak oleh server.',
        requiresPin: reply['code'] == 'auth_required',
      );
    }

    final raw = reply['values'];
    final model = reply['model'];
    if (raw is! Map || model is! String) {
      throw const ChecklistOcrError('Hasil OCR tidak lengkap.');
    }

    final values = <String, num>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is String && value is num && value.isFinite) {
        values[key] = value;
      }
    }
    return (model: model, values: values);
  }

  /// Menampilkan hasil baca OCR berdampingan dengan nilai kolom sebelumnya.
  /// Mengembalikan [OcrReviewAction.apply] (isi semua kolom), [OcrReviewAction.retake]
  /// (ambil foto ulang), atau null bila jendela ditutup tanpa memilih.
  static Future<OcrReviewAction?> review(
      BuildContext context,
      Map<ChecklistFieldSpec, String> readings,
      Map<String, String> current,
      ) {
    return showFDialog<OcrReviewAction>(
      context: context,
      builder: (dialogContext, style, animation) => AppDialog(
        style: style,
        animation: animation,
        title: const Text('Hasil OCR'),
        body: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.5),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Expanded(flex: 5, child: Text('Kolom', style: _headStyle)),
                      Expanded(flex: 3, child: Text('Sebelumnya', style: _headStyle)),
                      Expanded(flex: 3, child: Text('Hasil OCR', style: _headStyle)),
                    ],
                  ),
                ),
                const Divider(height: 1),
                for (final entry in readings.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 5,
                          child: Text(entry.key.label, style: const TextStyle(fontSize: 12.5)),
                        ),
                        Expanded(
                          flex: 3,
                          child: Text(
                            _previous(current[entry.key.id]),
                            style: const TextStyle(fontSize: 12.5, color: Colors.black54),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Text(
                            '${entry.value} ${entry.key.unit}'.trim(),
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          FButton(
            onPress: () => Navigator.of(dialogContext).pop(OcrReviewAction.apply),
            child: const Text('Terapkan'),
          ),
          FButton(
            variant: FButtonVariant.outline,
            onPress: () => Navigator.of(dialogContext).pop(OcrReviewAction.retake),
            child: const Text('Ambil ulang'),
          ),
        ],
      ),
    );
  }

  static const TextStyle _headStyle =
  TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.black54);

  static String _previous(String? value) =>
      (value == null || value.trim().isEmpty) ? '–' : value;
}