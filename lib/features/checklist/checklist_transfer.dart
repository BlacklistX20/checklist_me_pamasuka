import 'dart:convert';

import '../../models/site_checklist_config.dart';

/// Draf bersama disimpan per ID kartu. Nilai teks mempertahankan koma desimal.
class ChecklistTransfer {
  static String encode(SiteChecklistConfig config, Map<String, String> values) {
    final cards = <String, Map<String, String>>{};
    for (final card in config.cards) {
      final fields = <String, String>{};
      final off = card.isOff(values);
      for (final field in card.rows.expand((row) => row)) {
        final value = values[field.id];
        if (field.readOnly || value == null || value.trim().isEmpty) continue;
        if (off && field.options.isEmpty) continue;
        fields[_key(card, field)] = value;
      }
      if (card.tank != null && fields.containsKey('level')) {
        fields.remove('volume');
      }
      if (fields.isNotEmpty) cards[card.id] = fields;
    }
    return const JsonEncoder.withIndent('  ').convert({
      'schemaVersion': 1,
      'siteId': config.id,
      'cards': cards,
    });
  }

  static Map<String, String> decode(SiteChecklistConfig config, String source) {
    final root = _object(jsonDecode(source), 'JSON');
    final common = root.containsKey('cards') || root.containsKey('schemaVersion');
    if ((common || root.containsKey('siteId')) && root['siteId'] != config.id) {
      throw FormatException('Site ID pada file harus ${config.id}.');
    }

    final Map<String, dynamic> cards;
    if (common) {
      if (root['schemaVersion'] != 1) {
        throw const FormatException('Versi format draf belum didukung.');
      }
      cards = _object(root['cards'], 'cards');
    } else {
      if (config.id != 'UPD-057') {
        throw const FormatException('Format Pengayoman v6 hanya berlaku untuk UPD-057.');
      }
      cards = _pengayoman(root);
    }

    final specs = {for (final card in config.cards) card.id: card};
    final values = <String, String>{};
    for (final entry in cards.entries) {
      final card = specs[entry.key];
      if (card == null) {
        throw FormatException('Kartu ${entry.key} tidak ada pada konfigurasi site.');
      }
      final fields = {
        for (final field in card.rows.expand((row) => row))
          if (!field.readOnly) _key(card, field): field,
      };
      for (final item in _object(entry.value, card.id).entries) {
        final field = fields[item.key];
        if (field == null) {
          throw FormatException('Kolom ${card.id}.${item.key} tidak dikenal.');
        }
        final raw = item.value;
        if (raw == null) continue;
        if (raw is! String && raw is! num) {
          throw FormatException('Nilai ${field.id} harus berupa teks atau angka.');
        }
        final value = raw.toString().trim();
        if (value.isEmpty) continue;
        if (field.options.isEmpty) {
          values[field.id] = value;
        } else {
          final matches = field.options.where((s) => s.toLowerCase() == value.toLowerCase());
          if (matches.isEmpty) {
            throw FormatException('Pilihan "$value" tidak tersedia untuk ${field.id}.');
          }
          values[field.id] = matches.first;
        }
      }
    }
    return values;
  }

  static String _key(ChecklistCardSpec card, ChecklistFieldSpec field) {
    final prefix = '${card.id}.';
    final key = field.id.startsWith(prefix) ? field.id.substring(prefix.length) : field.id;
    if (card.tank != null && key == 'height') return 'level';
    if (card.tank != null && key == 'liters') return 'volume';
    return key;
  }

  static Map<String, dynamic> _object(Object? value, String path) {
    if (value is Map<String, dynamic>) return value;
    throw FormatException('$path harus berupa objek JSON.');
  }

  // Nama dari file Pengayoman v6 dipetakan ke ID perangkat yang tetap.
  static Map<String, dynamic> _pengayoman(Map<String, dynamic> root) {
    const roots = {'main_power', 'recti', 'ups', 'ruang_perangkat'};
    final sections = Map<String, dynamic>.of(root)..remove('siteId');
    if (sections.isEmpty || sections.keys.any((k) => !roots.contains(k))) {
      throw const FormatException('File bukan draf checklist atau contoh Pengayoman v6.');
    }
    final cards = <String, Map<String, dynamic>>{};

    void add(String id, Object? raw, Map<String, String> names, String path) {
      final values = cards.putIfAbsent(id, () => <String, dynamic>{});
      for (final e in _object(raw, path).entries) {
        final key = names[e.key];
        if (key == null) throw FormatException('Kolom $path.${e.key} tidak dikenal.');
        values[key] = e.value;
      }
    }

    void devices(Object? raw, Map<String, String> ids, Map<String, String> names, String path) {
      for (final e in _object(raw, path).entries) {
        final id = ids[e.key];
        if (id == null) throw FormatException('Perangkat $path.${e.key} tidak dikenal.');
        add(id, e.value, names, '$path.${e.key}');
      }
    }

    final phaseReadings = {
      for (final phase in ['R', 'S', 'T']) 'arus_${phase.toLowerCase()}': 'a$phase',
    };
    if (sections.containsKey('main_power')) {
      for (final e in _object(sections['main_power'], 'main_power').entries) {
        switch (e.key) {
          case 'status_power':
            add('power', e.value, const {
              'status_pln': 'statusPln', 'kwh_meter_1': 'pln1.kwh', 'kwh_meter_2': 'pln2.kwh',
            }, e.key);
            break;
          case 'update_perangkat':
            add('devices', e.value, const {
              'genset_failed': 'failed.genset', 'pac_failed': 'failed.pac',
              'rectifier_failed': 'failed.rectifier', 'ups_failed': 'failed.ups',
              'jumlah_rak_perangkat': 'racks',
            }, e.key);
            break;
          case 'load_pln_1':
          case 'load_pln_2':
            add(e.key == 'load_pln_1' ? 'lvmdp1' : 'lvmdp2', e.value, {
              'load_kva': 'kva', 'load_kw': 'kw', 'cos_phi': 'cos', ...phaseReadings,
              for (final pair in ['R-S', 'S-T', 'T-R', 'R-N', 'S-N', 'T-N', 'N-G'])
                'tegangan_${pair.toLowerCase().replaceAll('-', '_')}': 'v$pair',
            }, e.key);
            break;
          case 'update_genset':
            devices(e.value, const {
              'genset_1': 'gen1', 'genset_2': 'gen2', 'genset_3': 'gen3',
            }, const {
              'status': 'status', 'smu_jam': 'smu', 'smu_menit': 'minutes',
              'suhu': 'temp', 'tegangan_accu': 'volt',
            }, e.key);
            break;
          case 'update_bbm':
            devices(e.value, const {
              'tangki_bulanan_1': 'tank1', 'tangki_bulanan_2': 'tank2', 'tangki_bulanan_3': 'tank3',
              'tangki_harian_1': 'tank4', 'tangki_harian_2': 'tank5',
            }, const {'level': 'level', 'volume': 'volume'}, e.key);
            break;
          default:
            throw FormatException('Bagian main_power.${e.key} tidak dikenal.');
        }
      }
    }
    if (sections.containsKey('recti')) {
      devices(sections['recti'], const {
        'cluster_1_master': 'rect01', 'cluster_2_master': 'rect02', 'cluster_2_slave': 'rect03',
        'cluster_3_master': 'rect04', 'cluster_3_slave': 'rect05', 'cluster_4_master': 'rect06',
        'cluster_4_slave': 'rect07', 'cluster_5_master': 'rect08', 'cluster_5_slave': 'rect09',
        'cluster_6_master': 'rect10', 'cluster_7_master': 'rect11', 'cluster_7_slave': 'rect12',
      }, const {
        'status': 'status', 'load': 'kw', 'arus': 'amp', 'tegangan': 'volt', 'occupancy': 'occ',
      }, 'recti');
    }
    if (sections.containsKey('ups')) {
      devices(sections['ups'], const {'ups_a': 'ups01', 'ups_b': 'ups02', 'ups_c': 'ups03'}, {
        'status': 'status', 'battery_voltage': 'volt', 'runtime': 'runtime', 'load_kw': 'kw',
        'load_kva': 'kva', 'occupancy': 'occ', ...phaseReadings,
        for (final phase in ['R', 'S', 'T']) 'tegangan_${phase.toLowerCase()}': 'v$phase',
      }, 'ups');
    }
    if (sections.containsKey('ruang_perangkat')) {
      devices(sections['ruang_perangkat'], const {
        'lt1_r_genset_1_2': 'f1Genset12', 'lt1_r_genset_3': 'f1Genset3', 'lt1_r_trafo': 'f1Trafo',
        'lt1_r_battery_a': 'f1BatteryA', 'lt1_r_battery_b': 'f1BatteryB', 'lt1_r_battery_c': 'f1BatteryC',
        'lt2_r_ddf': 'f2DDF', 'lt2_r_core_a': 'f2CoreA', 'lt2_r_core_b': 'f2CoreB',
        'lt3_r_radio_a': 'f3RadioA', 'lt3_r_radio_b': 'f3RadioB', 'lt3_r_transmisi': 'f3Transmisi',
        'lt3_r_core': 'f3Core', 'lt4_r_core': 'f4Core', 'lt4_r_containment': 'f4Containment',
        'lt5_r_lift': 'f5Lift',
      }, const {
        'status_vendor': 'vendor', 'status_pac': 'pac', 'suhu': 'temp', 'humidity': 'hum',
      }, 'ruang_perangkat');
    }
    return cards;
  }
}
