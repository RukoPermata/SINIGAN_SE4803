"""Module inferensi klasifikasi kondisi ruangan Normal vs Non_Normal (ONNX Runtime + PyTorch fallback)."""

from __future__ import annotations

import argparse
import io
import json
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np
from PIL import Image, ImageOps

from src.config import (
    CLASS_NAMES,
    DEFAULT_CONFIDENCE_THRESHOLD,
    DEFAULT_ONNX_PATH,
    DEFAULT_PTH_PATH,
    IMAGE_SIZE,
    IMAGENET_MEAN,
    IMAGENET_STD,
    SUPPORTED_AUTO_TARGETS,
    normalize_layout,
)


@dataclass(frozen=True)
class PredictionResult:
    predicted_layout: str
    confidence: float
    target_layout: str
    auto_verification_supported: bool
    is_matching: bool
    needs_review: bool
    probabilities: dict[str, float]
    model_backend: str
    model_name: str
    inference_time_ms: float

    def to_dict(self) -> dict[str, Any]:
        return {
            "predicted_layout": self.predicted_layout,
            "confidence": round(self.confidence, 4),
            "target_layout": self.target_layout,
            "auto_verification_supported": self.auto_verification_supported,
            "is_matching": self.is_matching,
            "needs_review": self.needs_review,
            "probabilities": {k: round(v, 4) for k, v in self.probabilities.items()},
            "model_backend": self.model_backend,
            "model_name": self.model_name,
            "inference_time_ms": round(self.inference_time_ms, 2),
        }


def preprocess_image(image: Image.Image, image_size: int = IMAGE_SIZE) -> np.ndarray:
    """Preprocessing deterministik identik dengan eval transform PyTorch (NCHW float32)."""
    image = ImageOps.exif_transpose(image).convert("RGB")

    # Resize sisi terpendek ke 256 (skala 256/224), lalu center crop ke 224x224
    resize_short = int(image_size * 256 / 224)
    w, h = image.size
    if w < h:
        new_w = resize_short
        new_h = int(round(h * (resize_short / w)))
    else:
        new_h = resize_short
        new_w = int(round(w * (resize_short / h)))

    image = image.resize((new_w, new_h), Image.Resampling.BILINEAR)
    left = (new_w - image_size) // 2
    top = (new_h - image_size) // 2
    image = image.crop((left, top, left + image_size, top + image_size))

    arr = np.asarray(image, dtype=np.float32) / 255.0
    mean = np.array(IMAGENET_MEAN, dtype=np.float32)
    std = np.array(IMAGENET_STD, dtype=np.float32)
    arr = (arr - mean) / std

    # HWC -> NCHW
    arr = np.transpose(arr, (2, 0, 1))
    return np.expand_dims(arr, axis=0)


def _softmax(logits: np.ndarray) -> np.ndarray:
    shifted = logits - np.max(logits)
    exps = np.exp(shifted)
    return exps / np.sum(exps)


class LayoutClassifier:
    """Wrapper inferensi ringan untuk klasifikasi biner ruangan (Normal vs Non_Normal)."""

    def __init__(
        self,
        onnx_path: Path = DEFAULT_ONNX_PATH,
        pth_path: Path = DEFAULT_PTH_PATH,
        confidence_threshold: float = DEFAULT_CONFIDENCE_THRESHOLD,
    ) -> None:
        self.onnx_path = onnx_path
        self.pth_path = pth_path
        self.confidence_threshold = confidence_threshold

        self.backend: str = "unloaded"
        self.model_name: str = "MobileNetV3 Room Condition Classifier"
        self.class_names: list[str] = list(CLASS_NAMES)

        self._ort_session: Any = None
        self._ort_input_name: str | None = None
        self._torch_model: Any = None

    @property
    def is_loaded(self) -> bool:
        return self._ort_session is not None or self._torch_model is not None

    def load(self) -> None:
        """Muat model ONNX (prioritas utama) atau fallback ke checkpoint PyTorch (.pth)."""
        if self.onnx_path.exists():
            self._load_onnx(self.onnx_path)
            return

        if self.pth_path.exists():
            self._load_pytorch(self.pth_path)
            return

        raise FileNotFoundError(
            f"Bobot model belum ditemukan di '{self.onnx_path}' maupun '{self.pth_path}'. "
            "Jalankan 'python -m src.train' terlebih dahulu."
        )

    def _load_onnx(self, path: Path) -> None:
        import onnxruntime as ort

        self._ort_session = ort.InferenceSession(
            str(path),
            providers=["CPUExecutionProvider"],
        )
        self._ort_input_name = self._ort_session.get_inputs()[0].name
        self.backend = "onnxruntime"

        meta_path = path.with_suffix(".meta.json")
        if meta_path.exists():
            meta = json.loads(meta_path.read_text(encoding="utf-8"))
            self.class_names = list(meta.get("class_names", CLASS_NAMES))
            backbone = meta.get("backbone", "mobilenet_v3")
            self.model_name = f"{backbone} (ONNX)"

    def _load_pytorch(self, path: Path) -> None:
        import torch
        from src.model import build_mobilenet_v3

        ckpt = torch.load(path, map_location="cpu", weights_only=False)
        self.class_names = list(ckpt.get("class_names", CLASS_NAMES))
        backbone = ckpt.get("backbone", "mobilenet_v3_small")

        model = build_mobilenet_v3(
            num_classes=len(self.class_names),
            backbone=backbone,
            pretrained=False,
        )
        model.load_state_dict(ckpt["state_dict"])
        model.eval()

        self._torch_model = model
        self.backend = "pytorch"
        self.model_name = f"{backbone} (PyTorch)"

    def predict_bytes(
        self,
        image_bytes: bytes,
        target_layout: str = "Normal",
    ) -> PredictionResult:
        with Image.open(io.BytesIO(image_bytes)) as img:
            return self.predict_pil(img, target_layout=target_layout)

    def predict_file(
        self,
        image_path: Path,
        target_layout: str = "Normal",
    ) -> PredictionResult:
        with Image.open(image_path) as img:
            return self.predict_pil(img, target_layout=target_layout)

    def predict_pil(
        self,
        image: Image.Image,
        target_layout: str = "Normal",
    ) -> PredictionResult:
        if not self.is_loaded:
            raise RuntimeError("Model belum dimuat. Panggil classifier.load() terlebih dahulu.")

        t0 = time.perf_counter()
        tensor_np = preprocess_image(image)

        if self._ort_session is not None:
            outputs = self._ort_session.run(None, {self._ort_input_name: tensor_np})
            logits = outputs[0][0]
        else:
            import torch

            with torch.no_grad():
                logits = self._torch_model(torch.from_numpy(tensor_np))[0].numpy()

        probs = _softmax(logits)
        elapsed_ms = (time.perf_counter() - t0) * 1000.0

        top_idx = int(np.argmax(probs))
        predicted = normalize_layout(self.class_names[top_idx])
        confidence = float(probs[top_idx])
        normalized_target = normalize_layout(target_layout)

        # Verifikasi otomatis aktif bila target ruangan "Normal" atau "Standard"
        # (default dari SINIGAN_BE / Flutter). Kelas rapi = "Normal".
        # Ruangan bertarget Discussion/Exam diarahkan ke manual review agar bebas false positive.
        auto_supported = normalized_target in SUPPORTED_AUTO_TARGETS
        if auto_supported:
            is_matching = predicted == "Normal"
            needs_review = (not is_matching) or (confidence < self.confidence_threshold)
        else:
            is_matching = False
            needs_review = True

        prob_map = {
            normalize_layout(cls): float(probs[i])
            for i, cls in enumerate(self.class_names)
        }

        return PredictionResult(
            predicted_layout=predicted,
            confidence=confidence,
            target_layout=normalized_target,
            auto_verification_supported=auto_supported,
            is_matching=is_matching,
            needs_review=needs_review,
            probabilities=prob_map,
            model_backend=self.backend,
            model_name=self.model_name,
            inference_time_ms=elapsed_ms,
        )


def _parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Uji inferensi 1 gambar ruangan (Normal vs Non_Normal).")
    parser.add_argument("image", type=Path, help="Path ke file gambar ruangan.")
    parser.add_argument("--target", type=str, default="Normal", help="Target layout ruangan.")
    parser.add_argument("--onnx", type=Path, default=DEFAULT_ONNX_PATH)
    parser.add_argument("--pth", type=Path, default=DEFAULT_PTH_PATH)
    return parser.parse_args()


if __name__ == "__main__":
    args = _parse_args()
    clf = LayoutClassifier(onnx_path=args.onnx, pth_path=args.pth)
    clf.load()
    res = clf.predict_file(args.image, target_layout=args.target)
    print(json.dumps(res.to_dict(), indent=2))
