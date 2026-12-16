import 'dart:convert';

import 'package:checklist_me_pamasuka/shared/app_theme.dart';
import 'package:checklist_me_pamasuka/features/checklist/widgets/collage_preview.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:flutter_test/flutter_test.dart';

// PNG 1x1 piksel yang valid.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

Future<void> _open(
    WidgetTester tester,
    void Function(bool) onResult, {
      String? note,
    }) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => FTheme(data: AppTheme.forui, child: child!),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                onResult(await showCollagePreview(
                  context,
                  title: 'Kolase 1',
                  bytes: _png,
                  note: note,
                ));
              },
              child: const Text('Buka'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Buka'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Unduh mengembalikan true', (tester) async {
    bool? result;
    await _open(tester, (v) => result = v);

    expect(find.text('Kolase 1'), findsOneWidget);
    await tester.tap(find.text('Unduh'));
    await tester.pumpAndSettle();

    expect(result, isTrue);
  });

  testWidgets('Tutup mengembalikan false', (tester) async {
    bool? result;
    await _open(tester, (v) => result = v);

    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();

    expect(result, isFalse);
  });

  testWidgets('catatan tampil hanya bila diberikan', (tester) async {
    await _open(tester, (_) {}, note: 'Foto akan dihapus setelah diunduh.');
    expect(find.text('Foto akan dihapus setelah diunduh.'), findsOneWidget);
  });

  testWidgets('tanpa catatan tidak ada teks peringatan', (tester) async {
    await _open(tester, (_) {});
    expect(find.textContaining('dihapus'), findsNothing);
  });
}