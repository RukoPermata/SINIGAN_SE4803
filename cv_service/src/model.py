"""Definisi arsitektur MobileNetV3 untuk klasifikasi tata letak ruangan SINI-GAN."""

from __future__ import annotations

import torch.nn as nn
from torchvision import models

from src.config import CLASS_NAMES, DEFAULT_BACKBONE


def build_mobilenet_v3(
    num_classes: int = len(CLASS_NAMES),
    backbone: str = DEFAULT_BACKBONE,
    pretrained: bool = True,
    dropout: float = 0.2,
) -> nn.Module:
    """Membangun model MobileNetV3 dengan classification head sesuai jumlah kelas (default 2)."""
    if backbone == "mobilenet_v3_small":
        weights = models.MobileNet_V3_Small_Weights.DEFAULT if pretrained else None
        model = models.mobilenet_v3_small(weights=weights)
    elif backbone == "mobilenet_v3_large":
        weights = models.MobileNet_V3_Large_Weights.DEFAULT if pretrained else None
        model = models.mobilenet_v3_large(weights=weights)
    else:
        raise ValueError(
            f"Backbone tidak dikenal: '{backbone}'. "
            "Pilih 'mobilenet_v3_small' atau 'mobilenet_v3_large'."
        )

    # Ganti layer akhir classifier agar sesuai jumlah kelas tata letak ruangan
    in_features = model.classifier[-1].in_features
    model.classifier[-2] = nn.Dropout(p=dropout, inplace=True)
    model.classifier[-1] = nn.Linear(in_features, num_classes)
    return model


def set_backbone_trainable(model: nn.Module, trainable: bool) -> None:
    """Membekukan atau membuka kembali bobot feature extractor untuk transfer learning."""
    for param in model.features.parameters():
        param.requires_grad = trainable
