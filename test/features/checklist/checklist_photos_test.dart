import 'dart:convert';
import 'dart:io';

import 'package:checklist_me_pamasuka/features/checklist/checklist_photos.dart';
import 'package:checklist_me_pamasuka/models/site_checklist_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockConfig extends Mock implements SiteChecklistConfig {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late _MockConfig config;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('checklist_photos_test');
    config = _MockConfig();
    when(() => config.id).thenReturn('UPD-TEST');
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  File touch(String name) => File('${dir.path}/$name')..writeAsStringSync('x');

  Future<ChecklistPhotos> make([Map<String, Object> values = const {}]) async {
    SharedPreferences.setMockInitialValues(values);
    return ChecklistPhotos(config, await SharedPreferences.getInstance());
  }

  group('ChecklistPhotos.clear', () {
    test('menghapus file foto dan mengosongkan referensi', () async {
      final photos = await make();
      final a = touch('a.jpg');
      final b = touch('b.jpg');
      photos.paths['p1'] = a.path;
      photos.paths['p2'] = b.path;

      await photos.clear();

      expect(photos.paths, isEmpty);
      expect(a.existsSync(), isFalse);
      expect(b.existsSync(), isFalse);
    });

    test('tidak menghapus foto yang masih dirujuk catatan versi lama', () async {
      final keep = touch('keep.jpg');
      final drop = touch('drop.jpg');
      final photos = await make({
        'ttc_sudiang_photos': jsonEncode({'Foto 1': keep.path}),
      });
      photos.paths['p1'] = keep.path;
      photos.paths['p2'] = drop.path;

      await photos.clear();

      expect(keep.existsSync(), isTrue);
      expect(drop.existsSync(), isFalse);
    });

    test('catatan versi lama yang rusak tidak menggagalkan pembersihan', () async {
      final a = touch('a.jpg');
      final photos = await make({'ttc_sudiang_photos': 'bukan json'});
      photos.paths['p1'] = a.path;

      await photos.clear();

      expect(a.existsSync(), isFalse);
    });

    test('aman bila file sudah dihapus sistem', () async {
      final photos = await make();
      photos.paths['p1'] = '${dir.path}/tidak_ada.jpg';

      await photos.clear();

      expect(photos.paths, isEmpty);
    });
  });

  group('ChecklistPhotos.removeMany', () {
    test('hanya menghapus foto yang diminta', () async {
      final photos = await make();
      final a = touch('a.jpg');
      final b = touch('b.jpg');
      final c = touch('c.jpg');
      photos.paths['p1'] = a.path;
      photos.paths['p2'] = b.path;
      photos.paths['p3'] = c.path;

      await photos.removeMany(['p1', 'p3']);

      expect(photos.paths.keys.toList(), ['p2']);
      expect(a.existsSync(), isFalse);
      expect(b.existsSync(), isTrue);
      expect(c.existsSync(), isFalse);
    });

    test('id yang tidak dikenal diabaikan', () async {
      final photos = await make();
      final a = touch('a.jpg');
      photos.paths['p1'] = a.path;

      await photos.removeMany(['tidak_ada']);

      expect(photos.paths.keys.toList(), ['p1']);
      expect(a.existsSync(), isTrue);
    });

    test('foto yang dirujuk catatan versi lama tetap dipertahankan', () async {
      final keep = touch('keep.jpg');
      final photos = await make({
        'ttc_sudiang_photos': jsonEncode({'Foto 1': keep.path}),
      });
      photos.paths['p1'] = keep.path;

      await photos.removeMany(['p1']);

      expect(photos.paths, isEmpty);
      expect(keep.existsSync(), isTrue);
    });
  });

  group('ChecklistPhotos.hasAny', () {
    test('benar hanya bila ada file foto yang masih ada', () async {
      final photos = await make();
      expect(photos.hasAny, isFalse);

      photos.paths['p1'] = '${dir.path}/tidak_ada.jpg';
      expect(photos.hasAny, isFalse);

      photos.paths['p2'] = touch('b.jpg').path;
      expect(photos.hasAny, isTrue);
    });
  });
}