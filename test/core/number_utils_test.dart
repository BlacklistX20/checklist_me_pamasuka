import 'package:checklist_me_pamasuka/features/checklist/checklist_report.dart';
import 'package:checklist_me_pamasuka/core/number_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NumberUtils.parseDecimal (aturan angka teknisi)', () {
    test('tanpa pemisah adalah bilangan bulat', () {
      expect(NumberUtils.parseDecimal('12345'), 12345);
      expect(NumberUtils.parseDecimal('007'), 7);
      expect(NumberUtils.parseDecimal(' 7 '), 7);
    });

    test('satu titik atau satu koma selalu desimal', () {
      expect(NumberUtils.parseDecimal('12.345'), 12.345);
      expect(NumberUtils.parseDecimal('12,345'), 12.345);
      expect(NumberUtils.parseDecimal('12,5'), 12.5);
      expect(NumberUtils.parseDecimal('12.5'), 12.5);
    });

    test('pemisah di awal atau akhir saat mengetik tetap terbaca', () {
      expect(NumberUtils.parseDecimal('.5'), 0.5);
      expect(NumberUtils.parseDecimal(',5'), 0.5);
      expect(NumberUtils.parseDecimal('5.'), 5);
      expect(NumberUtils.parseDecimal('5,'), 5);
    });

    test('masukan yang bukan angka biasa ditolak (null)', () {
      for (final bad in [
        '', ' ', '.', ',', '1.234,5', '1,234.5', '1.2.3', '1..2',
        'abc', '12a', '1e3', '-5', '+5', '1 2', 'Infinity', 'NaN',
      ]) {
        expect(NumberUtils.parseDecimal(bad), isNull, reason: '"$bad"');
      }
    });
  });

  group('NumberUtils.parseLiter (hanya data lama)', () {
    test('titik ribuan dan koma desimal format lama', () {
      expect(NumberUtils.parseLiter('11.662'), 11662);
      expect(NumberUtils.parseLiter('11.662,5'), 11662.5);
      expect(NumberUtils.parseLiter('500'), 500);
      expect(NumberUtils.parseLiter(''), isNull);
    });
  });

  group('ChecklistReport.number memakai parser yang sama', () {
    test('konsisten dengan parseDecimal', () {
      expect(ChecklistReport.number('12,5'), 12.5);
      expect(ChecklistReport.number('12.345'), 12.345);
      expect(ChecklistReport.number('12345'), 12345);
      expect(ChecklistReport.number('1.2.3'), isNull);
      expect(ChecklistReport.number(null), isNull);
      expect(ChecklistReport.number(''), isNull);
    });
  });
}
