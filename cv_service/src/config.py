"""Konfigurasi terpusat untuk modul Computer Vision SINI-GAN (Binary: Normal vs Non_Normal)."""

from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent
DATASET_DIR = BASE_DIR / "dataset"
WEIGHTS_DIR = BASE_DIR / "weights"
RUNS_DIR = BASE_DIR / "runs"

# Urutan alfabetis agar selalu konsisten dengan torchvision.datasets.ImageFolder
CLASS_NAMES: tuple[str, ...] = ("Non_Normal", "Normal")

# Target ruangan dari BE/Flutter yang dipetakan ke kelas "Normal" saat verifikasi otomatis.
# Ruangan bertarget selain ini (misal Discussion/Exam) diarahkan ke manual review.
SUPPORTED_AUTO_TARGETS: tuple[str, ...] = ("Normal", "Standard")

# Pemetaan alias label target ruangan (termasuk nilai legacy Bahasa Indonesia)
LAYOUT_ALIASES: dict[str, str] = {
    "normal": "Normal",
    "rapi": "Normal",
    "non_normal": "Non_Normal",
    "non-normal": "Non_Normal",
    "non normal": "Non_Normal",
    "nonnormal": "Non_Normal",
    "tidak normal": "Non_Normal",
    "tidak_normal": "Non_Normal",
    "tidak-normal": "Non_Normal",
    "standard": "Standard",
    "standar": "Standard",
    "non_standard": "Non_Normal",
    "non-standard": "Non_Normal",
    "non standard": "Non_Normal",
    "nonstandard": "Non_Normal",
    "changed": "Non_Normal",
    "berantakan": "Non_Normal",
    "exam": "Exam",
    "ujian": "Exam",
    "discussion": "Discussion",
    "diskusi": "Discussion",
}

# Pemetaan nama folder dataset mentah ke 2 kelas kanonis CV (Normal vs Non_Normal)
DATASET_CLASS_ALIASES: dict[str, str] = {
    "normal": "Normal",
    "rapi": "Normal",
    "standard": "Normal",
    "standar": "Normal",
    "non_normal": "Non_Normal",
    "non-normal": "Non_Normal",
    "non normal": "Non_Normal",
    "nonnormal": "Non_Normal",
    "tidak normal": "Non_Normal",
    "tidak_normal": "Non_Normal",
    "tidak-normal": "Non_Normal",
    "non_standard": "Non_Normal",
    "non-standard": "Non_Normal",
    "non standard": "Non_Normal",
    "nonstandard": "Non_Normal",
    "changed": "Non_Normal",
    "berantakan": "Non_Normal",
    "discussion": "Non_Normal",
    "diskusi": "Non_Normal",
    "exam": "Non_Normal",
    "ujian": "Non_Normal",
}

IMAGE_SIZE: int = 224
IMAGENET_MEAN: tuple[float, float, float] = (0.485, 0.456, 0.406)
IMAGENET_STD: tuple[float, float, float] = (0.229, 0.224, 0.225)

DEFAULT_BACKBONE: str = "mobilenet_v3_small"
DEFAULT_PTH_PATH: Path = WEIGHTS_DIR / "mobilenetv3_best.pth"
DEFAULT_ONNX_PATH: Path = WEIGHTS_DIR / "mobilenetv3_layout.onnx"
DEFAULT_CONFIDENCE_THRESHOLD: float = 0.70

SUPPORTED_IMAGE_EXTENSIONS: tuple[str, ...] = (
    ".jpg",
    ".jpeg",
    ".png",
    ".webp",
    ".bmp",
)


def normalize_layout(label: str | None) -> str:
    """Normalisasi nama konfigurasi tata letak ke label kanonis."""
    if not label:
        return "Normal"
    return LAYOUT_ALIASES.get(label.strip().lower(), label.strip())


def normalize_dataset_class(folder_name: str) -> str | None:
    """Memetakan nama folder dataset mentah ke salah satu CLASS_NAMES (Normal / Non_Normal)."""
    return DATASET_CLASS_ALIASES.get(folder_name.strip().lower())
