# SINI-GAN — Computer Vision Module (`cv_service`)

Modul klasifikasi kondisi ruangan biner (**`Normal`** vs **`Non_Normal`**) berbasis **MobileNetV3-Small** untuk proyek akhir SINI-GAN.

> **Prinsip Etis (Human-in-the-Loop):** Layanan ini bersifat *advisory triage* (alat bantu keputusan admin) untuk membedakan foto kondisi ruangan **`Normal`** (rapi) vs **`Non_Normal`** (tidak rapi / berubah), bukan sistem penentu sanksi otomatis. Threshold keyakinan: **`70%`** (prediksi `Non_Normal` atau confidence `< 70%` otomatis diarahkan ke `Needs Review`). Untuk ruangan bertarget selain `Normal`/`Standard` (misal `Discussion`/`Exam`), admin tetap memverifikasi secara manual.

---

## Struktur Folder

```text
cv_service/
├── notebooks/
│   └── train_mobilenetv3_tflite.ipynb  # Training Google Colab -> export TFLite (on-device Flutter)
├── app/
│   └── main.py                         # FastAPI microservice opsional (GET /health, POST /analyze, POST /predict)
├── src/
│   ├── config.py                       # Konstanta 2 kelas (Non_Normal, Normal), threshold 70%, & alias folder
│   ├── split_dataset.py                # Deduplikasi MD5 + split dataset -> train / val / test (70/15/15)
│   ├── model.py                        # Definisi PyTorch MobileNetV3 (Small / Large)
│   ├── train.py                        # Transfer learning 2 tahap + koreksi EXIF + auto-export ONNX
│   ├── evaluate.py                     # Laporan metrik (Accuracy, Precision, Recall, F1, Confusion Matrix)
│   └── inference.py                    # Engine inferensi ONNX Runtime (utama) + PyTorch (fallback)
├── dataset/                            # Foto dataset (di-ignore Git, lihat dataset/README.md)
├── weights/                            # Hasil model .tflite/.pth/.onnx & metadata (di-ignore Git)
├── runs/                               # Grafik training, confusion matrix, & JSON metrik (di-ignore Git)
├── Dockerfile                          # Image opsional berbasis Python 3.11 + ONNX Runtime
├── requirements.txt                    # Dependensi ringan server API inferensi (ONNX)
└── requirements-train.txt              # Dependensi training & evaluasi lokal (PyTorch)
```

---

## 1. Jalur Utama (Rekomendasi UAS): On-Device TFLite via Google Colab

Model **`MobileNetV3-Small`** diekspor ke **TFLite** agar dapat berjalan langsung di HP Android tanpa membebani server backend:

1. Siapkan foto di `cv_service/dataset/raw/` dalam 2 folder:
   - `dataset/raw/Normal/` (ruangan rapi)
   - `dataset/raw/Non Normal/` *(alias otomatis: `Non_Normal`, `Tidak Normal`, `Standard`, `Discussion`, `Exam`)*
2. Zip folder `raw/`:
   ```bash
   cd cv_service/dataset && zip -r dataset_raw.zip raw/
   ```
3. Upload [train_mobilenetv3_tflite.ipynb](notebooks/train_mobilenetv3_tflite.ipynb) ke **Google Colab** (disarankan GPU T4), klik **Runtime → Run all**, lalu upload `dataset_raw.zip` saat diminta di Cell 2.
   - Augmentasi `RandomFlip("horizontal")` aktif otomatis sehingga ruangan **pintu kiri** dan **pintu kanan** sama-sama dikenali.
   - Input model memakai `include_preprocessing=True`, sehingga di Flutter cukup kirim RGB `float32` ukuran `224x224` rentang **`[0, 255]`** (output langsung probabilitas Softmax `[P(Non_Normal), P(Normal)]`).
4. Ekstrak hasil **`sinigan_cv_assets.zip`**:
   - Ke `cv_service/weights/`: `sinigan_mobilenetv3_fp16.tflite`, `sinigan_mobilenetv3_fp32.tflite`, `labels.txt`, `model_meta.json`
   - Ke `cv_service/runs/`: `confusion_matrix_test.png`, `training_curves.png`, `test_predictions.png`, `eval_metrics_test.json`

### Hasil Baseline Saat Ini (Dataset Awal: 12 Foto TULT)
| Item | Nilai |
|---|---|
| Arsitektur | `MobileNetV3-Small` (ImageNet transfer learning) |
| Kelas | `0: Non_Normal`, `1: Normal` |
| Ukuran Model | **FP16: 1,89 MB** / FP32: 3,60 MB |
| Threshold Review | `0.70` (70%) |
| Uji Foto `Normal` | `Normal` **89,2%** → `Layout Matches` |
| Uji Foto `Non_Normal` | `Normal` **56,6%** (< 70%) → `Needs Review` |
| Akurasi Test (2 sampel) | `50%` (1/2) — baseline awal karena dataset train baru 8 foto |

> Catatan: Untuk meningkatkan generalisasi, cukup tambah variasi foto `Normal` dan `Non_Normal` lalu *Run All* ulang di Colab dan timpa file `.tflite` di `weights/` (dan `assets/models/` di Flutter).

---

## 2. Jalur Opsional: Microservice FastAPI + ONNX (`POST /analyze`)

Tersedia jika suatu saat ingin menjalankan inferensi di server terpisah. `SINIGAN_BE` (`src/cv/cv.service.ts`) memanggil:
```text
POST ${CV_SERVICE_URL}/analyze
Content-Type: application/json
Body: { "imageUrl": "https://...", "targetLayout": "Standard" }
```

### Setup Lokal (Python 3.10 – 3.12)
```bash
cd cv_service
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt        # khusus server inferensi ONNX
pip install -r requirements-train.txt  # tambahan untuk training PyTorch
```

### Training & Evaluasi Lokal (PyTorch → ONNX)
```bash
python3 -m src.split_dataset --source dataset/raw --dest dataset --clean
python3 -m src.train --backbone mobilenet_v3_small --warmup-epochs 5 --epochs 15 --batch-size 16
python3 -m src.evaluate --split test
python3 -m src.inference path/to/room_photo.jpg --target Normal
```

### Menjalankan API FastAPI
```bash
uvicorn app.main:app --host 0.0.0.0 --port 8001 --reload
```
Dokumentasi Swagger: `http://localhost:8001/docs`

```bash
# Contoh via Docker sejajar dengan network SINIGAN_BE
docker build -t sinigan-cv .
docker run -d --name sinigan-cv -p 8001:8001 --network sinigan-internal sinigan-cv
```
Set di `.env` `SINIGAN_BE`: `CV_SERVICE_URL=http://sinigan-cv:8001`
