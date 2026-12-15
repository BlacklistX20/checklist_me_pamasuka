import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import '../components/checklist_ocr.dart';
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
import '../components/app_dialog.dart';
import '../components/app_notifier.dart';
import '../components/apps_script_client.dart';
import '../components/pin_auth.dart';
import '../components/number_utils.dart';
import '../components/section_card.dart';
import '../components/site_checklist_card.dart';
import '../components/floating_pill_tabs.dart';
import '../components/checklist_photo_button.dart';
import '../components/checklist_photos.dart';
import '../components/collage_preview.dart';
import '../components/checklist_report.dart';
import '../components/checklist_transfer.dart';
import '../components/photo_preview.dart';

/// Form bersama untuk site yang sudah dipilih dan diverifikasi pada halaman utama.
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

class _SiteChecklistPageState extends State<SiteChecklistPage> with WidgetsBindingObserver {
  SharedPreferences? _prefs;
  SiteChecklistConfig? _config;
  ChecklistPhotos? _photos;
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, String> _ocrValues = {};
  final Map<String, String> _selections = {};
  List<String?> _staff = [];
  Map<String, dynamic>? _pending;
  String _error = '', _report = '';
  int _tab = 0;
  bool _loading = true, _working = false, _sending = false, _calculating = false;
  bool _openingWhatsApp = false;
  // True setelah laporan terkirim; foto boleh dihapus. Dikosongkan bila isian,
  // foto, atau laporan berubah.
  bool _reportSent = false;
  Timer? _debounce;
  Future<void> _writes = Future<void>.value();
  bool get _busy => _working || _sending;
  String get _storageId => SiteChecklistConfig.storageId(widget.siteId);
  String get _draftKey => 'checklist_${_storageId}_draft_v1';
  String get _pendingKey => widget.siteId == 'UPD-178' ? 'ttc_sudiang_pending_submission' : 'checklist_${widget.siteId}_pending';
  String get _url => dotenv.isInitialized ? (dotenv.env['SCRIPT_URL'] ?? '') : '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) { _saveDraft(); }
  }

  SiteChecklistConfig? _findForm(Map<String, dynamic> snapshot) {
    Map<String, dynamic>? match;
    String? matchedKey;
    for (final entry in snapshot.entries) {
      if (!entry.key.startsWith('SITE_')) continue;
      final form = configObject(entry.value, entry.key);
      if (form['siteId'] != widget.siteId) continue;
      if (match != null) {
        throw FormatException('Dua konfigurasi untuk ${widget.siteName}: $matchedKey dan ${entry.key}.');
      }
      matchedKey = entry.key;
      match = form;
    }
    return match == null ? null : SiteChecklistConfig.parse({
      ...match, 'reportTemplate': snapshot['REPORT_TEMPLATE'],
    });
  }

  Future<void> _load({bool sync = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (sync || prefs.getString(AppConfigRepository.cacheKey) == null) {
        await AppConfigRepository().sync(_url);
      }
      final raw = prefs.getString(AppConfigRepository.cacheKey);
      if (raw == null) { throw StateError('Sinkronkan konfigurasi pada halaman utama.'); }
      final data = configObject(raw, 'Config');
      final config = _findForm(data);
      if (!mounted) return;
      if (config == null) {
        setState(() {
          _config = null;
          _error = '';
          _loading = false;
        });
        return;
      }
      if (config.id != widget.siteId || config.name != widget.siteName || config.pinKey != widget.siteId) {
        throw const FormatException('Identitas site/PIN pada JSON berbeda dari halaman yang dibuka.');
      }
      _prefs = prefs; _config = config;
      _staff = List<String?>.filled(config.staffCount, null);
      final draftRaw = prefs.getString(_draftKey);
      final legacyRaw = widget.siteId == 'UPD-178' ? prefs.getString('ttc_sudiang_form_data') : null;
      final draft = draftRaw == null ? <String, dynamic>{} : SiteChecklistConfig.map(jsonDecode(draftRaw));
      final storedValues = draft['values'] is Map ? SiteChecklistConfig.map(draft['values']) : <String, dynamic>{};
      final saved = draft['independentPanels'] == true
          ? storedValues : config.migratePanelDraft(storedValues);
      final legacy = legacyRaw == null ? <String, dynamic>{} : SiteChecklistConfig.map(jsonDecode(legacyRaw));
      for (final f in config.fields) {
        final value = f.readOnly ? f.fixed?.toString() ?? '' :
        (saved[f.id]?.toString() ?? (draftRaw == null ? _legacyValue(legacy, f) : ''));
        if (f.options.isNotEmpty) {
          if (f.options.contains(value)) { _selections[f.id] = value; }
        } else {
          _controllers[f.id] = TextEditingController(text: value);
        }
      }
      _syncAllRectifiers();
      final marked = draft['ocrValues'];
      if (marked is Map) {
        for (final e in _controllers.entries) {
          if (marked[e.key] == e.value.text && e.value.text.isNotEmpty) _ocrValues[e.key] = e.value.text;
        }
      }
      final people = draft['staff'] is List ? draft['staff'] as List :
      [for (var i = 1; i <= config.staffCount; i++) legacy['pelaksana$i']];
      final staffNames = config.names;
      for (var i = 0; i < _staff.length && i < people.length; i++) {
        final name = people[i];
        if (name is String && name.trim().isNotEmpty && (staffNames.isEmpty || staffNames.contains(name))) {
          _staff[i] = name;
        }
      }
      final pendingRaw = prefs.getString(_pendingKey);
      if (pendingRaw != null) {
        _pending = SiteChecklistConfig.map(jsonDecode(pendingRaw));
        _report = _pending!['reportText']?.toString() ?? '';
        _message('Ada laporan tersimpan yang belum selesai dikirim.', type: NoticeType.warning, duration: const Duration(seconds: 8));
      } else {
        _report = draft['report']?.toString() ?? '';
        _reportSent = draft['reportSent'] == true;
      }
      final photos = ChecklistPhotos(config, prefs);
      _photos = photos;
      try { await photos.restore(); } catch (e) { _message('Pemulihan foto: $e', type: NoticeType.error); }
      if (!mounted) { return; }
      for (final f in config.fields.where((f) => !f.readOnly && f.options.isEmpty)) {
        final controller = _controllers[f.id]!;
        var previous = controller.text;
        controller.addListener(() {
          if (controller.text == previous) return;
          previous = controller.text;
          _changed(f.id);
        });
      }
      setState(() { _loading = false; _error = ''; });
      await _saveDraft();
    } catch (e) {
      if (mounted) {
        for (final c in _controllers.values) { c.dispose(); }
        _controllers.clear(); _selections.clear(); _config = null;
        setState(() { _loading = false; _error = e.toString(); });
      }
    }
  }

  String _legacyValue(Map<String, dynamic> legacy, ChecklistFieldSpec f) {
    dynamic value = legacy;
    if (f.legacy == null) { return ''; }
    for (final key in f.legacy!.split('.')) {
      if (value is Map) { value = value[key]; }
      else if (value is List) {
        final index = int.tryParse(key);
        value = index != null && index >= 0 && index < value.length ? value[index] : null;
      } else { return ''; }
    }
    if (value == null) { return ''; }
    if (f.id.endsWith('.liters')) {
      return (NumberUtils.parseLiter(value.toString()) ?? 0).toString();
    }
    return value.toString();
  }
  Map<String, String> _values() => {
    ..._controllers.map((key, value) => MapEntry(key, value.text)), ..._selections,
  };
  void _changed(String id) {
    if (_calculating || !mounted) { return; }
    _reportSent = false;
    if (_controllers[id]?.text != _ocrValues[id]) _ocrValues.remove(id);
    if (id.endsWith('.amp') || id.endsWith('.volt')) {
      for (final r in _config!.items('rectifiers')) {
        if (r['id'] == id.split('.').first && r['capacityA'] is num) {
          _calculating = true;
          try {
            _syncRectifier(r['id'] as String, r['capacityA'] as num,
                updateOccupancy: id.endsWith('.amp'));
          }
          finally { _calculating = false; }
          break;
        }
      }
    }
    if (id.endsWith('.height')) {
      final tanks = _config!.items('tanks').where((t) => '${t['id']}.height' == id);
      final h = ChecklistReport.number(_controllers[id]?.text);
      if (tanks.isNotEmpty) {
        _calculating = true;
        _controllers['${tanks.first['id']}.liters']!.text = h == null || !h.isFinite ? '' :
        SiteChecklistConfig.tankLiters(tanks.first, h).round().toString();
        _calculating = false;
      }
    }
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _saveDraft);
    setState(() {});
  }
  Future<void> _saveDraft() {
    final prefs = _prefs;
    if (prefs == null || _config == null || _loading) { return Future<void>.value(); }
    final encoded = jsonEncode({'ocrValues': _ocrValues, 'values': _values(), 'independentPanels': true, 'staff': _staff, 'report': _report, 'reportSent': _reportSent});
    // Urutan penulisan tetap, supaya draft lama tidak menimpa perubahan terbaru.
    _writes = _writes.then((_) async {
      if (!await prefs.setString(_draftKey, encoded)) { throw StateError('Draft gagal disimpan.'); }
    }).catchError((Object e) {
      _message(e.toString(), type: NoticeType.error);
    });
    return _writes;
  }
  Future<bool> _confirm(String title, String body) async {
    if (!mounted) { return false; }
    return await showFDialog<bool>(
      context: context,
      builder: (dialogContext, style, animation) => AppDialog(
        style: style,
        animation: animation,
        title: Text(title),
        body: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.45),
          child: SingleChildScrollView(child: Text(body)),
        ),
        actions: [
          FButton(onPress: () => Navigator.of(dialogContext).pop(true), child: const Text('Lanjutkan')),
          FButton(
            variant: FButtonVariant.outline,
            onPress: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
        ],
      ),
    ) ?? false;
  }

  /// Pemberitahuan di atas layar (ketuk untuk menutup, hilang sendiri). Tidak butuh
  /// BuildContext, jadi tetap tampil bila halaman sudah ditutup.
  void _message(String message, {NoticeType type = NoticeType.info, Duration? duration}) {
    AppNotifier.show(message, type: type, duration: duration);
  }

  Future<void> _generate() async {
    if (_busy || _pending != null) { return; }
    setState(() => _working = true);
    try {
      final people = _staff.map((name) => name?.trim() ?? '').toList();
      final config = _config!;
      final values = _values();
      final check = config.validateSubmission(values, people, _photos!.has);
      if (check.errors.isNotEmpty) { throw StateError(check.errors.join('\n')); }
      if (people.toSet().length < people.length && !await _confirm('Petugas sama', 'Ada nama petugas yang sama. Lanjutkan?')) { return; }
      if (!mounted) { return; }
      if (check.warnings.isNotEmpty && !await _confirm('Periksa hasil checklist', '${check.warnings.join('\n')}\n\nTetap buat laporan?')) { return; }
      if (!mounted) { return; }
      final now = DateTime.now().toUtc();
      final reportId = now.millisecondsSinceEpoch.toString();
      final report = ChecklistReport.build(config, values, people, now, reportId);
      final pending = <String, dynamic>{'reportId': reportId, 'sheetRow': report.row,
        'reportText': report.text, 'attempts': 0, 'formSchema': 3};
      if (!await _prefs!.setString(_pendingKey, jsonEncode(pending))) { throw StateError('Laporan gagal disimpan. Pengiriman dibatalkan.'); }
      _pending = pending; _report = report.text; _reportSent = false;
      await _saveDraft();
      if (mounted) { setState(() {}); }
      _message('Laporan siap. Tekan Kirim Laporan saat siap mengirim.', type: NoticeType.success);
    } catch (e) { _message(e.toString(), type: NoticeType.error); }
    finally { if (mounted) { setState(() => _working = false); } }
  }

  Future<bool> _reauthenticate() async {
    if (!mounted) { return false; }
    return await showFDialog<bool>(context: context,
      builder: (context, style, animation) => PinDialog(style: style, animation: animation,
        title: 'Verifikasi Perangkat', description: 'Masukkan PIN site untuk verifikasi online.',
        verify: (pin) async {
          final result = await PinAuth.verifyOnServer(widget.siteId, pin);
          if (result?.status == PinServerStatus.ok) {
            await PinAuth.saveLocal(widget.siteId, pin);
            return null;
          }
          return result?.message ?? 'Verifikasi gagal. Periksa PIN dan koneksi internet.';
        },
      ),
    ) ?? false;
  }
  Future<void> _send({bool allowReauth = true}) async {
    final pending = _pending;
    if (pending == null || _sending) { return; }
    if (mounted) { setState(() => _sending = true); }
    var auth = false;
    try {
      if (_url.isEmpty) { throw StateError('SCRIPT_URL belum diatur.'); }
      pending['attempts'] = ((pending['attempts'] as num?)?.toInt() ?? 0) + 1;
      if (!await _prefs!.setString(_pendingKey, jsonEncode(pending))) { throw StateError('Pending gagal disimpan.'); }
      final response = await AppsScriptClient.postJson(_url, {
        'site_target': widget.siteName, 'token': PinAuth.getToken(widget.siteId) ?? '',
        'data': pending['sheetRow'], 'formSchema': pending['formSchema'] ?? 1,
      });
      if (response.statusCode != 200) { throw StateError('HTTP ${response.statusCode}. Laporan tetap tersimpan.'); }
      final result = SiteChecklistConfig.map(jsonDecode(AppsScriptClient.decode(response)));
      if (result['status'] == 'success') {
        if (!await _prefs!.remove(_pendingKey)) { throw StateError('Data terkirim tetapi pending belum terhapus; retry menggunakan ID yang sama.'); }
        _pending = null;
        _reportSent = true;
        await _saveDraft();
        final warnings = (result['warnings'] as List?) ?? [];
        final unmatched = (result['unmatched'] as List?) ?? [];
        final hasNotes = warnings.isNotEmpty || unmatched.isNotEmpty;
        _message('${result['message'] ?? 'Data berhasil dikirim.'}${warnings.isEmpty ? '' : '\n${warnings.join('\n')}'}${unmatched.isEmpty ? '' : '\nKolom tidak cocok: ${unmatched.join(', ')}'}',
            type: hasNotes ? NoticeType.warning : NoticeType.success,
            duration: hasNotes ? const Duration(seconds: 15) : null);
      } else {
        auth = result['code'] == 'auth_required';
        _message('${result['message'] ?? 'Pengiriman ditolak.'}\nLaporan tetap tersimpan.', type: NoticeType.error, duration: const Duration(seconds: 8));
      }
    } catch (e) { _message('Pengiriman belum selesai: $e\nGunakan Kirim ulang; ID laporan tetap sama.', type: NoticeType.error, duration: const Duration(seconds: 8)); }
    finally { if (mounted) { setState(() => _sending = false); } else { _sending = false; } }
    if (auth && allowReauth && mounted && await _reauthenticate()) { await _send(allowReauth: false); }
  }

  bool get _ocrEnabled => _config?.json['ocrEnabled'] == true;

  void _syncRectifier(String id, num capacity, {
    bool onlyEmpty = false,
    bool updateOccupancy = true,
  }) {
    final amp = ChecklistReport.number(_controllers['$id.amp']?.text);
    final volt = ChecklistReport.number(_controllers['$id.volt']?.text);
    final load = _controllers['$id.kw']!;
    final occupancy = _controllers['$id.occ']!;

    if (!onlyEmpty || load.text.trim().isEmpty) {
      load.text = amp == null || volt == null
          ? '' : ChecklistReport.display(amp * volt / 1000);
    }
    if (updateOccupancy && (!onlyEmpty || occupancy.text.trim().isEmpty)) {
      occupancy.text = amp == null
          ? '' : ChecklistReport.display(amp * 100 / capacity);
    }
  }

  void _syncAllRectifiers() {
    for (final rect in _config!.items('rectifiers')) {
      final capacity = rect['capacityA'];
      if (capacity is num && capacity > 0) {
        _syncRectifier(rect['id'] as String, capacity, onlyEmpty: true);
      }
    }
  }

  (String, String)? _collageReading(ChecklistCardSpec card, String photo) {
    final config = _config!;
    if (card.id == 'power' && photo == 'kwh' && config.pln.length == 1) {
      return ('kwh', config.pln.first['id'] as String);
    }
    if (config.panelIds.contains(card.id) && const {'pqs','current','voltage','frequency'}.contains(photo)) {
      return (photo, card.id);
    }
    if (config.groupOf(card) == 'gensets' && RegExp(r'^smu\d+$').hasMatch(photo)) {
      return ('smu', card.id);
    }
    return null;
  }

  /// Membaca foto lewat OCR. Mengembalikan true bila pengguna memilih "Ambil ulang".
  Future<bool> _readPhoto(String kind, String prefix, String path, {bool allowPinRetry = true}) async {
    try {
      var token = PinAuth.getToken(widget.siteId);
      if (token == null || token.isEmpty) {
        if (!await _reauthenticate() || !mounted) return false;
        token = PinAuth.getToken(widget.siteId);
      }
      final result = await ChecklistOcr.read(url: _url, siteName: widget.siteName,
          siteId: widget.siteId, token: token ?? '', kind: kind, path: path);
      if (!mounted) return false;
      final readings = <ChecklistFieldSpec, String>{};
      for (final f in _config!.fields.where((f) => f.id.startsWith('$prefix.'))) {
        final value = result.values[f.id.substring(prefix.length + 1)];
        if (value != null && !f.readOnly && f.options.isEmpty) readings[f] = value.toString();
      }
      if (readings.isEmpty) throw const ChecklistOcrError('Tidak ada angka yang cocok dengan kolom perangkat.');
      final action = await ChecklistOcr.review(context, readings, _values());
      if (!mounted || action == null) return false;
      if (action == OcrReviewAction.retake) return true;
      if (const {'rect', 'output', 'battery'}.contains(kind) && _selections['$prefix.status'] == 'OFF') return false;
      for (final e in readings.entries) {
        _controllers[e.key.id]!.text = e.value;
        _ocrValues[e.key.id] = e.value;
      }
      setState(() {});
      await _saveDraft();
      return false;
    } catch (e) {
      if (!mounted) return false;
      if (e is ChecklistOcrError && e.requiresPin && allowPinRetry) {
        if (await _reauthenticate() && mounted) {
          return await _readPhoto(kind, prefix, path, allowPinRetry: false);
        }
        if (!mounted) return false;
      }
      final msg = e is ChecklistOcrError ? e.message : 'Foto gagal diproses. Periksa koneksi dan coba lagi.';
      _message(msg, type: NoticeType.error);
      return false;
    }
  }

  Future<void> _temporaryPhoto(String kind, String id) async {
    if (_busy || !_ocrEnabled) return;
    setState(() => _working = true);
    try {
      var again = true;
      while (again && mounted) {
        again = false;
        File? temporary;
        try {
          final file = await ImagePicker().pickImage(source: ImageSource.camera);
          if (file == null) return;
          temporary = File(file.path);
          if (mounted) again = await _readPhoto(kind, id, file.path);
        } finally {
          try { if (temporary != null && await temporary.exists()) await temporary.delete(); } on FileSystemException {
            if (mounted) _message('Pembersihan foto sementara gagal.', type: NoticeType.warning);
          }
        }
      }
    } catch (_) {
      if (mounted) _message('Kamera OCR gagal dibuka. Periksa izin kamera.', type: NoticeType.error);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  List<Widget> _ocrButtons(ChecklistCardSpec card) {
    if (!_ocrEnabled) return [];
    final group = _config!.groupOf(card);
    final labels = <String,String>{
      if (group == 'ups') ...{'output':'OCR Output UPS', 'battery':'OCR Baterai UPS'},
      if (group == 'rectifiers') 'rect':'OCR Rectifier',
      if (_config!.panelIds.contains(card.id)) 'neutral':'OCR Tegangan R-N/S-N/T-N',
    };
    return [for (final e in labels.entries) ChecklistPhotoButton(label:e.value,
        hasPhoto:false, busy:_busy || card.isOff(_selections), onPressed:() => _temporaryPhoto(e.key, card.id))];
  }

  Future<void> _capture(ChecklistCardSpec card, String id) async {
    if (_busy) { return; }
    setState(() => _working = true);
    try {
      final photo = _config!.items('photos').firstWhere((p) => p['id'] == id);
      if (_photos!.has(id)) {
        final retake = await showPhotoPreview(context, title: photo['label'] as String, path: _photos!.paths[id]!);
        if (!retake || !mounted) { return; }
      }
      var again = true;
      while (again && mounted) {
        again = false;
        final previous = _photos!.paths[id];
        await _photos!.capture(id);
        final path = _photos!.paths[id];
        if (path != previous) { _reportSent = false; }
        final reading = _collageReading(card, id);
        if (mounted && _ocrEnabled && path != null && path != previous && reading != null) {
          again = await _readPhoto(reading.$1, reading.$2, path);
        }
      }
    } catch (e) { _message('Kamera gagal: $e', type: NoticeType.error); }
    finally { if (mounted) { setState(() => _working = false); } }
  }
  Future<void> _collage(Map<String, dynamic> c) async {
    if (_busy) { return; }
    setState(() => _working = true);
    try {
      final bytes = await _photos!.renderCollage(c);
      if (!mounted) { return; }
      // Foto hanya dihapus bila laporan sudah terkirim; sebelum itu foto wajib
      // masih dibutuhkan untuk Generate Laporan.
      final deleteAfter = _reportSent;
      final download = await showCollagePreview(context,
          title: c['name'] as String, bytes: bytes,
          note: deleteAfter ? 'Laporan sudah terkirim. Foto penyusun kolase ini akan dihapus dari aplikasi setelah diunduh.' : null);
      if (!download || !mounted) { return; }
      await _photos!.saveCollageBytes(bytes, c);
      if (!deleteAfter) { _message('${c['name']} disimpan ke galeri.', type: NoticeType.success); return; }
      try {
        await _photos!.removeMany(List<String>.from(c['photoIds'] as List));
        _message('${c['name']} disimpan ke galeri. Fotonya dihapus dari aplikasi.', type: NoticeType.success);
      } catch (e) { _message('${c['name']} disimpan ke galeri, tetapi foto gagal dihapus: $e', type: NoticeType.warning); }
    } catch (e) { _message(e.toString(), type: NoticeType.error); }
    finally { if (mounted) { setState(() => _working = false); } }
  }
  Future<void> _deletePhotos() async {
    if (_busy || !_reportSent) { return; }
    if (!await _confirm('Hapus semua foto?', 'Semua foto checklist dihapus dari aplikasi. Unduh kolase ke galeri dulu bila masih dibutuhkan. Isian angka tidak ikut dihapus.')) { return; }
    if (!mounted) { return; }
    setState(() => _working = true);
    try { await _photos!.clear(); _message('Semua foto dihapus dari aplikasi.', type: NoticeType.success); }
    catch (e) { _message('Foto gagal dihapus: $e', type: NoticeType.error); }
    finally { if (mounted) { setState(() => _working = false); } }
  }
  Future<void> _discardPending() async {
    if (_busy || !await _confirm('Hapus pending?', 'Batalkan laporan tersimpan ini? Jika koneksi sebelumnya terputus, periksa spreadsheet sebelum membuat laporan baru.')) { return; }
    if (!await _prefs!.remove(_pendingKey)) { _message('Pending gagal dihapus.', type: NoticeType.error); return; }
    if (mounted) { setState(() => _pending = null); }
    _message('Pending dihapus. Isian form tetap tersedia.', type: NoticeType.success);
  }
  Future<void> _reset() async {
    if (_busy || !await _confirm('Kosongkan form?', 'Semua isian dan pilihan petugas akan dikosongkan. Laporan pending tetap disimpan.')) { return; }
    if (!mounted) { return; }
    _calculating = true;
    for (final f in _config!.fields.where((f) => !f.readOnly && f.options.isEmpty)) { _controllers[f.id]!.clear(); }
    _ocrValues.clear();
    _selections.clear(); _staff = List<String?>.filled(_config!.staffCount, null);
    _calculating = false;
    await _photos!.clear();
    _reportSent = false;
    if (_pending == null) { _report = ''; }
    await _saveDraft();
    if (mounted) { setState(() {}); }
  }

  Widget _card(ChecklistCardSpec spec, {bool embedded = false}) => SiteChecklistCard(
    embedded: embedded, ocrValues: _ocrValues,
    autoCalculated: _config!.items('rectifiers').any((r) => r['id'] == spec.id && r['capacityA'] is num),
    key: ValueKey(spec.id), spec: spec, controllers: _controllers, selections: _selections,
    onSelect: (id, value) { _selections[id] = value; _changed(id); },
    photos: [for (final id in spec.photos) ChecklistPhotoButton(
      label: _config!.items('photos').firstWhere((p) => p['id'] == id)['label'] as String,
      requiredPhoto: _config!.items('photos').firstWhere((p) => p['id'] == id)['required'] == true,
      hasPhoto: _photos!.has(id), busy: _busy, onPressed: () => _capture(spec, id),
    ), ..._ocrButtons(spec)],
  );
  List<Widget> _groupCards(String tab) {
    final config = _config!;
    final groups = <String, List<ChecklistCardSpec>>{};
    for (final card in config.cardsFor(tab)) {
      groups.putIfAbsent(config.groupOf(card), () => []).add(card);
    }
    const titles = {'gensets':'Update Genset', 'tanks':'Update BBM',
      'rectifiers':'Update Rectifier', 'ups':'Update UPS', 'rooms':'Update Ruang Perangkat'};
    return groups.entries.map((entry) {
      if (!titles.containsKey(entry.key)) { return _card(entry.value.single); }
      final specs = entry.value;
      final fuel = entry.key == 'tanks' ? FuelSummary.fromReadings(config, _values()) : null;
      return SectionCard(title: titles[entry.key]!, child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < specs.length; i++) ...[
          if (i > 0) const Divider(height: 24),
          Text(specs[i].title.split(' — ').skip(1).join(' — '),
              style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          _card(specs[i], embedded: true),
        ],
        if (fuel != null) ...[
          const Divider(height: 24),
          Text('Total Solar: ${ChecklistReport.display(fuel.totalLiters)} L'),
          Text(fuel.backupText),
        ],
      ],
      ));
    }).toList();
  }
  Widget _navigation() {
    final config = _config!;
    final values = _values();
    final progress = <String>[];
    for (final tab in config.tabIds) {
      final fields = config.cardsFor(tab).expand((c) => c.rows.expand((r) => r)
          .where((f) => !c.isOff(values) || f.options.isNotEmpty))
          .where((f) => !f.readOnly).toList();
      final filled = fields.where((f) => values[f.id]?.trim().isNotEmpty ?? false).length;
      progress.add(fields.isNotEmpty && filled == fields.length ? '✓' : '$filled/${fields.length}');
    }
    progress.add(_pending != null ? 'Pending' : (_report.isNotEmpty ? 'Tersedia' : ''));
    return FloatingPillTabs(
        labels: [for (final id in config.tabIds) config.mode == 'floor' ? 'Lt. $id' : config.tabLabel(id), 'Report'],
        progress: progress, selectedIndex: _tab, onSelected: (i) => setState(() => _tab = i));
  }
  Widget _staffCard(List<String> names) {
    Widget field(int i) {
      final decoration = InputDecoration(
        labelText: 'Pelaksana ${i + 1}',
        border: const OutlineInputBorder(),
      );
      void save(String? name) {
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
          textInputAction: i + 1 < _staff.length ? TextInputAction.next : TextInputAction.done,
          maxLines: null,
          inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'[\r\n]+'), replacementString: ' ')],
          onChanged: save,
        );
      }
      return DropdownButtonFormField<String>(
        initialValue: _staff[i],
        decoration: decoration,
        isExpanded: true,
        isDense: false,
        itemHeight: null,
        items: [for (final name in names) DropdownMenuItem(value: name, child: Text(name, softWrap: true))],
        onChanged: _busy ? null : save,
      );
    }

    return SectionCard(
      title: 'Petugas Pelaksana',
      child: Column(
        // Reset membuat daftar baru. Selama mengetik, posisi kursor tetap terjaga.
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
    if (_openingWhatsApp || _report.isEmpty) {
      return;
    }
    final uri = Uri(
      scheme: 'whatsapp',
      host: 'send',
      query: 'text=${Uri.encodeComponent(_report)}',
    );
    const failure = 'WhatsApp tidak dapat dibuka. Gunakan tombol Salin untuk menyalin laporan.';
    setState(() => _openingWhatsApp = true);
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) {
        _message(failure, type: NoticeType.error);
      }
    } on Exception {
      _message(failure, type: NoticeType.error);
    } finally {
      if (mounted) {
        setState(() => _openingWhatsApp = false);
      }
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
      final imported = ChecklistTransfer.decode(config, utf8.decode(await file.readAsBytes()));
      if (!mounted) return;

      final existing = _values();
      final hasInput = config.fields.any((f) =>
      !f.readOnly && (existing[f.id]?.trim().isNotEmpty ?? false));
      if (hasInput || _staff.any((s) => s?.trim().isNotEmpty ?? false) || _pending != null ||
          config.items('photos').any((p) => _photos!.has(p['id'] as String))) {
        final confirmed = await _confirm('Ganti isian checklist?',
            'Isian pengukuran dan status akan diganti dengan isi file. '
                'Kolom yang tidak ada dalam file akan dikosongkan. Nama pelaksana dan foto tetap tersimpan.');
        if (!confirmed || !mounted) return;
      }

      // Terapkan kedua kolom BBM sekaligus agar listener tinggi tidak menimpa volume dari file.
      _debounce?.cancel();
      _calculating = true;
      try {
        _ocrValues.clear();
        _selections.clear();
        for (final f in config.fields.where((f) => !f.readOnly)) {
          final value = imported[f.id];
          if (f.options.isEmpty) {
            _controllers[f.id]!.text = value ?? '';
          } else if (value != null) {
            _selections[f.id] = value;
          }
        }
        _syncAllRectifiers();
      } finally {
        _calculating = false;
      }
      setState(() {
        if (_pending == null) _report = '';
      });
      _message('Draf berhasil diimpor. Periksa isian sebelum mengirim laporan.', type: NoticeType.success);
      await _saveDraft();
    } catch (e) {
      _message('Gagal mengimpor checklist. $e', type: NoticeType.error);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _exportChecklist() async {
    final config = _config;
    if (_busy || config == null || config.json['import'] != true) return;
    setState(() => _working = true);
    try {
      final errors = config.validateSubmission(_values(), _staff, _photos!.has).errors;
      if (errors.isNotEmpty && !await _confirm('Ekspor draf belum lengkap?',
          'Draf masih dapat dilanjutkan di perangkat lain. Lanjut ekspor?')) {
        return;
      }
      if (!mounted) return;
      final now = DateTime.now().toIso8601String().split('.').first.replaceAll(':', '-').replaceFirst('T', '_');
      final data = ChecklistTransfer.encode(config, _values());
      final id = config.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final file = await FilePicker.saveFile(
        dialogTitle: 'Ekspor checklist',
        fileName: 'Checklist_${id}_$now.json',
        mimeType: 'application/json',
        bytes: utf8.encode(data),
      );
      if (file != null) _message('Draf checklist berhasil diekspor.', type: NoticeType.success);
    } catch (e) {
      _message('Gagal mengekspor checklist. $e', type: NoticeType.error);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Widget _reportTab() {
    final config = _config!;
    final values = _values();
    final check = config.validateSubmission(values, _staff, _photos!.has);
    final fields = config.cards.expand((c) => c.rows.expand((r) => r)
        .where((f) => !c.isOff(values) || f.options.isNotEmpty)).where((f) => !f.readOnly).toList();
    final filled = fields.where((f) => values[f.id]?.trim().isNotEmpty ?? false).length;
    return ListView(padding: EdgeInsets.fromLTRB(12, 12, 12, 100 + MediaQuery.paddingOf(context).bottom), children: [
      Text('Terisi $filled/${fields.length} kolom', style: const TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8), LinearProgressIndicator(value: fields.isEmpty ? 0 : filled / fields.length),
      const SizedBox(height: 12),
      if (config.json['import'] == true) ...[
        Wrap(spacing: 8, runSpacing: 8, children: [
          FButton(variant: FButtonVariant.outline, mainAxisSize: MainAxisSize.min,
              onPress: _busy ? null : _importChecklist,
              prefix: const Icon(Icons.file_open, size: 18), child: const Text('Impor JSON')),
          FButton(variant: FButtonVariant.outline, mainAxisSize: MainAxisSize.min,
              onPress: _busy ? null : _exportChecklist,
              prefix: const Icon(Icons.save_alt, size: 18), child: const Text('Ekspor JSON')),
        ]),
        const SizedBox(height: 12),
      ],
      _staffCard(config.names),
      SectionCard(title: 'Kolase Foto', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in config.items('collages')) FButton(variant: FButtonVariant.outline,
              mainAxisSize: MainAxisSize.min, onPress: _busy ? null : () => _collage(c),
              prefix: const Icon(Icons.grid_view, size: 18), child: Text(c['name'] as String)),
        ]),
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerLeft, child: FButton(
            variant: FButtonVariant.outline, mainAxisSize: MainAxisSize.min,
            onPress: _busy || !_reportSent || !(_photos?.hasAny ?? false) ? null : _deletePhotos,
            prefix: const Icon(Icons.delete_outline, size: 18), child: const Text('Hapus Foto'))),
        if (!_reportSent) Padding(padding: const EdgeInsets.only(top: 6),
            child: Text('Hapus Foto aktif setelah laporan terkirim.',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600))),
      ])),
      if (_pending == null && check.errors.isNotEmpty)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.lock_outline, size: 16, color: Colors.orange.shade800),
          const SizedBox(width: 6),
          Expanded(child: Text('Generate terkunci. ${check.errors.first}',
              style: TextStyle(fontSize: 12.5, color: Colors.orange.shade900))),
        ])),
      // Langkah yang sedang berjalan memakai tombol utama; langkah lain tombol garis.
      FButton(
        variant: _pending == null ? FButtonVariant.primary : FButtonVariant.outline,
        onPress: _busy || _pending != null || check.errors.isNotEmpty ? null : _generate,
        prefix: const Icon(Icons.description_outlined, size: 18),
        child: const Text('Generate Laporan'),
      ),
      const SizedBox(height: 8),
      FButton(
        variant: _pending != null ? FButtonVariant.primary : FButtonVariant.outline,
        onPress: _busy || _pending == null ? null : () => _send(),
        prefix: const Icon(Icons.send, size: 18),
        child: Text(((_pending?['attempts'] as num?) ?? 0) > 0 ? 'Kirim ulang' : 'Kirim Laporan'),
      ),
      if (_pending != null) ...[
        const Padding(padding: EdgeInsets.only(top: 8),
            child: Text('Yang akan dikirim adalah laporan yang sudah di-generate.')),
        Align(alignment: Alignment.centerLeft, child: FButton(
            variant: FButtonVariant.ghost, mainAxisSize: MainAxisSize.min,
            onPress: _busy ? null : _discardPending, child: const Text('Hapus pending'))),
      ],
      if (_busy) const LinearProgressIndicator(),
      if (_report.isNotEmpty) SectionCard(title: 'Teks Laporan', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          FButton(variant: FButtonVariant.outline, mainAxisSize: MainAxisSize.min,
              onPress: () async { await Clipboard.setData(ClipboardData(text: _report)); _message('Teks laporan disalin.', type: NoticeType.success); },
              prefix: const Icon(Icons.copy, size: 18), child: const Text('Salin')),
          FButton(variant: FButtonVariant.outline, mainAxisSize: MainAxisSize.min,
              onPress: _openingWhatsApp ? null : _openWhatsApp,
              prefix: const Icon(Icons.share, size: 18), child: const Text('Bagikan ke WhatsApp')),
        ]), const SizedBox(height: 8), SelectableText(_report),
      ])),
    ]);
  }
  @override
  Widget build(BuildContext context) {
    final config = _config;
    return Scaffold(
      appBar: AppBar(title: Text(widget.siteName), actions: [
        if (config != null && !_loading) IconButton(tooltip: 'Kosongkan form', onPressed: _busy ? null : _reset, icon: const Icon(Icons.restart_alt)),
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error.isNotEmpty
          ? Center(child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error),
          const SizedBox(height: 12),
          FButton(
            mainAxisSize: MainAxisSize.min,
            onPress: () {
              setState(() => _loading = true);
              _load(sync: true);
            },
            child: const Text('Coba lagi & sinkronkan'),
          ),
        ]),
      ))
          : config == null
          ? const Center(child: Text('konfigurasi Belum Ada'))
          : Stack(children: [
        Column(children: [
          Expanded(child: _tab == config.tabIds.length ? _reportTab() : AbsorbPointer(
            absorbing: _busy,
            child: ListView(key: PageStorageKey(config.tabIds[_tab]),
                padding: EdgeInsets.fromLTRB(12, 12, 12, 100 + MediaQuery.paddingOf(context).bottom),
                children: _groupCards(config.tabIds[_tab])),
          )),
        ]),
        Positioned(left: 12, right: 12, bottom: 12,
            child: SafeArea(top: false, child: _navigation())),
      ]),
    );
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel(); _saveDraft();
    for (final controller in _controllers.values) { controller.dispose(); }
    super.dispose();
  }
}