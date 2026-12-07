import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:forui/forui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/region_catalog.dart' show configObject;
import '../models/site_checklist_config.dart';
import '../components/app_config_repository.dart';
import '../components/apps_script_client.dart';
import '../components/checklist_photo_button.dart';
import '../components/checklist_photos.dart';
import '../components/checklist_report.dart';
import '../components/checklist_transfer.dart';
import '../components/floating_pill_tabs.dart';
import '../components/number_utils.dart';
import '../components/photo_preview.dart';
import '../components/pin_auth.dart';
import '../components/section_card.dart';
import '../components/site_checklist_card.dart';

class SiteChecklistPage extends StatefulWidget {
  final String siteId;
  final String siteName;

  const SiteChecklistPage({
    super.key,
    required this.siteId,
    required this.siteName,
  });

  @override
  State<SiteChecklistPage> createState() => _SiteChecklistPageState();
}

class _SiteChecklistPageState extends State<SiteChecklistPage>
    with WidgetsBindingObserver {
  SharedPreferences? _prefs;
  SiteChecklistConfig? _config;
  ChecklistPhotos? _photos;

  final Map<String, TextEditingController> _controllers = {};
  final Map<String, String> _selections = {};
  List<String?> _staff = [];

  // Preview boleh diganti saat form diedit. Pending menyimpan isi yang
  // sudah dipilih untuk dikirim dan memakai ID yang sama saat dicoba ulang.
  Map<String, dynamic>? _preview;
  Map<String, dynamic>? _pending;

  String _error = '';
  String _note = '';
  String _report = '';
  int _tab = 0;

  bool _loading = true;
  bool _working = false;
  bool _sending = false;
  bool _calculating = false;
  bool _openingWhatsApp = false;

  Timer? _debounce;
  Future<void> _writes = Future<void>.value();

  bool get _busy => _working || _sending;
  String get _storageId => SiteChecklistConfig.storageId(widget.siteId);
  String get _draftKey => 'checklist_${_storageId}_draft_v1';
  String get _pendingKey => widget.siteId == 'UPD-178'
      ? 'ttc_sudiang_pending_submission'
      : 'checklist_${widget.siteId}_pending';
  String get _url =>
      dotenv.isInitialized ? (dotenv.env['SCRIPT_URL'] ?? '') : '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _saveDraft();
    }
  }

  SiteChecklistConfig? _findForm(Map<String, dynamic> snapshot) {
    Map<String, dynamic>? match;
    String? matchedKey;

    for (final entry in snapshot.entries) {
      if (!entry.key.startsWith('SITE_')) continue;
      final form = configObject(entry.value, entry.key);
      if (form['siteId'] != widget.siteId) continue;

      if (match != null) {
        throw FormatException(
          'Dua konfigurasi untuk ${widget.siteName}: $matchedKey dan ${entry.key}.',
        );
      }
      matchedKey = entry.key;
      match = form;
    }

    if (match == null) return null;
    return SiteChecklistConfig.parse({
      ...match,
      'reportTemplate': snapshot['REPORT_TEMPLATE'],
    });
  }

  Future<void> _load({bool sync = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (sync || prefs.getString(AppConfigRepository.cacheKey) == null) {
        await AppConfigRepository().sync(_url);
      }

      final raw = prefs.getString(AppConfigRepository.cacheKey);
      if (raw == null) {
        throw StateError('Sinkronkan konfigurasi pada halaman utama.');
      }

      final config = _findForm(configObject(raw, 'Config'));
      if (!mounted) return;

      if (config == null) {
        setState(() {
          _config = null;
          _error = '';
          _loading = false;
        });
        return;
      }

      if (config.id != widget.siteId ||
          config.name != widget.siteName ||
          config.pinKey != widget.siteId) {
        throw const FormatException(
          'Identitas site/PIN pada JSON berbeda dari halaman yang dibuka.',
        );
      }

      _prefs = prefs;
      _config = config;
      _staff = List<String?>.filled(config.staffCount, null);

      final draftRaw = prefs.getString(_draftKey);
      final legacyRaw = widget.siteId == 'UPD-178'
          ? prefs.getString('ttc_sudiang_form_data')
          : null;

      final draft = draftRaw == null
          ? <String, dynamic>{}
          : SiteChecklistConfig.map(jsonDecode(draftRaw));
      final storedValues = draft['values'] is Map
          ? SiteChecklistConfig.map(draft['values'])
          : <String, dynamic>{};
      final saved = draft['independentPanels'] == true
          ? storedValues
          : config.migratePanelDraft(storedValues);
      final legacy = legacyRaw == null
          ? <String, dynamic>{}
          : SiteChecklistConfig.map(jsonDecode(legacyRaw));

      for (final f in config.fields) {
        final value = f.readOnly
            ? f.fixed?.toString() ?? ''
            : saved[f.id]?.toString() ??
            (draftRaw == null ? _legacyValue(legacy, f) : '');

        if (f.options.isNotEmpty) {
          if (f.options.contains(value)) {
            _selections[f.id] = value;
          }
        } else {
          _controllers[f.id] = TextEditingController(text: value);
        }
      }

      final people = draft['staff'] is List
          ? draft['staff'] as List
          : [for (var i = 1; i <= config.staffCount; i++) legacy['pelaksana$i']];
      final names = config.names;

      for (var i = 0; i < _staff.length && i < people.length; i++) {
        final name = people[i];
        if (name is String &&
            name.trim().isNotEmpty &&
            (names.isEmpty || names.contains(name))) {
          _staff[i] = name;
        }
      }

      final pendingRaw = prefs.getString(_pendingKey);
      if (pendingRaw != null) {
        _pending = SiteChecklistConfig.map(jsonDecode(pendingRaw));
        _report = _pending!['reportText']?.toString() ?? '';
        _note = 'Ada laporan tersimpan yang belum selesai dikirim.';
      } else {
        _report = draft['report']?.toString() ?? '';
        if (draft['preview'] is Map &&
            draft['previewConfig'] == jsonEncode(config.json)) {
          _preview = SiteChecklistConfig.map(draft['preview']);
        } else if (draft['preview'] != null) {
          _report = '';
        }
      }

      final photos = ChecklistPhotos(config, prefs);
      _photos = photos;
      try {
        await photos.restore();
      } catch (e) {
        _note = 'Pemulihan foto: $e';
      }

      if (!mounted) return;
      for (final f in config.fields.where(
            (f) => !f.readOnly && f.options.isEmpty,
      )) {
        // Perpindahan kursor juga memberi notifikasi pada controller.
        // Hanya perubahan teks yang membatalkan preview.
        final controller = _controllers[f.id]!;
        var previousText = controller.text;
        controller.addListener(() {
          final text = controller.text;
          if (text == previousText) return;
          previousText = text;
          _changed(f.id);
        });
      }

      setState(() {
        _loading = false;
        _error = '';
      });
      await _saveDraft();
    } catch (e) {
      if (!mounted) return;
      for (final controller in _controllers.values) {
        controller.dispose();
      }
      _controllers.clear();
      _selections.clear();
      _config = null;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  String _legacyValue(Map<String, dynamic> legacy, ChecklistFieldSpec f) {
    dynamic value = legacy;
    if (f.legacy == null) return '';

    for (final key in f.legacy!.split('.')) {
      if (value is Map) {
        value = value[key];
      } else if (value is List) {
        final index = int.tryParse(key);
        value = index != null && index >= 0 && index < value.length
            ? value[index]
            : null;
      } else {
        return '';
      }
    }

    if (value == null) return '';
    if (f.id.endsWith('.liters')) {
      return (NumberUtils.parseLiter(value.toString()) ?? 0).toString();
    }
    return value.toString();
  }

  Map<String, String> _values() => {
    ..._controllers.map((key, value) => MapEntry(key, value.text)),
    ..._selections,
  };

  void _changed(String id) {
    if (_calculating || !mounted) return;

    if (_preview != null) {
      _preview = null;
      _report = '';
      _note = 'Isian berubah. Generate ulang sebelum mengirim.';
    }

    if (id.endsWith('.height')) {
      final tanks = _config!.items('tanks').where(
            (tank) => '${tank['id']}.height' == id,
      );
      final height = ChecklistReport.number(_controllers[id]?.text);
      if (tanks.isNotEmpty) {
        _calculating = true;
        try {
          _controllers['${tanks.first['id']}.liters']!.text =
          height == null || !height.isFinite
              ? ''
              : SiteChecklistConfig.tankLiters(tanks.first, height)
              .round()
              .toString();
        } finally {
          _calculating = false;
        }
      }
    }

    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _saveDraft);
    setState(() {});
  }

  Future<void> _saveDraft() {
    final prefs = _prefs;
    final config = _config;
    if (prefs == null || config == null || _loading) {
      return Future<void>.value();
    }

    final encoded = jsonEncode({
      'values': _values(),
      'independentPanels': true,
      'staff': _staff,
      'report': _report,
      if (_preview != null) 'preview': _preview,
      if (_preview != null) 'previewConfig': jsonEncode(config.json),
    });

    _writes = _writes.then((_) async {
      if (!await prefs.setString(_draftKey, encoded)) {
        throw StateError('Draf gagal disimpan.');
      }
    }).catchError((Object e) {
      if (mounted) setState(() => _note = e.toString());
    });
    return _writes;
  }

  Future<bool> _confirm(
      String title,
      String body, {
        String lanjut = 'Lanjutkan',
      }) async {
    if (!mounted) return false;

    final answer = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(body)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(lanjut),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  void _message(String message) {
    if (mounted) setState(() => _note = message);
  }

  Future<void> _generate() async {
    if (_busy || _pending != null) return;
    setState(() => _working = true);

    try {
      final config = _config!;
      final values = _values();
      final people = _staff.map((name) => name?.trim() ?? '').toList();
      final check = config.validateSubmission(values, people, _photos!.has);

      if (check.errors.isNotEmpty) {
        throw StateError(check.errors.join('\n'));
      }

      if (people.toSet().length < people.length) {
        final accepted = await _confirm(
          'Petugas sama',
          'Ada nama petugas yang sama. Lanjutkan?',
        );
        if (!accepted || !mounted) return;
      }

      if (check.warnings.isNotEmpty) {
        final accepted = await _confirm(
          'Periksa hasil checklist',
          '${check.warnings.join('\n')}\n\nTetap buat pratinjau laporan?',
        );
        if (!accepted || !mounted) return;
      }

      final now = DateTime.now().toUtc();
      final reportId = now.millisecondsSinceEpoch.toString();
      final report = ChecklistReport.build(
        config, values, people, now, reportId,
      );

      setState(() {
        _preview = {
          'reportId': reportId,
          'sheetRow': report.row,
          'reportText': report.text,
          'attempts': 0,
          'formSchema': 3,
        };
        _report = report.text;
        _note = 'Laporan siap ditinjau. Tekan Kirim jika sudah sesuai.';
      });
      await _saveDraft();
    } catch (e) {
      _message(e.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _sendPreview() async {
    final preview = _preview;
    if (_busy || preview == null || _pending != null) return;

    final check = _config!.validateSubmission(_values(), _staff, _photos!.has);
    if (check.errors.isNotEmpty) {
      _message(check.errors.first);
      return;
    }

    setState(() => _working = true);
    try {
      if (!await _prefs!.setString(_pendingKey, jsonEncode(preview))) {
        throw StateError('Pengiriman dibatalkan karena laporan gagal disimpan.');
      }

      _pending = preview;
      _preview = null;
      await _saveDraft();
      if (mounted) await _send();
    } catch (e) {
      _message(e.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<bool> _reauthenticate() async {
    if (!mounted) return false;

    return await showFDialog<bool>(
      context: context,
      builder: (context, style, animation) => PinDialog(
        style: style,
        animation: animation,
        title: 'Verifikasi Perangkat',
        description: 'Masukkan PIN site untuk verifikasi online.',
        verify: (pin) async {
          final result = await PinAuth.verifyOnServer(
            _prefs!, widget.siteId, pin,
          );
          if (result?.status == PinServerStatus.ok) {
            await PinAuth.saveLocal(_prefs!, widget.siteId, pin);
            return null;
          }
          return result?.message ?? 'Verifikasi gagal. Periksa koneksi internet.';
        },
      ),
    ) ??
        false;
  }

  Future<void> _send({bool allowReauth = true}) async {
    final pending = _pending;
    if (pending == null || _sending) return;

    if (mounted) setState(() => _sending = true);
    var auth = false;

    try {
      if (_url.isEmpty) throw StateError('SCRIPT_URL belum diatur.');

      pending['attempts'] = ((pending['attempts'] as num?)?.toInt() ?? 0) + 1;
      if (!await _prefs!.setString(_pendingKey, jsonEncode(pending))) {
        throw StateError('Pending gagal disimpan.');
      }

      final response = await AppsScriptClient.postJson(_url, {
        'site_target': widget.siteName,
        'token': PinAuth.getToken(_prefs!, widget.siteId) ?? '',
        'data': pending['sheetRow'],
        'formSchema': pending['formSchema'] ?? 1,
      });

      if (response.statusCode != 200) {
        throw StateError(
          'HTTP ${response.statusCode}. Laporan tetap tersimpan.',
        );
      }

      final result = SiteChecklistConfig.map(jsonDecode(response.body));
      if (result['status'] == 'success') {
        if (!await _prefs!.remove(_pendingKey)) {
          throw StateError(
            'Data terkirim tetapi pending belum terhapus. '
                'Kirim ulang akan menggunakan ID yang sama.',
          );
        }
        _pending = null;

        final warnings = (result['warnings'] as List?) ?? [];
        final unmatched = (result['unmatched'] as List?) ?? [];
        _message([
          result['message']?.toString() ?? 'Data berhasil dikirim.',
          if (warnings.isNotEmpty) warnings.join('\n'),
          if (unmatched.isNotEmpty) 'Kolom tidak cocok: ${unmatched.join(', ')}',
        ].join('\n'));
      } else {
        auth = result['code'] == 'auth_required';
        _message(
          '${result['message'] ?? 'Pengiriman ditolak.'}\n'
              'Laporan tetap tersimpan.',
        );
      }
    } catch (e) {
      _message(
        'Pengiriman belum selesai: $e\n'
            'Gunakan Kirim ulang. ID laporan tetap sama.',
      );
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      } else {
        _sending = false;
      }
    }

    if (auth && allowReauth && mounted && await _reauthenticate()) {
      await _send(allowReauth: false);
    }
  }

  Future<void> _capture(String id) async {
    if (_busy) return;
    setState(() => _working = true);

    try {
      final photo = _config!.items('photos').firstWhere((p) => p['id'] == id);
      if (_photos!.has(id)) {
        final retake = await showPhotoPreview(
          context,
          title: photo['label'] as String,
          path: _photos!.paths[id]!,
        );
        if (!retake || !mounted) return;
      }
      await _photos!.capture(id);
    } catch (e) {
      _message('Kamera gagal: $e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _collage(Map<String, dynamic> collage) async {
    if (_busy) return;
    setState(() => _working = true);
    try {
      await _photos!.saveCollage(collage);
      _message('${collage['name']} disimpan ke galeri.');
    } catch (e) {
      _message(e.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _discardPending() async {
    if (_busy) return;
    final accepted = await _confirm(
      'Hapus pending?',
      'Batalkan laporan tersimpan ini? Jika koneksi sebelumnya terputus, '
          'periksa spreadsheet sebelum membuat laporan baru.',
    );
    if (!accepted || !mounted) return;

    if (!await _prefs!.remove(_pendingKey)) {
      _message('Pending gagal dihapus.');
      return;
    }
    if (mounted) {
      setState(() {
        _pending = null;
        _note = 'Pending dihapus. Isian form tetap tersedia.';
      });
    }
  }

  Future<void> _reset() async {
    if (_busy) return;
    final accepted = await _confirm(
      'Kosongkan form?',
      'Semua isian dan pilihan petugas akan dikosongkan. '
          'Laporan pending tetap disimpan.',
    );
    if (!accepted || !mounted) return;

    setState(() => _working = true);
    try {
      _calculating = true;
      try {
        for (final f in _config!.fields.where(
              (f) => !f.readOnly && f.options.isEmpty,
        )) {
          _controllers[f.id]!.clear();
        }
        _preview = null;
        _selections.clear();
        _staff = List<String?>.filled(_config!.staffCount, null);
        if (_pending == null) _report = '';
      } finally {
        _calculating = false;
      }
      await _photos!.clear();
      await _saveDraft();
    } catch (e) {
      _message(e.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Widget _card(ChecklistCardSpec spec, {bool embedded = false}) {
    return SiteChecklistCard(
      embedded: embedded,
      key: ValueKey(spec.id),
      spec: spec,
      controllers: _controllers,
      selections: _selections,
      onSelect: (id, value) {
        if (_selections[id] == value) return;
        _selections[id] = value;
        _changed(id);
      },
      photos: [
        for (final id in spec.photos)
          ChecklistPhotoButton(
            label: _config!.items('photos').firstWhere(
                  (p) => p['id'] == id,
            )['label'] as String,
            requiredPhoto: _config!.items('photos').firstWhere(
                  (p) => p['id'] == id,
            )['required'] == true,
            hasPhoto: _photos!.has(id),
            busy: _busy,
            onPressed: () => _capture(id),
          ),
      ],
    );
  }

  List<Widget> _groupCards(String tab) {
    final config = _config!;
    final groups = <String, List<ChecklistCardSpec>>{};
    for (final card in config.cardsFor(tab)) {
      groups.putIfAbsent(config.groupOf(card), () => []).add(card);
    }

    const titles = {
      'gensets': 'Update Genset',
      'tanks': 'Update BBM',
      'rectifiers': 'Update Rectifier',
      'ups': 'Update UPS',
      'rooms': 'Update Ruang Perangkat',
    };

    return groups.entries.map((entry) {
      final title = titles[entry.key];
      if (title == null) return _card(entry.value.single);

      final specs = entry.value;
      final fuel = entry.key == 'tanks'
          ? FuelSummary.fromReadings(config, _values())
          : null;

      return SectionCard(
        title: title,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < specs.length; i++) ...[
              if (i > 0) const Divider(height: 24),
              Text(
                specs[i].title.split(' — ').skip(1).join(' — '),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              _card(specs[i], embedded: true),
            ],
            if (fuel != null) ...[
              const Divider(height: 24),
              Text('Total Solar: ${ChecklistReport.display(fuel.totalLiters)} L'),
              Text(fuel.backupText),
            ],
          ],
        ),
      );
    }).toList();
  }

  Widget _navigation() {
    final config = _config!;
    final values = _values();
    final progress = <String>[];

    for (final tab in config.tabIds) {
      final fields = config.cardsFor(tab).expand(
            (card) => card.rows.expand((row) => row).where(
              (f) => !card.isOff(values) || f.options.isNotEmpty,
        ),
      ).where((f) => !f.readOnly).toList();

      final filled = fields.where(
            (f) => values[f.id]?.trim().isNotEmpty ?? false,
      ).length;
      progress.add(
        fields.isNotEmpty && filled == fields.length
            ? '✓'
            : '$filled/${fields.length}',
      );
    }

    progress.add(_pending != null ? 'Pending' : (_report.isNotEmpty ? 'Tersedia' : ''));
    return FloatingPillTabs(
      labels: [
        for (final id in config.tabIds)
          config.mode == 'floor' ? 'Lt. $id' : config.tabLabel(id),
        'Report',
      ],
      progress: progress,
      selectedIndex: _tab,
      onSelected: (i) => setState(() => _tab = i),
    );
  }

  Widget _staffCard(List<String> names) {
    Widget field(int i) {
      final decoration = InputDecoration(
        labelText: 'Pelaksana ${i + 1}',
        border: const OutlineInputBorder(),
      );

      void save(String? name) {
        if (_staff[i] == name) return;
        _staff[i] = name;
        _changed('staff');
      }

      if (names.isEmpty) {
        return TextFormField(
          initialValue: _staff[i] ?? '',
          enabled: !_busy,
          decoration: decoration,
          keyboardType: TextInputType.name,
          textCapitalization: TextCapitalization.words,
          textInputAction: i + 1 < _staff.length
              ? TextInputAction.next
              : TextInputAction.done,
          maxLines: null,
          inputFormatters: [
            FilteringTextInputFormatter.deny(
              RegExp(r'[\r\n]+'),
              replacementString: ' ',
            ),
          ],
          onChanged: save,
        );
      }

      return DropdownButtonFormField<String>(
        initialValue: _staff[i],
        decoration: decoration,
        isExpanded: true,
        isDense: false,
        itemHeight: null,
        items: [
          for (final name in names)
            DropdownMenuItem(value: name, child: Text(name, softWrap: true)),
        ],
        onChanged: _busy ? null : save,
      );
    }

    return SectionCard(
      title: 'Petugas Pelaksana',
      child: Column(
        key: ObjectKey(_staff),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < _staff.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            field(i),
          ],
        ],
      ),
    );
  }

  Future<void> _openWhatsApp() async {
    if (_openingWhatsApp || _report.isEmpty) return;

    final uri = Uri(
      scheme: 'whatsapp',
      host: 'send',
      query: 'text=${Uri.encodeComponent(_report)}',
    );
    const failure =
        'WhatsApp tidak dapat dibuka. Gunakan tombol Salin untuk menyalin laporan.';

    setState(() => _openingWhatsApp = true);
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        _message(failure);
      }
    } on Exception {
      _message(failure);
    } finally {
      if (mounted) setState(() => _openingWhatsApp = false);
    }
  }

  Future<void> _importChecklist() async {
    final config = _config;
    if (_busy || config == null || config.json['import'] != true) return;
    setState(() => _working = true);

    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Impor checklist',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (file == null || !mounted) return;

      final imported = ChecklistTransfer.decode(
        config,
        utf8.decode(await file.readAsBytes()),
      );
      if (!mounted) return;

      final existing = _values();
      final hasInput = config.fields.any(
            (f) => !f.readOnly && (existing[f.id]?.trim().isNotEmpty ?? false),
      );
      final hasStaff = _staff.any((name) => name?.trim().isNotEmpty ?? false);
      final hasPhotos = config.items('photos').any(
            (photo) => _photos!.has(photo['id'] as String),
      );

      if (hasInput || hasStaff || hasPhotos || _pending != null) {
        final accepted = await _confirm(
          'Ganti isian checklist?',
          'Isian pengukuran dan status akan diganti dengan isi file. '
              'Kolom yang tidak ada dalam file akan dikosongkan. '
              'Nama pelaksana dan foto tetap tersimpan.',
        );
        if (!accepted || !mounted) return;
      }

      _debounce?.cancel();
      _calculating = true;
      try {
        _selections.clear();
        for (final f in config.fields.where((f) => !f.readOnly)) {
          final value = imported[f.id];
          if (f.options.isEmpty) {
            _controllers[f.id]!.text = value ?? '';
          } else if (value != null) {
            _selections[f.id] = value;
          }
        }
      } finally {
        _calculating = false;
      }

      setState(() {
        _preview = null;
        if (_pending == null) _report = '';
        _note = 'Draf berhasil diimpor. Periksa isian sebelum Generate.';
      });
      await _saveDraft();
    } catch (e) {
      _message('Gagal mengimpor checklist. $e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _exportChecklist() async {
    final config = _config;
    if (_busy || config == null || config.json['import'] != true) return;
    setState(() => _working = true);

    try {
      final values = _values();
      final check = config.validateSubmission(values, _staff, _photos!.has);

      if (check.errors.isNotEmpty) {
        final accepted = await _confirm(
          'Ekspor draf yang belum siap dikirim?',
          '${check.errors.first}\n\n'
              'Anda tetap dapat mengekspor draf ini dan melanjutkannya di perangkat lain.',
          lanjut: 'Lanjut ekspor',
        );
        if (!accepted || !mounted) return;
      }

      final data = ChecklistTransfer.encode(config, values);
      final id = config.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

      final offsetMinutes = ((config.json['utcOffsetHours'] as num) * 60).round();
      final time = DateTime.now().toUtc().add(Duration(minutes: offsetMinutes));
      String pad(int value) => value.toString().padLeft(2, '0');
      final stamp = '${time.year}-${pad(time.month)}-${pad(time.day)}_'
          '${pad(time.hour)}-${pad(time.minute)}-${pad(time.second)}';

      final file = await FilePicker.saveFile(
        dialogTitle: 'Ekspor checklist',
        fileName: 'Checklist_${id}_$stamp.json',
        mimeType: 'application/json',
        bytes: utf8.encode(data),
      );
      if (file != null) _message('Draf checklist berhasil diekspor.');
    } catch (e) {
      _message('Gagal mengekspor checklist. $e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Widget _reportTab() {
    final config = _config!;
    final values = _values();
    final check = config.validateSubmission(values, _staff, _photos!.has);
    final fields = config.cards.expand(
          (card) => card.rows.expand((row) => row).where(
            (f) => !card.isOff(values) || f.options.isNotEmpty,
      ),
    ).where((f) => !f.readOnly).toList();

    final filled = fields.where(
          (f) => values[f.id]?.trim().isNotEmpty ?? false,
    ).length;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        12, 12, 12, 100 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Text(
          'Terisi $filled/${fields.length} kolom',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: fields.isEmpty ? 0 : filled / fields.length,
        ),
        const SizedBox(height: 12),

        if (config.json['import'] == true) ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : _importChecklist,
                icon: const Icon(Icons.file_open),
                label: const Text('Impor JSON'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _exportChecklist,
                icon: const Icon(Icons.save_alt),
                label: const Text('Ekspor JSON'),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],

        _staffCard(config.names),

        SectionCard(
          title: 'Kolase Foto',
          child: Wrap(
            spacing: 8,
            children: [
              for (final collage in config.items('collages'))
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _collage(collage),
                  icon: const Icon(Icons.grid_view),
                  label: Text(collage['name'] as String),
                ),
            ],
          ),
        ),

        if (_pending != null) ...[
          const Text('Laporan pending akan dikirim ulang persis seperti saat dibuat.'),
          FilledButton(
            onPressed: _busy ? null : _send,
            child: const Text('Kirim ulang'),
          ),
          TextButton(
            onPressed: _busy ? null : _discardPending,
            child: const Text('Hapus pending'),
          ),
        ] else ...[
          if (check.errors.isNotEmpty)
            Text('Generate terkunci. ${check.errors.first}'),
          FilledButton(
            onPressed: _busy || check.errors.isNotEmpty ? null : _generate,
            child: const Text('Generate'),
          ),
          FilledButton(
            onPressed: _busy || check.errors.isNotEmpty || _preview == null
                ? null
                : _sendPreview,
            child: const Text('Kirim'),
          ),
        ],

        if (_busy) const LinearProgressIndicator(),

        if (_report.isNotEmpty)
          SectionCard(
            title: 'Teks Laporan',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: _report));
                        _message('Teks laporan disalin.');
                      },
                      child: const Text('Salin'),
                    ),
                    OutlinedButton(
                      onPressed: _openingWhatsApp ? null : _openWhatsApp,
                      child: const Text('Bagikan ke WhatsApp'),
                    ),
                  ],
                ),
                SelectableText(_report),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.siteName),
        actions: [
          if (config != null && !_loading)
            IconButton(
              tooltip: 'Kosongkan form',
              onPressed: _busy ? null : _reset,
              icon: const Icon(Icons.restart_alt),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error.isNotEmpty
          ? Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () {
                  setState(() => _loading = true);
                  _load(sync: true);
                },
                child: const Text('Coba lagi & sinkronkan'),
              ),
            ],
          ),
        ),
      )
          : config == null
          ? const Center(child: Text('konfigurasi Belum Ada'))
          : Stack(
        children: [
          Column(
            children: [
              if (_note.isNotEmpty)
                Container(
                  width: double.infinity,
                  color: const Color(0xFFFFF3CD),
                  constraints: const BoxConstraints(maxHeight: 160),
                  padding: const EdgeInsets.all(10),
                  child: SingleChildScrollView(child: Text(_note)),
                ),
              Expanded(
                child: _tab == config.tabIds.length
                    ? _reportTab()
                    : AbsorbPointer(
                  absorbing: _busy,
                  child: ListView(
                    key: PageStorageKey(config.tabIds[_tab]),
                    padding: EdgeInsets.fromLTRB(
                      12,
                      12,
                      12,
                      100 + MediaQuery.paddingOf(context).bottom,
                    ),
                    children: _groupCards(config.tabIds[_tab]),
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: SafeArea(top: false, child: _navigation()),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _saveDraft();
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }
}