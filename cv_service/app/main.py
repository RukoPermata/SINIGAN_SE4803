"""FastAPI Microservice untuk Klasifikasi Kondisi Ruangan SINI-GAN (Normal vs Non_Normal)."""

from __future__ import annotations

from contextlib import asynccontextmanager
from typing import Any
from urllib.error import HTTPError, URLError
from urllib.parse import urlparse
from urllib.request import Request, urlopen

from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from PIL import UnidentifiedImageError
from pydantic import BaseModel, Field

from src.config import CLASS_NAMES, SUPPORTED_AUTO_TARGETS, normalize_layout
from src.inference import LayoutClassifier, PredictionResult

MAX_UPLOAD_BYTES = 10 * 1024 * 1024  # 10 MB
FETCH_TIMEOUT_SECONDS = 4.0  # Di bawah timeout 5s milik SINIGAN_BE
ALLOWED_CONTENT_TYPES = {
    "image/jpeg",
    "image/jpg",
    "image/png",
    "image/webp",
    "image/bmp",
}

classifier = LayoutClassifier()
_load_error: str | None = None


@asynccontextmanager
async def lifespan(_: FastAPI):
    """Muat model saat server menyala; tetap hidup (graceful degradation) jika bobot belum ada."""
    global _load_error
    try:
        classifier.load()
        _load_error = None
    except FileNotFoundError as exc:
        _load_error = str(exc)
    yield


app = FastAPI(
    title="SINI-GAN Computer Vision Service",
    description=(
        "Advisory triage API untuk klasifikasi kondisi ruangan "
        "(Normal vs Non_Normal) berbasis MobileNetV3 (Human-in-the-Loop). "
        "Kompatibel langsung dengan SINIGAN_BE (POST /analyze)."
    ),
    version="1.1.0",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)


class PredictionResponse(BaseModel):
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
    advisory_note: str


class AnalyzeRequest(BaseModel):
    """Request body sesuai kontrak SINIGAN_BE (`src/cv/cv.service.ts`)."""

    imageUrl: str = Field(..., description="URL foto after dari storage (HTTP/HTTPS)")
    targetLayout: str = Field(
        default="Standard",
        description="Target layout ruangan dari database SINIGAN_BE",
    )


class AnalyzeResponse(BaseModel):
    """Response body sesuai kontrak SINIGAN_BE (`predictedLayout` & `cvConfidence`)."""

    predictedLayout: str
    cvConfidence: float
    targetLayout: str
    autoVerificationSupported: bool
    isMatching: bool
    needsReview: bool
    probabilities: dict[str, float]
    modelBackend: str
    modelName: str
    inferenceTimeMs: float
    advisoryNote: str


def _build_advisory_note(result: PredictionResult) -> str:
    if not result.auto_verification_supported:
        return (
            f"Manual review required: CV auto-verification currently supports "
            f"Normal/Standard rooms only (room target is {result.target_layout})."
        )
    if result.is_matching and not result.needs_review:
        return "Room condition detected as Normal (tidy)."
    if result.is_matching and result.needs_review:
        return (
            "Advisory triage flag: model confidence is below threshold (70%); "
            "manual admin verification recommended."
        )
    return (
        "Advisory triage flag: Non-Normal condition detected; "
        "manual admin verification recommended."
    )


def _fetch_image_bytes(image_url: str) -> bytes:
    parsed = urlparse(image_url)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        raise HTTPException(
            status_code=400,
            detail="imageUrl harus menggunakan skema HTTP atau HTTPS yang valid.",
        )

    req = Request(image_url, headers={"User-Agent": "SINIGAN-CV/1.1"})
    try:
        with urlopen(req, timeout=FETCH_TIMEOUT_SECONDS) as resp:
            content_type = resp.headers.get_content_type()
            if content_type and content_type.startswith("text/"):
                raise HTTPException(
                    status_code=400,
                    detail=f"URL tidak mengarah ke berkas gambar (content-type: {content_type}).",
                )
            data = resp.read(MAX_UPLOAD_BYTES + 1)
    except HTTPException:
        raise
    except HTTPError as exc:
        raise HTTPException(
            status_code=400,
            detail=f"Gagal mengunduh gambar dari imageUrl (HTTP {exc.code}).",
        ) from exc
    except URLError as exc:
        raise HTTPException(
            status_code=400,
            detail=f"imageUrl tidak dapat dijangkau: {exc.reason}",
        ) from exc

    if not data:
        raise HTTPException(status_code=400, detail="File gambar dari imageUrl kosong.")
    if len(data) > MAX_UPLOAD_BYTES:
        raise HTTPException(
            status_code=413,
            detail="Ukuran gambar melebihi batas maksimal 10 MB.",
        )
    return data


def _run_inference(raw_bytes: bytes, target_layout: str) -> PredictionResult:
    if not classifier.is_loaded:
        raise HTTPException(
            status_code=503,
            detail=(
                "Model CV belum siap di server. "
                "Admin tetap dapat melakukan verifikasi kondisi ruangan secara manual. "
                f"Detail: {_load_error or 'Model belum dimuat.'}"
            ),
        )

    try:
        return classifier.predict_bytes(
            raw_bytes,
            target_layout=normalize_layout(target_layout),
        )
    except UnidentifiedImageError as exc:
        raise HTTPException(
            status_code=400,
            detail="Berkas yang diunggah bukan gambar yang valid atau rusak.",
        ) from exc
    except Exception as exc:
        raise HTTPException(
            status_code=500,
            detail=f"Gagal memproses inferensi gambar: {exc}",
        ) from exc


@app.get("/health")
def health_check() -> dict[str, Any]:
    """Cek kesehatan service & ketersediaan model (mendukung graceful degradation NFR-05)."""
    return {
        "status": "ok" if classifier.is_loaded else "degraded",
        "model_loaded": classifier.is_loaded,
        "model_backend": classifier.backend,
        "model_name": classifier.model_name,
        "classes": classifier.class_names or list(CLASS_NAMES),
        "supported_auto_targets": list(SUPPORTED_AUTO_TARGETS),
        "detail": _load_error,
    }


@app.post("/analyze", response_model=AnalyzeResponse)
def analyze_from_url(payload: AnalyzeRequest) -> AnalyzeResponse:
    """Endpoint utama sesuai kontrak SINIGAN_BE (`POST /analyze`)."""
    raw_bytes = _fetch_image_bytes(payload.imageUrl)
    result = _run_inference(raw_bytes, target_layout=payload.targetLayout)
    data = result.to_dict()
    return AnalyzeResponse(
        predictedLayout=data["predicted_layout"],
        cvConfidence=data["confidence"],
        targetLayout=data["target_layout"],
        autoVerificationSupported=data["auto_verification_supported"],
        isMatching=data["is_matching"],
        needsReview=data["needs_review"],
        probabilities=data["probabilities"],
        modelBackend=data["model_backend"],
        modelName=data["model_name"],
        inferenceTimeMs=data["inference_time_ms"],
        advisoryNote=_build_advisory_note(result),
    )


@app.post("/predict", response_model=PredictionResponse)
async def predict_room_layout(
    file: UploadFile = File(..., description="Foto kondisi ruangan (JPEG/PNG/WEBP)"),
    target_layout: str = Form(
        default="Normal",
        description="Target tata letak ruangan (auto-verification mendukung: Normal / Standard)",
    ),
) -> PredictionResponse:
    """Endpoint upload multipart langsung untuk uji CLI/Swagger."""
    if file.content_type and file.content_type.lower() not in ALLOWED_CONTENT_TYPES:
        raise HTTPException(
            status_code=400,
            detail=f"Format file tidak didukung: {file.content_type}. Gunakan JPG, PNG, atau WEBP.",
        )

    raw_bytes = await file.read()
    if not raw_bytes:
        raise HTTPException(status_code=400, detail="File gambar kosong.")

    if len(raw_bytes) > MAX_UPLOAD_BYTES:
        raise HTTPException(
            status_code=413,
            detail="Ukuran gambar melebihi batas maksimal 10 MB.",
        )

    result = _run_inference(raw_bytes, target_layout=target_layout)
    return PredictionResponse(
        **result.to_dict(),
        advisory_note=_build_advisory_note(result),
    )
