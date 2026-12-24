# SINI-GAN CV Dataset Directory (Binary: Normal vs Non_Normal)

Folder ini di-ignore oleh Git (kecuali `README.md`) agar file foto mentah tidak membebani repositori Flutter.

## Cara Menyiapkan Dataset

1. Kumpulkan foto kondisi ruangan (fokus susunan meja-kursi, hindari wajah orang sesuai NFR-06 Privasi).
2. Kelompokkan foto ke dalam **2 folder** di dalam `dataset/raw/`:

```text
dataset/
└── raw/
    ├── Normal/       # Ruangan rapi (meja-kursi berbaris normal)
    └── Non Normal/   # Ruangan tidak rapi / berubah (alias: Non_Normal, Tidak Normal)
```

3. Jalankan script pembagi dataset (otomatis melewati duplikat MD5 + split 70% train / 15% val / 15% test secara stratified):

```bash
python3 -m src.split_dataset --source dataset/raw --dest dataset --clean
```

Hasil akhirnya:
```text
dataset/
├── train/{Non_Normal,Normal}/
├── val/{Non_Normal,Normal}/
└── test/{Non_Normal,Normal}/
```
