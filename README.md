# Checklist ME PAMASUKA

Aplikasi Android (Flutter) untuk teknisi mengisi **checklist ME gedung** di banyak site (TTC),
menghasilkan teks laporan dan kolase foto, lalu mengirim datanya ke Google Sheet lewat
Google Apps Script.

## Fitur
- **Konfigurasi per site dari spreadsheet.** Daftar perangkat, kolom, dan aturan tiap site ada di
  tab `Config` (JSON `SITE_*`), jadi menambah site tidak perlu rilis APK baru.
- **PIN per site** diverifikasi di server, lalu perangkat memegang token. Setelah verifikasi
  pertama, PIN tetap bisa dipakai tanpa internet (hash lokal di penyimpanan aman).
- **Bekerja saat sinyal buruk.** Draf tersimpan otomatis, laporan yang belum terkirim disimpan
  dan bisa dikirim ulang dengan aman (ID laporan sama, server idempoten).
- **OCR foto meter** (dibaca di server dengan Gemini), dengan jendela konfirmasi sebelum diterapkan.
- **Kolase foto** dengan pratinjau, unduh ke galeri, dan hapus foto setelah laporan terkirim.
- **Ekspor/impor draf** dalam JSON untuk melanjutkan di perangkat lain.

## Aturan angka isian
Tanpa pemisah = bilangan bulat (`12345`). Satu titik atau satu koma = desimal
(`12.5` dan `12,5` sama-sama 12,5; `12.345` adalah 12,345). Tidak ada pemisah ribuan.

## Struktur proyek
```
lib/
  main.dart
  core/        jaringan, konfigurasi, penyimpanan rahasia, utilitas (tanpa tampilan)
  models/      katalog region dan konfigurasi site
  shared/      tema, dialog, notifikasi, dan komponen umum
  features/
    auth/      verifikasi PIN dan token perangkat
    home/      pilih region dan site
    checklist/ halaman checklist, laporan, foto, OCR, ekspor/impor
      widgets/ kartu, kolom input, pratinjau foto
test/          mengikuti susunan lib/
apps_script/   backend (Kode.gs, appsscript.json)
docs/          panduan server dan rilis
```

## Menjalankan
Prasyarat: Flutter SDK dan Android Studio.

```bash
cp .env.example .env     # Windows: copy .env.example .env, lalu isi SCRIPT_URL / SCRIPT_URL_DEV
flutter pub get
flutter run              # build debug memakai SCRIPT_URL_DEV
```
`.env` berisi URL server dan **tidak boleh** di-commit (sudah di `.gitignore`). Build debug membaca
`SCRIPT_URL_DEV`, build rilis membaca `SCRIPT_URL`.

## Uji dan analisis
```bash
flutter analyze
flutter test
```

## Rilis
Build APK rilis butuh keystore sendiri; panduan lengkap (membuat kunci, `key.properties`, build,
verifikasi tanda tangan, dan ganti laptop) ada di [docs/rilis.md](docs/rilis.md).

## Server
Backend Apps Script, struktur spreadsheet, kunci `Config`, dan cara menambah site ada di
[docs/server.md](docs/server.md). Kodenya ada di [apps_script/Kode.gs](apps_script/Kode.gs).

## Jangan pernah di-commit
`.env`, `android/key.properties`, `*.jks`/`*.keystore`, dan sandi apa pun.
