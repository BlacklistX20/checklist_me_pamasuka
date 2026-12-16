# Rilis APK

Build rilis memakai kunci tanda tangan milik sendiri. APK dibagikan langsung (tanpa Play Store),
jadi **kunci ini adalah identitas aplikasi**: pembaruan hanya terpasang di atas versi lama bila
ditandatangani kunci yang sama.

## 1. Versi
`pubspec.yaml`: `version: MAJOR.MINOR.PATCH+BUILD` (mis. `1.3.0+9`). Angka setelah `+` (versionCode)
harus naik di setiap APK yang dibagikan, dan tidak boleh dipakai ulang untuk isi APK yang berbeda.
Versi tampil di bagian bawah halaman utama aplikasi.

## 2. Membuat keystore rilis (sekali saja)
Simpan di **luar folder proyek**. Contoh di Windows (PowerShell), sesuaikan path `keytool`
(biasanya ada di folder `jbr\bin` Android Studio; `flutter doctor -v` menunjukkan lokasi Java):
```powershell
New-Item -ItemType Directory -Force "<FOLDER_KUNCI>"
& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkey -v `
  -keystore "<FOLDER_KUNCI>\checklist-pamasuka-release.jks" -storetype JKS `
  -keyalg RSA -keysize 2048 -validity 10000 -alias release
```
Pertanyaan: sandi keystore (min. 12 karakter, ulangi), lalu nama, unit, organisasi, kota, provinsi,
kode negara `ID`, jawab `yes`, dan **tekan Enter** pada "key password" agar sama dengan sandi
keystore. Peringatan "JKS proprietary format" boleh diabaikan.

Catat sidik jarinya:
```powershell
& "...\keytool.exe" -list -v -keystore "<FOLDER_KUNCI>\checklist-pamasuka-release.jks" -alias release
```
Salin baris `SHA256:`; dipakai untuk memastikan APK memakai kunci yang benar.

## 3. `android/key.properties` (tidak di-commit)
```
storePassword=<sandi>
keyPassword=<sandi yang sama>
keyAlias=release
storeFile=D:/Folder Kunci/checklist-pamasuka-release.jks
```
- Tulis `storeFile` dengan garis miring `/`. `\` dibaca sebagai karakter escape dan merusak path.
  Spasi di path tidak masalah. Penyunting Android Studio mungkin memberi peringatan soal `:`;
  menulis `D\:/...` (satu garis miring terbalik sebelum titik dua) menghilangkannya.
- Tidak boleh ada spasi di akhir baris.
- Build rilis **sengaja gagal** bila file ini tidak ada, agar APK tidak pernah ditandatangani
  dengan debug key.

## 4. Cadangan kunci (wajib)
- Simpan sandi, alias `release`, dan sidik jari di pengelola kata sandi.
- Buat dua salinan file `.jks` di tempat terpisah (mis. flashdisk dan penyimpanan cloud pribadi
  dengan verifikasi 2 langkah), lalu pastikan salinannya utuh:
  ```powershell
  Get-FileHash "<FOLDER_KUNCI>\checklist-pamasuka-release.jks" -Algorithm SHA256
  Get-FileHash "<SALINAN>\checklist-pamasuka-release.jks" -Algorithm SHA256
  ```
  Kedua `Hash` harus identik.
- Jangan kirim file atau sandinya lewat chat atau email, dan jangan commit ke git.

## 5. Build
```bash
flutter build apk --release
```
Hasilnya disalin ke `build/app/outputs/distribusi/Checklist_ME_PAMASUKA_v<versi>+<build>.apk`.

## 6. Verifikasi tanda tangan
`apksigner` ada di Android SDK (tidak masuk PATH):
```powershell
& "$env:LOCALAPPDATA\Android\Sdk\build-tools\<VERSI>\apksigner.bat" verify --print-certs "<file.apk>"
```
Baris `Signer #1 certificate SHA-256 digest` harus sama dengan sidik jari yang dicatat (abaikan
titik dua dan huruf besar/kecil), dan tidak boleh memuat `Android Debug`.

## 7. Memasang
APK bertanda tangan baru tidak bisa dipasang di atas aplikasi yang ditandatangani kunci lain
(mis. build debug): uninstall dulu (draf lokal hilang, PIN diverifikasi online lagi). Pembaruan
berikutnya dengan kunci yang sama terpasang sebagai update dan data tetap ada.

## 8. Ganti laptop atau instal ulang
| Yang dibutuhkan | Sumber |
|---|---|
| `checklist-pamasuka-release.jks` | cadangan (bagian 4) |
| Sandi dan alias `release` | pengelola kata sandi |
| Kode sumber | `git clone` |
| `.env` | cadangan terpisah (tidak ada di git); contoh isinya di `.env.example` |
| `android/key.properties` | dibuat ulang (bagian 3) dengan path baru |
| Flutter SDK, Android Studio, JDK | pasang ulang |

Setelah build, cocokkan sidik jari dengan catatan lama (bagian 6), lalu pasang di satu HP yang
sudah berisi versi sebelumnya untuk memastikan terpasang sebagai pembaruan. `debug.keystore`
dibuat otomatis per laptop dan tidak perlu dipindahkan.

**Bila kunci atau sandinya hilang** tanpa cadangan: aplikasi masih bisa dibangun dengan kunci baru,
tetapi semua HP harus uninstall lalu pasang ulang (draf lokal hilang dan PIN diverifikasi lagi).
Server tidak terpengaruh. **Bila bocor**: ganti kunci dengan konsekuensi yang sama.

## 9. Daftar periksa sebelum membagikan APK
- [ ] `version` di `pubspec.yaml` sudah naik.
- [ ] `flutter analyze` dan `flutter test` bersih.
- [ ] Uji di HP: masuk dengan PIN (online dan offline), kirim laporan, OCR, kolase foto.
- [ ] Skrip produksi sudah memakai kode terbaru (deploy versi baru) dan izin akses eksternal.
- [ ] `SERVER_PIN_CHECK` dan `REQUIRE_DEVICE_TOKEN` aktif di spreadsheet produksi (lihat `docs/server.md`).
- [ ] Tanda tangan APK diverifikasi (bagian 6).
