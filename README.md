# Task Tracker

Aplikasi menu bar macOS (Swift 6, SwiftUI) untuk mengelola tugas editor dari Google Sheets content list: status, timer, deadline, link EP, folder output Google Drive, komentar draft, dan log ke Obsidian.

Repo ini hanya berisi aplikasinya. Akun Google, Sheet, folder, dan tugas diatur oleh tiap pengguna dan disimpan di Mac masing-masing.

## Fitur

- **Menu bar** dengan jumlah tugas aktif; titik `●` muncul selama timer tugas WIP berjalan. Panelnya mengelompokkan tugas jadi **Sedang berjalan**, **Belum mulai**, dan **Perlu dicek**, dengan satu tombol aksi per tugas. Aksi menunggu 4 detik dan bisa dibatalkan. Arahkan kursor ke tugas untuk link cepat, klik untuk detail. "Panel Utama" dan "Widget" membuka jendelanya; Pengaturan dan Keluar ada di ikon gerigi.
- **Timeline tugas** di panel utama dan widget: tiap tugas jadi clip dari tanggal due sampai upload, dengan hari ini sebagai playhead. Klik clip untuk membuka detailnya.
- **Panel utama** yang bisa diperkecil: satu tugas tampil lengkap, sisanya daftar ringkas. Plus **widget desktop** (jendela kecil, bisa digeser dari mana saja dan diset selalu di atas).
- **Deadline relatif**: `Telat 2 hari` (merah), `Hari ini`, `Besok`, atau tanggalnya. Jumlah yang telat dan jatuh tempo hari ini tampil di bagian atas.
- **Panduan setup** empat langkah muncul sampai akun Google, nama editor, dan Sheet siap.
- Semua tab tugas di satu Google Sheet dibaca otomatis, termasuk tab baru. Yang dibaca: tab tampil yang punya kolom Content Title, Editor, Status Visual, dan Content Progress. Bisa juga dipilih manual. Tugas difilter berdasarkan kolom **Editor** (isi nama kamu di Pengaturan → Umum).
- Kolom yang dikenali dari header: `Content Title`, `Link EP` (hyperlink), `VG`, `Shoot`, `Editor`, `Status Visual`, `CONTENT PROGRESS`, `DUE Date`, `UPLOAD Date`, `Platform`, `Format`.
- Fase: **Revisi Video**, **WIP Video**, **WIP Static**, **Revisi Static**, **Static Approved**, **Belum mulai**, **Belum shoot** (VG terisi nama tapi Shoot belum Done), **Approved** (`Visual Approved`, atau progress `OUTPUT DONE` / `UPLOADED` / `APPROVED`).
- Tombol **Start** memanjang di bawah judul. Timer tidak berjalan per detik: app hanya menyimpan jam mulai, lalu jam selesai saat tugas terdeteksi Approved (atau "Tandai selesai (lokal)" dari menu **⋯** / klik kanan). Tampilan waktunya diperbarui tiap menit.
- Perubahan yang ditulis ke Sheet hanya kolom Status Visual: **Start** mengisi status kosong jadi **WIP Video**, dan tombol **Pindah ke Revisi Video** (di menu bar: **Revisi**) mengubah WIP jadi Revisi. Status yang sudah terisi tidak ditimpa oleh Start. Baris tugas dicari ulang sebelum menulis, jadi aman kalau urutan baris berubah.
- Konten dengan **Format** berisi `Motion` lewat tahap gambar dulu: **Start Static** (WIP Static) → **Revisi Static** → menunggu AD mengubahnya jadi **Static Approved** → **Start Video** (WIP Video). App tidak pernah menulis status Approved.
- Saat Revisi Video: **Draft N** dengan tombol **+** (hitungan lokal, tidak ditulis ke Sheet).
- **Ikon Google Drive** di samping timer: abu-abu dengan **+** kalau belum ada folder output (klik → tempel link atau buat folder otomatis), berwarna kalau sudah ada (klik → buka folder). Saat Start, folder dibuat otomatis kalau folder induk untuk Sheet itu sudah diatur. Folder dengan nama sama dipakai ulang, tidak diduplikasi. App mengingat ID foldernya, jadi folder yang dipindah di Drive tetap terbuka dari tugas yang sama.
- **Komentar Drive per draft**: membaca komentar semua file di folder output (dan satu level subfolder). Nomor draft diambil dari nama file (`Draft 2`, `v3`, `REV-4`, `D5`), lengkap dengan nama pengomentar dan waktunya.
- **Log Obsidian**: tugas yang selesai ditambahkan ke tabel `| Nama Tugas | Waktu Pengerjaan | Link | Editorial Plan |` di file log yang diatur di Pengaturan → Umum. Kosongkan kalau tidak dipakai. Tiap tugas hanya dicatat sekali.
- Judul tugas bisa dipilih dan disalin (atau menu **⋯** → Salin judul).

## Setup Google (sekali per Mac)

1. Di [Google Cloud Console](https://console.cloud.google.com/), aktifkan **Google Sheets API** dan **Google Drive API**.
2. Buat **OAuth client ID** dengan tipe **Desktop app**, lalu unduh JSON-nya.
3. Buka Task Tracker → Pengaturan → Akun → **Impor OAuth JSON…** → **Hubungkan**. Login di browser.
4. Hapus file JSON yang tadi diunduh. Isinya sudah tersimpan di macOS Keychain.

Pengaturan → Umum: isi nama kamu persis seperti di kolom Editor.

Pengaturan → Sheet & Output: tempel link Google Sheet → **Lanjut** → **Simpan**. Link folder Drive induk untuk output opsional dan bisa diisi nanti.

## Build dan install

Cukup Command Line Tools (`xcode-select --install`), tidak perlu Xcode penuh.

```sh
./Checks/run.sh          # smoke checks
./build.sh               # → build/Task Tracker.app
./build.sh --install     # build + salin ke /Applications + buka
```

## Data dan rahasia

| Apa | Di mana |
|---|---|
| OAuth client + refresh token | macOS Keychain, service `local.tasktracker.google` |
| Pengaturan (sheet, tab, folder, path log) | `~/Library/Application Support/Task Tracker/config.json` |
| Status lokal tugas (mulai/selesai, draft, link output) | `~/Library/Application Support/Task Tracker/tasks.json` |

App ini tidak memakai file `.env`, dan tidak ada rahasia di folder proyek.

## Keamanan Git (wajib setelah clone)

```sh
./scripts/setup-git-safety.sh
```

Script ini:
- menulis aturan ignore (`.env`, JSON OAuth/credential, key, hasil build, `.DS_Store`) ke `.git/info/exclude`. Fungsinya sama dengan `.gitignore`, tapi hanya ada di Mac itu dan tidak pernah ikut ter-push;
- memasang hook `pre-commit` yang menolak commit `.env`, file credential/OAuth JSON, key, `.gitignore`, atau teks yang mirip client secret / refresh token.

## Struktur

```
Sources/TaskTrackerCore/   logika: parsing Sheet, OAuth, API Sheets/Drive, log Obsidian, Keychain
Sources/TaskTracker/       UI SwiftUI: menu bar, panel utama, widget, pengaturan
Sources/TaskTrackerChecks/ smoke checks
Resources/                 ikon app, ikon menu bar, dan versi app (2.5.0, build 15)
```

## Batasan

- Jumlah draft dan waktu pengerjaan disimpan lokal, tidak ditulis ke Sheet.
- Waktu selesai untuk approval dari luar app tercatat saat refresh berikutnya, jadi bisa terlambat sampai satu interval refresh (default 5 menit).
- Komentar Drive hanya berupa isi + waktu dibuat. Timestamp posisi di video tidak disediakan Drive API, kecuali ditulis di isi komentar.
- Folder output diatur per Sheet, bukan per tab/batch.
