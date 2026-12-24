"""Utilitas untuk membagi dataset mentah menjadi train / val / test (stratified + dedup MD5)."""

from __future__ import annotations

import argparse
import hashlib
import random
import shutil
from collections import defaultdict
from pathlib import Path

from src.config import (
    CLASS_NAMES,
    DATASET_DIR,
    SUPPORTED_IMAGE_EXTENSIONS,
    normalize_dataset_class,
)


def _file_md5(path: Path) -> str:
    digest = hashlib.md5()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            digest.update(chunk)
    return digest.hexdigest()


def collect_images(class_dir: Path) -> list[Path]:
    return sorted(
        p
        for p in class_dir.iterdir()
        if p.is_file() and p.suffix.lower() in SUPPORTED_IMAGE_EXTENSIONS
    )


def split_dataset(
    source_dir: Path,
    dest_dir: Path,
    train_ratio: float = 0.70,
    val_ratio: float = 0.15,
    seed: int = 42,
    clean: bool = False,
) -> None:
    if not source_dir.exists():
        raise FileNotFoundError(
            f"Folder sumber tidak ditemukan: {source_dir}. "
            "Buat subfolder 'Normal/' dan 'Non Normal/' (atau 'Non_Normal/') berisi foto terlebih dahulu."
        )

    if train_ratio + val_ratio >= 1.0:
        raise ValueError("Jumlah train_ratio + val_ratio harus < 1.0 agar test split tersedia.")

    if clean:
        for split in ("train", "val", "test"):
            split_path = dest_dir / split
            if split_path.exists():
                shutil.rmtree(split_path)

    grouped_images: dict[str, list[Path]] = defaultdict(list)
    seen_hashes: set[str] = set()
    skipped_duplicates = 0

    for entry in sorted(source_dir.iterdir()):
        if not entry.is_dir():
            continue

        canonical = normalize_dataset_class(entry.name)
        if canonical not in CLASS_NAMES:
            print(f"[SKIP] Folder '{entry.name}' bukan bagian dari {CLASS_NAMES}")
            continue

        for img_path in collect_images(entry):
            digest = _file_md5(img_path)
            if digest in seen_hashes:
                skipped_duplicates += 1
                continue
            seen_hashes.add(digest)
            grouped_images[canonical].append(img_path)

    if not grouped_images:
        raise ValueError(f"Tidak ada folder kelas yang valid ditemukan di {source_dir}")

    if skipped_duplicates:
        print(f"[INFO] Melewati {skipped_duplicates} file duplikat identik (MD5 sama).")

    rng = random.Random(seed)
    summary: dict[str, dict[str, int]] = {}

    for canonical, images in sorted(grouped_images.items()):
        if len(images) < 3:
            raise ValueError(
                f"Kelas '{canonical}' hanya punya {len(images)} gambar unik. "
                "Minimal 3 gambar unik per kelas diperlukan untuk split train/val/test."
            )

        rng.shuffle(images)
        n_total = len(images)
        n_train = max(1, int(n_total * train_ratio))
        n_val = max(1, int(n_total * val_ratio))
        if n_train + n_val >= n_total:
            n_val = 1
            n_train = n_total - 2

        splits = {
            "train": images[:n_train],
            "val": images[n_train : n_train + n_val],
            "test": images[n_train + n_val :],
        }

        summary[canonical] = {}
        for split_name, files in splits.items():
            out_dir = dest_dir / split_name / canonical
            out_dir.mkdir(parents=True, exist_ok=True)
            for idx, src_file in enumerate(files, start=1):
                dst_name = src_file.name
                dst_path = out_dir / dst_name
                if dst_path.exists():
                    dst_path = out_dir / f"{src_file.stem}_{idx}{src_file.suffix}"
                shutil.copy2(src_file, dst_path)
            summary[canonical][split_name] = len(files)

    print("\n=== Ringkasan Split Dataset (Binary: Normal vs Non_Normal) ===")
    for cls_name, counts in summary.items():
        total = sum(counts.values())
        print(
            f"- {cls_name:<14} | total={total:<4} "
            f"(train={counts['train']}, val={counts['val']}, test={counts['test']})"
        )


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Split dataset foto ruangan Normal vs Non_Normal SINI-GAN.")
    parser.add_argument("--source", type=Path, default=DATASET_DIR / "raw")
    parser.add_argument("--dest", type=Path, default=DATASET_DIR)
    parser.add_argument("--train-ratio", type=float, default=0.70)
    parser.add_argument("--val-ratio", type=float, default=0.15)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument(
        "--clean",
        action="store_true",
        help="Hapus folder train/val/test lama sebelum menyalin ulang.",
    )
    return parser.parse_args()


if __name__ == "__main__":
    args = parse_args()
    split_dataset(
        source_dir=args.source,
        dest_dir=args.dest,
        train_ratio=args.train_ratio,
        val_ratio=args.val_ratio,
        seed=args.seed,
        clean=args.clean,
    )
