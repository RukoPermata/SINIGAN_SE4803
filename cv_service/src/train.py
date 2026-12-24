"""Script training transfer learning MobileNetV3 + export ONNX untuk SINI-GAN."""

from __future__ import annotations

import argparse
import json
from collections import Counter
from pathlib import Path

from PIL import Image, ImageOps
import torch
import torch.nn as nn
from torch.utils.data import DataLoader
from torchvision import datasets, transforms
from tqdm import tqdm

from src.config import (
    CLASS_NAMES,
    DATASET_DIR,
    DEFAULT_BACKBONE,
    DEFAULT_ONNX_PATH,
    DEFAULT_PTH_PATH,
    IMAGE_SIZE,
    IMAGENET_MEAN,
    IMAGENET_STD,
    RUNS_DIR,
    WEIGHTS_DIR,
)
from src.model import build_mobilenet_v3, set_backbone_trainable


def load_rgb_exif(path: str) -> Image.Image:
    """Muat gambar dengan koreksi orientasi EXIF agar konsisten dengan inference.py."""
    with Image.open(path) as img:
        return ImageOps.exif_transpose(img).convert("RGB")


def get_transforms() -> tuple[transforms.Compose, transforms.Compose]:
    train_tf = transforms.Compose(
        [
            transforms.RandomResizedCrop(IMAGE_SIZE, scale=(0.8, 1.0)),
            transforms.RandomHorizontalFlip(p=0.5),
            transforms.RandomRotation(degrees=8),
            transforms.ColorJitter(brightness=0.2, contrast=0.2, saturation=0.15),
            transforms.ToTensor(),
            transforms.Normalize(mean=IMAGENET_MEAN, std=IMAGENET_STD),
        ]
    )
    eval_tf = transforms.Compose(
        [
            transforms.Resize(int(IMAGE_SIZE * 256 / 224)),
            transforms.CenterCrop(IMAGE_SIZE),
            transforms.ToTensor(),
            transforms.Normalize(mean=IMAGENET_MEAN, std=IMAGENET_STD),
        ]
    )
    return train_tf, eval_tf


def compute_class_weights(dataset: datasets.ImageFolder, device: torch.device) -> torch.Tensor:
    counts = Counter(dataset.targets)
    total = sum(counts.values())
    num_classes = len(dataset.classes)
    weights = [total / (num_classes * max(counts[i], 1)) for i in range(num_classes)]
    return torch.tensor(weights, dtype=torch.float32, device=device)


def run_epoch(
    model: nn.Module,
    loader: DataLoader,
    criterion: nn.Module,
    device: torch.device,
    optimizer: torch.optim.Optimizer | None = None,
) -> tuple[float, float]:
    is_train = optimizer is not None
    model.train(is_train)

    running_loss = 0.0
    correct = 0
    total = 0

    context = torch.enable_grad() if is_train else torch.no_grad()
    with context:
        for images, labels in tqdm(loader, leave=False, desc="train" if is_train else "val  "):
            images = images.to(device)
            labels = labels.to(device)

            if is_train:
                optimizer.zero_grad()

            logits = model(images)
            loss = criterion(logits, labels)

            if is_train:
                loss.backward()
                optimizer.step()

            batch_size = labels.size(0)
            running_loss += loss.item() * batch_size
            preds = logits.argmax(dim=1)
            correct += (preds == labels).sum().item()
            total += batch_size

    return running_loss / max(total, 1), correct / max(total, 1)


def export_to_onnx(
    model: nn.Module,
    onnx_path: Path,
    class_names: list[str],
    backbone: str,
) -> None:
    model_cpu = model.to("cpu").eval()
    dummy_input = torch.randn(1, 3, IMAGE_SIZE, IMAGE_SIZE)

    onnx_path.parent.mkdir(parents=True, exist_ok=True)
    torch.onnx.export(
        model_cpu,
        dummy_input,
        str(onnx_path),
        input_names=["image"],
        output_names=["logits"],
        dynamic_axes={"image": {0: "batch_size"}, "logits": {0: "batch_size"}},
        opset_version=17,
    )

    meta_path = onnx_path.with_suffix(".meta.json")
    meta_path.write_text(
        json.dumps(
            {
                "backbone": backbone,
                "class_names": class_names,
                "image_size": IMAGE_SIZE,
                "mean": list(IMAGENET_MEAN),
                "std": list(IMAGENET_STD),
            },
            indent=2,
        ),
        encoding="utf-8",
    )
    print(f"[EXPORT] Model ONNX disimpan ke: {onnx_path}")
    print(f"[EXPORT] Metadata ONNX disimpan ke: {meta_path}")


def train(args: argparse.Namespace) -> None:
    device = torch.device("cuda" if torch.cuda.is_available() and not args.cpu else "cpu")
    print(f"[INFO] Device: {device} | Backbone: {args.backbone}")

    train_dir = args.dataset_dir / "train"
    val_dir = args.dataset_dir / "val"
    if not train_dir.exists() or not val_dir.exists():
        raise FileNotFoundError(
            f"Folder train/val tidak ditemukan di {args.dataset_dir}. "
            "Jalankan 'python -m src.split_dataset' terlebih dahulu."
        )

    train_tf, eval_tf = get_transforms()
    train_ds = datasets.ImageFolder(train_dir, transform=train_tf, loader=load_rgb_exif)
    val_ds = datasets.ImageFolder(val_dir, transform=eval_tf, loader=load_rgb_exif)

    print(f"[INFO] Classes: {train_ds.classes} (train={len(train_ds)}, val={len(val_ds)})")
    if tuple(train_ds.classes) != CLASS_NAMES:
        print(f"[WARN] Urutan kelas dataset {train_ds.classes} berbeda dari default {CLASS_NAMES}")
    if len(train_ds) < 30:
        print(
            f"[WARN] Dataset training sangat kecil ({len(train_ds)} gambar). "
            "Hasil evaluasi hanya cocok sebagai proof-of-concept / baseline awal; "
            "tambah variasi foto untuk akurasi stabil di ruangan baru."
        )

    train_loader = DataLoader(
        train_ds,
        batch_size=args.batch_size,
        shuffle=True,
        num_workers=args.num_workers,
        pin_memory=(device.type == "cuda"),
    )
    val_loader = DataLoader(
        val_ds,
        batch_size=args.batch_size,
        shuffle=False,
        num_workers=args.num_workers,
        pin_memory=(device.type == "cuda"),
    )

    model = build_mobilenet_v3(
        num_classes=len(train_ds.classes),
        backbone=args.backbone,
        pretrained=True,
    ).to(device)

    class_weights = compute_class_weights(train_ds, device)
    criterion = nn.CrossEntropyLoss(weight=class_weights)

    WEIGHTS_DIR.mkdir(parents=True, exist_ok=True)
    RUNS_DIR.mkdir(parents=True, exist_ok=True)

    history: list[dict[str, float | int | str]] = []
    best_val_acc = -1.0

    # Stage 1: Warmup classifier head (backbone dibekukan)
    if args.warmup_epochs > 0:
        print(f"\n--- Stage 1: Warmup Head ({args.warmup_epochs} epochs) ---")
        set_backbone_trainable(model, trainable=False)
        optimizer = torch.optim.AdamW(
            filter(lambda p: p.requires_grad, model.parameters()),
            lr=args.lr,
            weight_decay=1e-4,
        )
        for epoch in range(1, args.warmup_epochs + 1):
            tr_loss, tr_acc = run_epoch(model, train_loader, criterion, device, optimizer)
            va_loss, va_acc = run_epoch(model, val_loader, criterion, device)
            print(
                f"Warmup [{epoch}/{args.warmup_epochs}] "
                f"train_loss={tr_loss:.4f} train_acc={tr_acc:.4f} | "
                f"val_loss={va_loss:.4f} val_acc={va_acc:.4f}"
            )
            history.append(
                {
                    "stage": "warmup",
                    "epoch": epoch,
                    "train_loss": tr_loss,
                    "train_acc": tr_acc,
                    "val_loss": va_loss,
                    "val_acc": va_acc,
                }
            )
            if va_acc > best_val_acc:
                best_val_acc = va_acc
                _save_checkpoint(model, args.output_pth, train_ds.classes, args.backbone, va_acc)

    # Stage 2: Fine-tuning seluruh network dengan LR lebih kecil
    if args.epochs > 0:
        print(f"\n--- Stage 2: Fine-Tuning ({args.epochs} epochs) ---")
        set_backbone_trainable(model, trainable=True)
        optimizer = torch.optim.AdamW(
            model.parameters(),
            lr=args.lr * 0.1,
            weight_decay=1e-4,
        )
        scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=args.epochs)
        for epoch in range(1, args.epochs + 1):
            tr_loss, tr_acc = run_epoch(model, train_loader, criterion, device, optimizer)
            va_loss, va_acc = run_epoch(model, val_loader, criterion, device)
            scheduler.step()
            print(
                f"FineTune [{epoch}/{args.epochs}] "
                f"train_loss={tr_loss:.4f} train_acc={tr_acc:.4f} | "
                f"val_loss={va_loss:.4f} val_acc={va_acc:.4f}"
            )
            history.append(
                {
                    "stage": "finetune",
                    "epoch": epoch,
                    "train_loss": tr_loss,
                    "train_acc": tr_acc,
                    "val_loss": va_loss,
                    "val_acc": va_acc,
                }
            )
            if va_acc >= best_val_acc:
                best_val_acc = va_acc
                _save_checkpoint(model, args.output_pth, train_ds.classes, args.backbone, va_acc)

    history_path = RUNS_DIR / "history.json"
    history_path.write_text(json.dumps(history, indent=2), encoding="utf-8")
    print(f"\n[DONE] Best val_acc={best_val_acc:.4f} | Checkpoint: {args.output_pth}")

    if args.export_onnx and args.output_pth.exists():
        ckpt = torch.load(args.output_pth, map_location="cpu", weights_only=False)
        best_model = build_mobilenet_v3(
            num_classes=len(ckpt["class_names"]),
            backbone=ckpt["backbone"],
            pretrained=False,
        )
        best_model.load_state_dict(ckpt["state_dict"])
        export_to_onnx(best_model, args.output_onnx, ckpt["class_names"], ckpt["backbone"])


def _save_checkpoint(
    model: nn.Module,
    path: Path,
    class_names: list[str],
    backbone: str,
    val_acc: float,
) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    torch.save(
        {
            "backbone": backbone,
            "class_names": class_names,
            "best_val_acc": val_acc,
            "state_dict": model.state_dict(),
        },
        path,
    )


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Train MobileNetV3 layout classifier.")
    parser.add_argument("--dataset-dir", type=Path, default=DATASET_DIR)
    parser.add_argument(
        "--backbone",
        type=str,
        default=DEFAULT_BACKBONE,
        choices=["mobilenet_v3_small", "mobilenet_v3_large"],
    )
    parser.add_argument("--warmup-epochs", type=int, default=5)
    parser.add_argument("--epochs", type=int, default=15)
    parser.add_argument("--batch-size", type=int, default=16)
    parser.add_argument("--lr", type=float, default=1e-3)
    parser.add_argument("--num-workers", type=int, default=2)
    parser.add_argument("--output-pth", type=Path, default=DEFAULT_PTH_PATH)
    parser.add_argument("--output-onnx", type=Path, default=DEFAULT_ONNX_PATH)
    parser.add_argument("--no-export-onnx", dest="export_onnx", action="store_false")
    parser.add_argument("--cpu", action="store_true", help="Paksa training di CPU.")
    parser.set_defaults(export_onnx=True)
    return parser.parse_args()


if __name__ == "__main__":
    train(parse_args())
