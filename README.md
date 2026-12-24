# SINI-GAN

> **Aplikasi Manajemen Peminjaman Ruangan Kampus Berbasis Mobile dengan Computer Vision**  
> Proyek Akhir Mata Kuliah Pemrograman Perangkat Bergerak (PPB)  
> Program Studi S1 Rekayasa Perangkat Lunak, Fakultas Informatika, Telkom University  
> **Repository Backend:** [github.com/RukoPermata/SINIGAN_BE](https://github.com/RukoPermata/SINIGAN_BE)

---

## 1. Deskripsi Project

SINI-GAN (Sistem Informasi Peminjaman Ruangan Kampus) merupakan aplikasi mobile berbasis Flutter yang dirancang untuk mengintegrasikan proses peminjaman fasilitas ruangan di lingkungan kampus secara transparan dan terstruktur.

Aplikasi ini melayani dua peran utama:
1. **Mahasiswa:** Menelusuri katalog ruangan kampus, memeriksa jadwal ketersediaan jam kosong, mengajukan permohonan peminjaman, memantau status persetujuan, serta mendokumentasikan kondisi ruangan sesaat sebelum dan sesudah kegiatan melalui foto.
2. **Admin / Pengelola Ruangan:** Memantau ringkasan operasional melalui dasbor, mengelola data ruangan dan jadwal perkuliahan reguler, memblokir tanggal tertentu untuk pemeliharaan gedung, memproses persetujuan atau penolakan pengajuan dengan alasan tertulis, serta meninjau dokumentasi foto kondisi ruangan dengan bantuan analisis Computer Vision (CV).

Fitur Computer Vision pada SINI-GAN berfungsi sebagai instrumen pendukung keputusan (*advisory triage* dengan pendekatan *human-in-the-loop*) menggunakan klasifikasi biner **`Normal`** (rapi) vs **`Non_Normal`** (tidak rapi / berubah) berbasis **MobileNetV3-Small** (threshold keyakinan `70%`). Sistem tidak mengambil keputusan sanksi atau denda secara otomatis.

---

## 2. Fitur Utama Aplikasi

### A. Fitur Mahasiswa (Student Experience)
* **Katalog dan Pencarian Ruangan:** Pencarian nama ruangan secara langsung, filter lantai dan kapasitas, serta indikator status ketersediaan.
* **Detail Ruangan dan Lokasi:** Informasi kapasitas maksimal, daftar fasilitas penunjang, koordinat lokasi (`latitude` / `longitude`), dan pratinjau lokasi ruangan.
* **Kalender dan Pengecekan Slot Waktu:** Tampilan pita tanggal mingguan dan slot jam harian yang membedakan jadwal perkuliahan terpakai dan jam kosong yang dapat dipinjam.
* **Formulir Pengajuan Peminjaman:** Pemilihan tanggal kegiatan, jam mulai dan jam selesai, serta deskripsi tujuan dengan validasi waktu dan pengecekan bentrok.
* **Riwayat Peminjaman:** Pelacakan status permohonan (`Pending`, `Approved`, `Rejected`) beserta alasan penolakan apabila ditolak.
* **Dokumentasi Foto Before dan After:** Pengambilan foto ruangan sebelum digunakan (*before*) dan sesudah kegiatan (*after*) sebagai bukti serah terima.
* **Profil Pengguna:** Tampilan data identitas mahasiswa, preferensi notifikasi, dan tombol keluar akun (*logout*).

### B. Fitur Pengelola Ruangan (Admin Experience)
* **Dasbor Operasional:** Pemantauan metrik permohonan masuk, peminjaman hari ini, dan total ruangan terdaftar.
* **Manajemen Data Ruangan:** Daftar ruangan, switch status aktif/nonaktif, dan form tambah/edit ruangan (termasuk `targetLayout` dan koordinat lokasi).
* **Manajemen Jadwal dan Pemblokiran Tanggal:** Pengelolaan jadwal perkuliahan reguler mingguan dan periode *blackout* untuk pemeliharaan atau agenda institusi.
* **Antrean Pengajuan dan Keputusan:** Pemeriksaan rincian pemohon dengan aksi *Approve* atau *Reject* yang mewajibkan alasan penolakan.
* **Tinjauan Kondisi Ruangan (Computer Vision Triage):** Antrean inspeksi foto *before* dan *after* secara berdampingan, disertai lencana prediksi model **MobileNetV3-Small** (`Normal` / `Non_Normal`) dan *confidence score* untuk verifikasi manual admin.

### C. Pemetaan 9 Persyaratan Fitur Wajib Perkuliahan
| No | Kategori Fitur Wajib Pedoman | Implementasi pada SINI-GAN | Status |
|:--:|---|---|:---:|
| 1 | **Navigation dan Routing** | Multi-page app berbasis peran (`AppNavigation`, `GetMaterialApp`, `GetPage`). | ✅ Selesai |
| 2 | **Database** | Server-based database **PostgreSQL 17** (bukan BaaS) dengan Drizzle ORM pada `SINIGAN_BE`. | ✅ BE Selesai |
| 3 | **API Integration** | REST API JSON (`/api/v1`) berbasis **NestJS 11 + Bun + Fastify** dengan autentikasi JWT & Swagger UI (`/api/v1/docs`). | ✅ Selesai di `main` |
| 4 | **File Storage** | Object storage S3/MinIO (`POST /uploads`) di backend serta persistensi lokal `SharedPreferences` & rencana pemilihan gambar galeri di mobile. | 🔄 BE Selesai / Mobile In Progress |
| 5 | **Camera** | Pengambilan foto kondisi ruangan (*before/after*) langsung dari kamera perangkat. | ⏳ Target UAS |
| 6 | **State Management** | Pemisahan UI dan data menggunakan **GetX** (`GetxController`, `GetBuilder`). | ✅ Selesai |
| 7 | **Error Handling** | *Empty state*, validasi input form, `errorBuilder` gambar, fallback locale tanggal, dan penanganan status error HTTP. | ✅ Selesai |
| 8 | **Google Maps** | Field koordinat (`latitude` / `longitude`) sudah tersedia di BE & model `Room`; integrasi peta SDK di mobile sedang disiapkan. | 🔄 BE & Model Selesai |
| 9 | **Notification** | Tabel & endpoint in-app notification (`GET /notifications`, mark read) sudah aktif di BE; UI/notifikasi mobile sedang disiapkan. | 🔄 BE & Model Selesai |

---

## 3. Dependensi / Library Pihak Ketiga (Mobile)

Sesuai ketentuan Bagian C.1 Pedoman Project Akhir PPB, berikut *package* utama pada `pubspec.yaml`:
* **`get` (`^4.7.3`)**: State management (`GetxController`, `GetBuilder`), dependency injection, navigasi (`GetMaterialApp`, `GetPage`), dan HTTP client (`GetConnect` pada `main`).
* **`shared_preferences` (`^2.5.6`)**: Penyimpanan lokal ringan (cache/preferensi/sesi).
* **`intl` (`^0.20.3`)**: Pemformatan tanggal dan waktu lokal.
* **`flutter_svg` (`^2.3.2`)**: Rendering aset logo berbasis vektor SVG.
* **`cupertino_icons` (`^1.0.8`)**: Ikon tambahan bergaya iOS.
* **`flutter_launcher_icons` (`^0.14.4`, dev)**: Generator ikon aplikasi lintas platform.

---

## 4. Panduan Menjalankan Aplikasi

### A. Prasyarat Sistem
* Flutter SDK versi 3.19.0 atau lebih baru & Dart SDK versi 3.3.0 atau lebih baru
* Android Studio atau VS Code dengan ekstensi Flutter dan Dart
* Perangkat fisik Android (Android 8.0+) dengan USB Debugging aktif

### B. Langkah Menjalankan Mobile App
```bash
git clone https://github.com/RukoPermata/SINIGAN_SE4803.git
cd SINIGAN_SE4803
flutter pub get
flutter analyze
flutter test
flutter run
```

*(Opsional)* Untuk mengarahkan aplikasi ke server backend lokal atau custom:
```bash
flutter run --dart-define=API_BASE_URL=http://<ip-lokal>:3000/api/v1
```
Default URL backend produksi: `https://sinigan-be.uwuu.dev/api/v1` (Swagger: `https://sinigan-be.uwuu.dev/api/v1/docs`).

### C. Modul Computer Vision (`cv_service/`)
Dokumentasi lengkap training model **MobileNetV3-Small (`Normal` vs `Non_Normal`)**, ekspor **TFLite (1,89 MB)** untuk inferensi *on-device* via Google Colab, serta opsi server **FastAPI + ONNX** tersedia di [cv_service/README.md](cv_service/README.md).

---

## 5. Arsitektur Sistem dan Teknologi

```text
+----------------------------------------------------------+
|               Flutter Mobile Application                 |
|  (Presentation Layer + On-Device TFLite CV Inference)    |
+----------------------------+-----------------------------+
                             | HTTPS / REST API (JSON + JWT)
                             v
+----------------------------------------------------------+
|        Backend API Service — SINIGAN_BE (Separate)       |
|         NestJS 11 + Bun + Fastify + Swagger UI           |
+-----------+------------------------------+---------------+
            |                              |
            v                              v
+-------------------------+   +----------------------------+
|  PostgreSQL 17 + Valkey |   |   S3 / MinIO Object Store  |
| (Users, Rooms, Bookings,|   |  (Foto Before & After)     |
|  Schedules, Blackouts,  |   |                            |
|  Notifications)         |   |                            |
+-------------------------+   +----------------------------+
```

Prinsip *Clean Architecture* pada sisi Flutter:
* **Presentation Layer (`lib/features/`, `lib/core/widgets/`):** Screens, UI interaksi, dan *reusable widgets*.
* **Domain Layer (`lib/models/`):** Entitas data (`Room`, `Booking`, `RegularSchedule`, `BlackoutPeriod`, serta `UserProfile` & `AppNotification` pada `main`).
* **Data Layer (`lib/data/`):** Pengelolaan state reaktif (`GetxController`), persistensi lokal, dan integrasi REST API ke `SINIGAN_BE`.

---

## 6. Tim Pengembang

Proyek ini dikembangkan oleh lima mahasiswa Program Studi S1 Rekayasa Perangkat Lunak, Fakultas Informatika, Telkom University:

| No | Nama Lengkap | NIM | Peran Utama | Tanggung Jawab Utama |
|:--:|---|:---:|---|---|
| 1 | **Kaisar Rayfa Al Baihaqqi** | 103022400110 | Product Manager & Computer Vision Lead | Arsitektur sistem, model data, dokumentasi PRD/README, modul inspeksi kondisi ruangan, dan model CV MobileNetV3 (`Normal` vs `Non_Normal`). |
| 2 | **Fauzan Zulfa Muhammad** | 103022400032 | Flutter Developer (Student Flow) | Katalog ruangan, filter ketersediaan, detail ruangan, formulir peminjaman, riwayat peminjaman, dan GetX. |
| 3 | **Fityah Bayoediansyah Harahap** | 103022400085 | Flutter Developer & Backend Lead | Manajemen ruangan dan jadwal/blackout di Flutter; backend `SINIGAN_BE` (NestJS, Bun, PostgreSQL, Valkey, S3/MinIO). |
| 4 | **Rayazka Aris Fadhillah Nugraha** | 103022400096 | Flutter Developer (Admin Requests Flow) | Dasbor metrik admin, antrean permohonan masuk, dan layar persetujuan/penolakan dengan alasan wajib. |
| 5 | **Farrel Irham Adzkaar Susanto** | 103022400105 | UI/UX Designer & Frontend | Layar autentikasi (login & register), beranda mahasiswa, profil mahasiswa, dan dukungan integrasi UI. |

---

*Disusun untuk memenuhi evaluasi Project Akhir Mata Kuliah Pemrograman Perangkat Bergerak (PPB) Semester Ganjil 2026/2027.*
