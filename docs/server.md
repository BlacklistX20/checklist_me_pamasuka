# Server: Google Sheets + Apps Script

## Gambaran
- Satu spreadsheet = satu lingkungan. **DEV** dan **PRODUKSI** masing-masing punya spreadsheet,
  skrip Apps Script, dan URL `/exec` sendiri (diisi di `.env` sebagai `SCRIPT_URL_DEV` dan
  `SCRIPT_URL`).
- Skrip terikat ke spreadsheet (Extensions → Apps Script).
- Kode ada di `apps_script/Kode.gs`, manifest di `apps_script/appsscript.json`. Repo ini hanya
  **salinan**: yang berjalan adalah versi yang ter-deploy. Setelah mengubah kode, tempel ke editor
  lalu deploy versi baru (lihat bagian Deploy).

## Tab di spreadsheet
| Tab | Isi |
|---|---|
| `Config` | Kolom Key, Value, Keterangan. Seluruh pengaturan ada di sini. |
| Tab region (mis. `Puma`, `Sulawesi`, `Kalimantan`) | Satu baris per laporan terkirim. Baris 1 adalah header kolom. |
| `Devices` | Token perangkat. Diisi dan dibersihkan otomatis; jangan diedit manual. |
| `Logs` | Catatan temuan per laporan (antara lain bacaan yang sama dengan laporan sebelumnya). |

## Tab `Config`
Key (kolom A) tidak boleh ganda: key ganda menyebabkan error "Key Config ganda" dan semua
permintaan gagal.

| Key | Isi |
|---|---|
| `REGION_CONFIG` | JSON katalog region dan site. |
| `PIN` | Data PIN per site. **Jangan diisi manual**; kelola lewat menu admin. |
| `SITE_<NAMA>` | JSON konfigurasi satu site (perangkat, kolom, batas). Salin contoh yang ada. |
| `TEKNISI_<NAMA>` | Daftar nama teknisi dipisah koma; dipakai bila `staff.names` di JSON site berisi nama key ini. |
| `REPORT_TEMPLATE` | Templat teks laporan. |
| `SERVER_PIN_CHECK` | `TRUE` = PIN diverifikasi di server dan hash PIN tidak dikirim ke aplikasi. |
| `REQUIRE_DEVICE_TOKEN` | `TRUE` = pengiriman laporan wajib memakai token perangkat. |
| `COOLDOWN_HOURS` | Jeda minimal antar laporan per site, dalam jam (bawaan 2). |

Untuk produksi, `SERVER_PIN_CHECK` dan `REQUIRE_DEVICE_TOKEN` sebaiknya `TRUE` karena endpoint `/exec`
bisa dipanggil siapa saja (`ANYONE_ANONYMOUS`); keamanannya bertumpu pada PIN dan token. Aktifkan
`REQUIRE_DEVICE_TOKEN` setelah semua perangkat teknisi memverifikasi PIN satu kali (tab `Devices`
terisi), karena perangkat tanpa token akan diminta verifikasi ulang saat online.

### Daftar teknisi lewat `TEKNISI_<NAMA>`
Di JSON site, isi `"names": "TEKNISI_<NAMA>"` (tanpa tanda `[ ]`). Server mengubah isinya menjadi
daftar sebelum dikirim ke aplikasi. Catatan:
- Nama dipisah koma, jadi nama yang mengandung koma (mis. dengan gelar) akan terpecah.
- Nilai yang tidak diawali `TEKNISI_` atau key yang salah ketik menghasilkan daftar kosong
  (aplikasi lalu meminta nama diisi manual).

## Script Properties
Project Settings → Script properties.

| Properti | Isi |
|---|---|
| `GEMINI_API_KEY_<ID site>` | Kunci API Gemini untuk OCR site itu, mis. `GEMINI_API_KEY_UPD-178`. |
| `cooldownReset:<ID site>` | Dibuat otomatis oleh menu "Reset cooldown per site...". |

Jangan menaruh kunci API di dalam kode atau di spreadsheet.

## Menu "Admin Checklist"
| Menu | Fungsi |
|---|---|
| Set / ganti PIN site... | Mengatur PIN 4 digit satu site. Mengganti PIN membuat token lama tidak berlaku. |
| Tambah Region dan Site PIN | Menambah region dan/atau site ke katalog dan menyiapkan PIN-nya (ikuti dialog). |
| Migrasikan ID site dan PIN | Migrasi format lama. Jangan dijalankan kecuali memang diperlukan. |
| Periksa header region | Mencocokkan header tab region dengan konfigurasi `SITE_*`. |
| Cabut semua token perangkat site... | Semua perangkat site itu harus verifikasi PIN lagi saat online. |
| Bersihkan tab Devices | Menghapus token yang dicabut atau tidak dipakai lebih dari 365 hari. |
| Reset cooldown per site... | Mengizinkan laporan baru sebelum jeda berakhir. |

## Aturan yang berlaku di server
- PIN tepat 4 digit. 5 kali salah mengunci site itu selama 5 menit untuk semua perangkat.
- Token perangkat berlaku 365 hari.
- OCR dibatasi 80 pembacaan per 3 jam per perangkat.
- Laporan baru untuk site yang sama ditolak sebelum jeda cooldown berakhir.
- ID laporan yang sudah tersimpan dijawab sukses (kirim ulang aman).
- Nama kolom harus **persis sama** dengan header tab region (contoh: `Trafo 02 Capacity`).
  Data tanpa kolom tidak disimpan dan dilaporkan di aplikasi sebagai "Kolom tidak cocok".

## Deploy
1. Buka Extensions → Apps Script, ganti seluruh isi `Kode.gs` dengan `apps_script/Kode.gs`, simpan.
2. Deploy → Manage deployments → ikon pensil → Version: **New version** → Deploy.
   URL `/exec` tetap sama. Tanpa langkah ini kode baru tidak aktif.
3. Manifest (`appsscript.json`): `executeAs: USER_DEPLOYING` dan `access: ANYONE_ANONYMOUS`.
4. Setelah ada izin baru (mis. akses eksternal untuk OCR), jalankan sekali dari editor lalu izinkan:
   ```js
   function authorizeExternalRequest() {
     UrlFetchApp.fetch("https://generativelanguage.googleapis.com/", {muteHttpExceptions: true});
   }
   ```
   Untuk produksi, ulangi hal yang sama di skrip produksi.

## Menambah site baru (ringkas)
1. Tambah baris `SITE_<NAMA>` di `Config` (salin site lain) dan sesuaikan `siteId`, `region`, dan
   perangkatnya.
2. Daftarkan site di katalog lewat "Tambah Region dan Site PIN", lalu atur PIN dengan
   "Set / ganti PIN site...".
3. Jalankan "Periksa header region" agar header tab region cocok dengan konfigurasi.
4. Isi `GEMINI_API_KEY_<ID site>` bila OCR dipakai.
5. Isi daftar teknisi (JSON site atau `TEKNISI_<NAMA>`).
6. Di aplikasi, tekan **Sync Config**.
