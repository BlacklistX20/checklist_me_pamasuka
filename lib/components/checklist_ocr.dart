import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:http/http.dart' as http;

import '../models/site_checklist_config.dart';
import 'apps_script_client.dart';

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

  static Future<Set<String>?> review(
      BuildContext context,
      String path,
      String model,
      Map<ChecklistFieldSpec, String> readings,
      Map<String, String> current,
      ) {
    final selected = <String>{
      for (final field in readings.keys)
        if ((current[field.id] ?? '').isEmpty) field.id,
    };

    return showDialog<Set<String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Periksa hasil OCR'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.file(File(path), height: 160, fit: BoxFit.contain),
                Text(model, style: Theme.of(context).textTheme.bodySmall),
                for (final entry in readings.entries)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: selected.contains(entry.key.id),
                    title: Text(
                      '${entry.key.label}: ${entry.value} ${entry.key.unit}',
                    ),
                    subtitle: (current[entry.key.id] ?? '').isEmpty
                        ? null
                        : Text('Saat ini: ${current[entry.key.id]}'),
                    onChanged: (checked) {
                      update(() {
                        if (checked == true) {
                          selected.add(entry.key.id);
                        } else {
                          selected.remove(entry.key.id);
                        }
                      });
                    },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(dialogContext, selected),
              child: const Text('Terapkan'),
            ),
          ],
        ),
      ),
    );
  }
}