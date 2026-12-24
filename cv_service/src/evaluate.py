"""Evaluasi model CV (akurasi, precision, recall, F1, & confusion matrix) untuk laporan UAS."""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np
import torch
from sklearn.metrics import classification_report, confusion_matrix
from torch.utils.data import DataLoader
from torchvision import datasets

from src.config import DATASET_DIR, DEFAULT_PTH_PATH, RUNS_DIR
from src.model import build_mobilenet_v3
from src.train import get_transforms, load_rgb_exif


def plot_confusion_matrix(
    cm: np.ndarray,
    class_names: list[str],
    output_path: Path,
) -> None:
    fig, ax = plt.subplots(figsize=(6, 5))
    im = ax.imshow(cm, interpolation="nearest", cmap=plt.cm.Purples)
    ax.figure.colorbar(im, ax=ax)

    ax.set(
        xticks=np.arange(len(class_names)),
        yticks=np.arange(len(class_names)),
        xticklabels=class_names,
        yticklabels=class_names,
        ylabel="Actual Layout",
        xlabel="Predicted Layout",
        title="SINI-GAN MobileNetV3 Confusion Matrix",
    )

    thresh = cm.max() / 2.0 if cm.size else 0
    for i in range(cm.shape[0]):
        for j in range(cm.shape[1]):
            ax.text(
                j,
                i,
                format(cm[i, j], "d"),
                ha="center",
                va="center",
                color="white" if cm[i, j] > thresh else "black",
                fontweight="bold",
            )

    fig.tight_layout()
    output_path.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(output_path, dpi=150)
    plt.close(fig)


def evaluate(args: argparse.Namespace) -> None:
    if not args.weights.exists():
        raise FileNotFoundError(
            f"Checkpoint tidak ditemukan: {args.weights}. Jalankan train.py terlebih dahulu."
        )

    split_dir = args.dataset_dir / args.split
    if not split_dir.exists():
        raise FileNotFoundError(f"Folder evaluasi tidak ditemukan: {split_dir}")

    device = torch.device("cuda" if torch.cuda.is_available() and not args.cpu else "cpu")
    ckpt = torch.load(args.weights, map_location=device, weights_only=False)
    class_names: list[str] = ckpt["class_names"]

    _, eval_tf = get_transforms()
    dataset = datasets.ImageFolder(split_dir, transform=eval_tf, loader=load_rgb_exif)
    loader = DataLoader(dataset, batch_size=args.batch_size, shuffle=False)

    model = build_mobilenet_v3(
        num_classes=len(class_names),
        backbone=ckpt["backbone"],
        pretrained=False,
    ).to(device)
    model.load_state_dict(ckpt["state_dict"])
    model.eval()

    y_true: list[int] = []
    y_pred: list[int] = []

    with torch.no_grad():
        for images, labels in loader:
            logits = model(images.to(device))
            preds = logits.argmax(dim=1).cpu().tolist()
            y_pred.extend(preds)
            y_true.extend(labels.tolist())

    label_ids = list(range(len(class_names)))
    report_text = classification_report(
        y_true,
        y_pred,
        labels=label_ids,
        target_names=class_names,
        digits=4,
        zero_division=0,
    )
    report_dict = classification_report(
        y_true,
        y_pred,
        labels=label_ids,
        target_names=class_names,
        output_dict=True,
        zero_division=0,
    )
    cm = confusion_matrix(y_true, y_pred, labels=label_ids)

    print(f"\n=== Classification Report ({args.split}) ===")
    print(report_text)
    print("Confusion Matrix:\n", cm)

    RUNS_DIR.mkdir(parents=True, exist_ok=True)
    cm_path = RUNS_DIR / f"confusion_matrix_{args.split}.png"
    metrics_path = RUNS_DIR / f"eval_metrics_{args.split}.json"

    plot_confusion_matrix(cm, class_names, cm_path)
    metrics_path.write_text(
        json.dumps(
            {
                "split": args.split,
                "backbone": ckpt["backbone"],
                "class_names": class_names,
                "num_samples": len(y_true),
                "accuracy": report_dict.get("accuracy", 0.0),
                "classification_report": report_dict,
                "confusion_matrix": cm.tolist(),
            },
            indent=2,
        ),
        encoding="utf-8",
    )

    print(f"\n[SAVED] Confusion Matrix : {cm_path}")
    print(f"[SAVED] Metrics JSON     : {metrics_path}")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Evaluate MobileNetV3 layout classifier.")
    parser.add_argument("--weights", type=Path, default=DEFAULT_PTH_PATH)
    parser.add_argument("--dataset-dir", type=Path, default=DATASET_DIR)
    parser.add_argument("--split", type=str, default="test", choices=["val", "test"])
    parser.add_argument("--batch-size", type=int, default=16)
    parser.add_argument("--cpu", action="store_true")
    return parser.parse_args()


if __name__ == "__main__":
    evaluate(parse_args())
