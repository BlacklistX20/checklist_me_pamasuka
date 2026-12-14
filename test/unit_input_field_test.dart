import 'package:checklist_me_pamasuka/components/site_checklist_card.dart';
import 'package:checklist_me_pamasuka/components/unit_input_field.dart';
import 'package:checklist_me_pamasuka/models/site_checklist_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Warna dan tebal garis batas kolom input (satu-satunya Container ber-border).
({Color color, double width}) _inputBorder(WidgetTester tester) {
  final borders = tester
      .widgetList<Container>(
        find.descendant(
          of: find.byType(UnitInputField),
          matching: find.byType(Container),
        ),
      )
      .map((c) => c.decoration)
      .whereType<BoxDecoration>()
      .map((d) => d.border)
      .whereType<Border>()
      .toList();
  expect(borders, hasLength(1));
  return (color: borders.single.top.color, width: borders.single.top.width);
}

Future<void> _pump(
  WidgetTester tester, {
  bool ocrFilled = false,
  bool isError = false,
}) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: UnitInputField(
          label: 'Daya',
          controller: TextEditingController(text: '5'),
          unit: 'kW',
          ocrFilled: ocrFilled,
          isError: isError,
        ),
      ),
    ),
  );
}

void main() {
  group('UnitInputField', () {
    testWidgets('bawaan: batas abu-abu tipis', (tester) async {
      await _pump(tester);
      final border = _inputBorder(tester);
      expect(border.color, Colors.grey.shade300);
      expect(border.width, 1.0);
    });

    testWidgets('diisi OCR: hanya batas kolom input yang hijau', (tester) async {
      await _pump(tester, ocrFilled: true);

      final border = _inputBorder(tester);
      expect(border.color, Colors.green);
      expect(border.width, 1.5);

      // Judul tidak berubah warna.
      final label = tester.widget<Text>(find.text('Daya'));
      expect(label.style?.color, Colors.black87);
    });

    testWidgets('error mengalahkan tanda OCR', (tester) async {
      await _pump(tester, ocrFilled: true, isError: true);
      expect(_inputBorder(tester).color, Colors.red);
    });
  });

  group('SiteChecklistCard', () {
    ChecklistCardSpec spec() => const ChecklistCardSpec(
          'rect1',
          'Rectifier',
          '1',
          'Recti',
          [
            [ChecklistFieldSpec('rect1.kw', 'Daya', 'kW', 'Rect 01 kW')]
          ],
          [],
          null,
        );

    Future<void> pumpCard(WidgetTester tester, Map<String, String> ocrValues) {
      return tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SiteChecklistCard(
              spec: spec(),
              controllers: {'rect1.kw': TextEditingController()},
              selections: const {},
              onSelect: (_, __) {},
              ocrValues: ocrValues,
            ),
          ),
        ),
      );
    }

    testWidgets('kolom yang diisi OCR ditandai lewat UnitInputField', (tester) async {
      await pumpCard(tester, {'rect1.kw': '12'});
      expect(tester.widget<UnitInputField>(find.byType(UnitInputField)).ocrFilled, isTrue);
    });

    testWidgets('tanpa OCR tidak ditandai dan tidak ada bingkai hijau tambahan', (tester) async {
      await pumpCard(tester, const {});
      expect(tester.widget<UnitInputField>(find.byType(UnitInputField)).ocrFilled, isFalse);

      final greenFrames = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .where((d) => d.border is Border && (d.border! as Border).top.color == Colors.green);
      expect(greenFrames, isEmpty);
    });

    testWidgets('dengan OCR hanya satu batas hijau (milik kolom input)', (tester) async {
      await pumpCard(tester, {'rect1.kw': '12'});

      final greenFrames = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .where((d) => d.border is Border && (d.border! as Border).top.color == Colors.green);
      expect(greenFrames, hasLength(1));
    });
  });
}
