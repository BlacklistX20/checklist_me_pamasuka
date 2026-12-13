class NumberUtils {
  NumberUtils._();

  static final RegExp _plainNumber = RegExp(r'^(\d+[.,]?\d*|[.,]\d+)$');

  /// Satu-satunya aturan baca angka isian teknisi:
  /// tanpa pemisah = bilangan bulat ("12345" -> 12345);
  /// satu titik ATAU satu koma = desimal ("12.345" dan "12,345" -> 12.345,
  /// "12,5" dan "12.5" -> 12.5). Tidak ada pemisah ribuan.
  /// Selain itu (dua pemisah, huruf, tanda minus, notasi ilmiah) -> null.
  static double? parseDecimal(String raw) {
    final s = raw.trim();
    if (!_plainNumber.hasMatch(s)) return null;

    final normalized = s.replaceFirst(',', '.');
    final dot = normalized.indexOf('.');
    if (dot == -1) return double.tryParse(normalized);

    final intPart = normalized.substring(0, dot);
    final fracPart = normalized.substring(dot + 1);
    return double.tryParse(
      '${intPart.isEmpty ? '0' : intPart}.${fracPart.isEmpty ? '0' : fracPart}',
    );
  }

  /// HANYA untuk data lama: draf versi lama menyimpan liter dengan titik
  /// sebagai pemisah ribuan ("11.662") dan koma sebagai desimal.
  /// Jangan dipakai untuk isian baru; gunakan [parseDecimal].
  static double? parseLiter(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    return double.tryParse(s.replaceAll('.', '').replaceAll(',', '.'));
  }

  /// 11662 -> "11.662"
  static String formatThousands(int value) {
    return value.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (Match m) => '${m[1]}.',
    );
  }
}