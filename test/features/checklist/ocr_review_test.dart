import 'package:checklist_me_pamasuka/shared/app_theme.dart';
import 'package:checklist_me_pamasuka/features/checklist/checklist_ocr.dart';
import 'package:checklist_me_pamasuka/models/site_checklist_config.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:flutter_test/flutter_test.dart';

const _kw = ChecklistFieldSpec('rect1.kw', 'Beban Rectifier', 'kW', 'Rect 01 Load kW');
const _amp = ChecklistFieldSpec('rect1.amp', 'Arus Rectifier', 'A', 'Rect 01 Load A');

Future<void> _open(
    WidgetTester tester,
    void Function(OcrReviewAction?) onResult, {
      Map<String, String> current = const {},
    }) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => FTheme(data: AppTheme.forui, child: child!),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                onResult(await ChecklistOcr.review(
                  context,
                  {_kw: '12.5', _amp: '30'},
                  current,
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
  testWidgets('menampilkan hasil OCR dan nilai sebelumnya tanpa foto atau centang', (tester) async {
    await _open(tester, (_) {}, current: {'rect1.kw': '10'});

    expect(find.text('Hasil OCR'), findsWidgets);
    expect(find.text('Beban Rectifier'), findsOneWidget);
    expect(find.text('Arus Rectifier'), findsOneWidget);
    expect(find.text('12.5 kW'), findsOneWidget);
    expect(find.text('30 A'), findsOneWidget);
    expect(find.text('10'), findsOneWidget); // nilai sebelumnya Beban
    expect(find.text('–'), findsOneWidget); // Arus sebelumnya kosong

    expect(find.byType(Image), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  testWidgets('hanya ada dua tombol: Terapkan dan Ambil ulang', (tester) async {
    await _open(tester, (_) {});

    expect(find.text('Terapkan'), findsOneWidget);
    expect(find.text('Ambil ulang'), findsOneWidget);
    expect(find.text('Batal'), findsNothing);
  });

  testWidgets('Terapkan mengembalikan apply', (tester) async {
    OcrReviewAction? result;
    await _open(tester, (v) => result = v);

    await tester.tap(find.text('Terapkan'));
    await tester.pumpAndSettle();

    expect(result, OcrReviewAction.apply);
  });

  testWidgets('Ambil ulang mengembalikan retake', (tester) async {
    OcrReviewAction? result;
    await _open(tester, (v) => result = v);

    await tester.tap(find.text('Ambil ulang'));
    await tester.pumpAndSettle();

    expect(result, OcrReviewAction.retake);
  });

  testWidgets('menutup jendela tanpa memilih mengembalikan null', (tester) async {
    OcrReviewAction? result = OcrReviewAction.apply;
    await _open(tester, (v) => result = v);

    await tester.tapAt(const Offset(4, 4)); // area gelap di luar jendela
    await tester.pumpAndSettle();

    expect(result, isNull);
  });
}