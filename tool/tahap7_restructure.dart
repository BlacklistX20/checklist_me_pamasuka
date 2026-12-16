// Skrip sekali pakai untuk Tahap 7 (kebersihan dan struktur proyek).
//
// Dijalankan dari akar proyek:
//   dart tool/tahap7_restructure.dart --dry-run   (hanya menampilkan rencana)
//   dart tool/tahap7_restructure.dart             (mengerjakan)
//
// Yang dikerjakan:
//   1. Menghapus file kode mati (setelah memastikan tidak ada yang mengimpornya).
//   2. Memindahkan file ke susunan folder baru (git mv bila tersedia).
//   3. Memperbarui semua impor di lib/ dan test/ (isi file lain tidak diubah).
//   4. Menghapus NumberUtils.formatThousands yang tidak dipakai.
//   5. Memeriksa bahwa setiap impor menunjuk ke file yang ada.
//
// Opsi: --dry-run, --force (lanjut walau git belum bersih).
// Skrip ini aman dijalankan ulang; setelah selesai, file ini boleh dihapus.
import 'dart:io';

const String packageName = 'checklist_me_pamasuka';

const List<String> deletions = [
  'lib/components/custom_dropdown_field.dart',
  'lib/components/failed_devices_card.dart',
  'lib/components/genset_card.dart',
  'lib/components/lvmdp_card.dart',
  'lib/components/power_source_card.dart',
  'lib/components/rectifier_card.dart',
  'lib/components/room_temp_card.dart',
  'lib/components/tank_card.dart',
  'lib/components/ups_card.dart',
  'lib/pages/site_placeholder_page.dart',
];

const Map<String, String> moves = {
  // core: tanpa tampilan
  'lib/components/apps_script_client.dart': 'lib/core/apps_script_client.dart',
  'lib/components/app_config_repository.dart': 'lib/core/app_config_repository.dart',
  'lib/components/secret_store.dart': 'lib/core/secret_store.dart',
  'lib/components/number_utils.dart': 'lib/core/number_utils.dart',
  // shared: komponen umum
  'lib/components/app_theme.dart': 'lib/shared/app_theme.dart',
  'lib/components/app_dialog.dart': 'lib/shared/app_dialog.dart',
  'lib/components/app_notifier.dart': 'lib/shared/app_notifier.dart',
  'lib/components/app_version_label.dart': 'lib/shared/app_version_label.dart',
  'lib/components/section_card.dart': 'lib/shared/section_card.dart',
  // fitur
  'lib/components/pin_auth.dart': 'lib/features/auth/pin_auth.dart',
  'lib/pages/home_page.dart': 'lib/features/home/home_page.dart',
  'lib/pages/site_selection_page.dart': 'lib/features/home/site_selection_page.dart',
  'lib/pages/site_checklist_page.dart': 'lib/features/checklist/site_checklist_page.dart',
  'lib/components/checklist_report.dart': 'lib/features/checklist/checklist_report.dart',
  'lib/components/checklist_photos.dart': 'lib/features/checklist/checklist_photos.dart',
  'lib/components/checklist_ocr.dart': 'lib/features/checklist/checklist_ocr.dart',
  'lib/components/checklist_transfer.dart': 'lib/features/checklist/checklist_transfer.dart',
  'lib/components/site_checklist_card.dart': 'lib/features/checklist/widgets/site_checklist_card.dart',
  'lib/components/unit_input_field.dart': 'lib/features/checklist/widgets/unit_input_field.dart',
  'lib/components/checklist_photo_button.dart': 'lib/features/checklist/widgets/checklist_photo_button.dart',
  'lib/components/floating_pill_tabs.dart': 'lib/features/checklist/widgets/floating_pill_tabs.dart',
  'lib/components/photo_preview.dart': 'lib/features/checklist/widgets/photo_preview.dart',
  'lib/components/collage_preview.dart': 'lib/features/checklist/widgets/collage_preview.dart',
  // tes mengikuti susunan yang sama
  'test/apps_script_client_test.dart': 'test/core/apps_script_client_test.dart',
  'test/number_utils_test.dart': 'test/core/number_utils_test.dart',
  'test/secret_store_test.dart': 'test/core/secret_store_test.dart',
  'test/app_version_label_test.dart': 'test/shared/app_version_label_test.dart',
  'test/pin_auth_test.dart': 'test/features/auth/pin_auth_test.dart',
  'test/checklist_photos_test.dart': 'test/features/checklist/checklist_photos_test.dart',
  'test/ocr_review_test.dart': 'test/features/checklist/ocr_review_test.dart',
  'test/collage_preview_test.dart': 'test/features/checklist/widgets/collage_preview_test.dart',
  'test/unit_input_field_test.dart': 'test/features/checklist/widgets/unit_input_field_test.dart',
};

final RegExp directive = RegExp(r'''^(import|export|part)(\s+)(['"])([^'"]+)\3''', multiLine: true);

String norm(String p) => p.replaceAll('\\', '/');
String dirOf(String p) => p.contains('/') ? p.substring(0, p.lastIndexOf('/')) : '';

String resolveRelative(String fromDir, String uri) {
  final parts = <String>[...(fromDir.isEmpty ? <String>[] : fromDir.split('/'))];
  for (final seg in uri.split('/')) {
    if (seg == '.' || seg.isEmpty) continue;
    if (seg == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else {
      parts.add(seg);
    }
  }
  return parts.join('/');
}

String relativeTo(String fromDir, String target) {
  final a = fromDir.isEmpty ? <String>[] : fromDir.split('/');
  final b = target.split('/');
  var i = 0;
  while (i < a.length && i < b.length - 1 && a[i] == b[i]) {
    i++;
  }
  return [...List.filled(a.length - i, '..'), ...b.sublist(i)].join('/');
}

Never fail(String message) {
  stderr.writeln('GAGAL: $message');
  exit(1);
}

List<String> dartFiles() {
  final result = <String>[];
  for (final root in ['lib', 'test']) {
    final dir = Directory(root);
    if (!dir.existsSync()) continue;
    for (final e in dir.listSync(recursive: true)) {
      if (e is File && e.path.endsWith('.dart')) result.add(norm(e.path));
    }
  }
  result.sort();
  return result;
}

bool gitAvailable() {
  try {
    return Process.runSync('git', ['rev-parse', '--is-inside-work-tree']).exitCode == 0;
  } catch (_) {
    return false;
  }
}

void main(List<String> args) {
  final dry = args.contains('--dry-run');
  final force = args.contains('--force');

  final pubspec = File('pubspec.yaml');
  if (!pubspec.existsSync() || !Directory('lib').existsSync()) {
    fail('Jalankan dari akar proyek (folder yang berisi pubspec.yaml dan lib/).');
  }
  if (!RegExp(r'^name:\s*' + packageName + r'\s*$', multiLine: true).hasMatch(pubspec.readAsStringSync())) {
    fail('pubspec.yaml bukan proyek $packageName.');
  }

  final useGit = gitAvailable();
  if (useGit && !dry && !force) {
    final status = Process.runSync('git', ['status', '--porcelain']).stdout.toString().trim();
    if (status.isNotEmpty) {
      fail('Ada perubahan git yang belum di-commit. Commit dulu supaya mudah dibatalkan, '
          'atau jalankan dengan --force.\n$status');
    }
  }

  final files = dartFiles();
  final fileSet = files.toSet();

  // Rencana: sumber yang sudah tidak ada tetapi tujuannya ada dianggap sudah dikerjakan.
  final activeMoves = <String, String>{};
  for (final entry in moves.entries) {
    final from = entry.key, to = entry.value;
    if (fileSet.contains(from)) {
      if (fileSet.contains(to)) fail('Tujuan sudah ada: $to (sumber $from juga ada).');
      activeMoves[from] = to;
    } else if (!fileSet.contains(to)) {
      stdout.writeln('Lewati (tidak ditemukan): $from');
    }
  }
  final activeDeletions = deletions.where(fileSet.contains).toList();

  String newPathOf(String oldPath) => activeMoves[oldPath] ?? oldPath;

  // Keamanan: tidak boleh ada file yang tersisa mengimpor file yang akan dihapus.
  final deleting = activeDeletions.toSet();
  final importProblems = <String>[];
  for (final f in files) {
    if (deleting.contains(f)) continue;
    final text = File(f).readAsStringSync();
    for (final m in directive.allMatches(text)) {
      final uri = m.group(4)!;
      String? target;
      if (uri.startsWith('package:$packageName/')) {
        target = 'lib/${uri.substring('package:$packageName/'.length)}';
      } else if (!uri.startsWith('dart:') && !uri.startsWith('package:')) {
        target = resolveRelative(dirOf(f), uri);
      }
      if (target != null && deleting.contains(target)) {
        importProblems.add('$f mengimpor $target');
      }
    }
  }
  if (importProblems.isNotEmpty) {
    fail('File yang akan dihapus masih dipakai:\n  ${importProblems.join('\n  ')}');
  }

  // Hitung penulisan ulang impor.
  final rewrites = <String, String>{}; // path lama -> isi baru
  var rewrittenImports = 0;
  for (final f in files) {
    if (deleting.contains(f)) continue;
    final oldDir = dirOf(f);
    final newDir = dirOf(newPathOf(f));
    final text = File(f).readAsStringSync();
    final updated = text.replaceAllMapped(directive, (m) {
      final kind = m.group(1)!, gap = m.group(2)!, quote = m.group(3)!, uri = m.group(4)!;
      String? oldTarget;
      var isPackage = false;
      if (uri.startsWith('package:$packageName/')) {
        oldTarget = 'lib/${uri.substring('package:$packageName/'.length)}';
        isPackage = true;
      } else if (!uri.startsWith('dart:') && !uri.startsWith('package:')) {
        oldTarget = resolveRelative(oldDir, uri);
      }
      if (oldTarget == null) return m.group(0)!;
      final newTarget = newPathOf(oldTarget);
      final newUri = isPackage
          ? 'package:$packageName/${newTarget.substring('lib/'.length)}'
          : relativeTo(newDir, newTarget);
      if (newUri == uri) return m.group(0)!;
      rewrittenImports++;
      return '$kind$gap$quote$newUri$quote';
    });
    if (updated != text) rewrites[f] = updated;
  }

  stdout.writeln('Rencana:');
  stdout.writeln('  hapus   : ${activeDeletions.length} file');
  for (final d in activeDeletions) {
    stdout.writeln('    - $d');
  }
  stdout.writeln('  pindah  : ${activeMoves.length} file');
  for (final e in activeMoves.entries) {
    stdout.writeln('    ${e.key}  ->  ${e.value}');
  }
  stdout.writeln('  impor diperbarui: $rewrittenImports baris di ${rewrites.length} file');
  if (dry) {
    stdout.writeln('\n(--dry-run: tidak ada yang diubah)');
    return;
  }

  // 1. hapus
  for (final d in activeDeletions) {
    if (useGit) {
      Process.runSync('git', ['rm', '-q', '-f', d]);
    }
    final f = File(d);
    if (f.existsSync()) f.deleteSync();
  }
  // 2. pindah
  for (final e in activeMoves.entries) {
    Directory(dirOf(e.value)).createSync(recursive: true);
    var moved = false;
    if (useGit) {
      moved = Process.runSync('git', ['mv', e.key, e.value]).exitCode == 0;
    }
    if (!moved) File(e.key).renameSync(e.value);
  }
  // 3. tulis ulang impor (di lokasi baru)
  for (final e in rewrites.entries) {
    File(newPathOf(e.key)).writeAsStringSync(e.value);
  }
  // 4. buang formatThousands
  final numberUtils = File('lib/core/number_utils.dart');
  if (numberUtils.existsSync()) {
    final text = numberUtils.readAsStringSync();
    final pattern = RegExp(
      r'\r?\n\r?\n  /// 11662 -> "11\.662"\r?\n  static String formatThousands\(int value\) \{[\s\S]*?\r?\n  \}(?=\r?\n)',
    );
    if (pattern.hasMatch(text)) {
      numberUtils.writeAsStringSync(text.replaceFirst(pattern, ''));
      stdout.writeln('formatThousands dihapus dari lib/core/number_utils.dart');
    } else {
      stdout.writeln('formatThousands tidak ditemukan di number_utils.dart (mungkin sudah dihapus).');
    }
  }
  // 5. buang folder kosong
  for (final d in ['lib/components', 'lib/pages']) {
    final dir = Directory(d);
    if (dir.existsSync() && dir.listSync().isEmpty) dir.deleteSync();
  }

  // 6. verifikasi: setiap impor menunjuk ke file yang ada
  final after = dartFiles().toSet();
  final broken = <String>[];
  for (final f in after) {
    final text = File(f).readAsStringSync();
    for (final m in directive.allMatches(text)) {
      final uri = m.group(4)!;
      String? target;
      if (uri.startsWith('package:$packageName/')) {
        target = 'lib/${uri.substring('package:$packageName/'.length)}';
      } else if (!uri.startsWith('dart:') && !uri.startsWith('package:')) {
        target = resolveRelative(dirOf(f), uri);
      }
      if (target != null && !after.contains(target)) broken.add('$f -> $uri');
    }
  }
  if (broken.isNotEmpty) {
    stderr.writeln('Impor yang tidak ditemukan:\n  ${broken.join('\n  ')}');
    exit(1);
  }
  stdout.writeln('\nSelesai. Semua impor menunjuk ke file yang ada (${after.length} file Dart).');
  stdout.writeln('Langkah berikutnya: flutter pub get, flutter analyze, flutter test.');
}