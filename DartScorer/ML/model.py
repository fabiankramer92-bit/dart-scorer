"""Heatmap-Keypoint-Netze (CenterNet-artig), optimiert für die Apple Neural Engine.

- Backbone: MobileNetV3 (timm, Apache-2.0) – ANE-freundliche Operationen, ~4–5 M Parameter.
- Kopf: leichtes FPN, Ausgabe mit Stride 4 (512 → 128).
- Keine Lizenzabhängigkeit zu AGPL-Code (bewusst kein Ultralytics-YOLO).
"""
from __future__ import annotations

import timm
import torch
import torch.nn as nn
import torch.nn.functional as F


class ConvBNAct(nn.Sequential):
    def __init__(self, cin: int, cout: int, k: int = 3):
        super().__init__(nn.Conv2d(cin, cout, k, padding=k // 2, bias=False), nn.BatchNorm2d(cout), nn.ReLU(inplace=True))


class HeatmapNet(nn.Module):
    def __init__(self, out_channels: int, backbone: str = "mobilenetv3_large_100", width: int = 96, pretrained: bool = True):
        super().__init__()
        self.backbone = timm.create_model(backbone, pretrained=pretrained, features_only=True, out_indices=(1, 2, 3, 4))
        chs = self.backbone.feature_info.channels()   # Strides 4, 8, 16, 32
        self.lateral = nn.ModuleList([nn.Conv2d(c, width, 1) for c in chs])
        self.smooth = nn.ModuleList([ConvBNAct(width, width) for _ in chs])
        self.head = nn.Sequential(ConvBNAct(width, width), nn.Conv2d(width, out_channels, 1))
        nn.init.constant_(self.head[-1].bias, -4.6)   # Prior ≈ 0.01 (CenterNet)

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        feats = self.backbone(x)
        y = self.lateral[-1](feats[-1])
        y = self.smooth[-1](y)
        for i in range(len(feats) - 2, -1, -1):
            y = F.interpolate(y, size=feats[i].shape[-2:], mode="bilinear", align_corners=False)
            y = self.smooth[i](y + self.lateral[i](feats[i]))
        return self.head(y)   # Logits, Stride 4


class RefinerNet(nn.Module):
    """Kleines Netz für 96×96-Ausschnitte → 48×48-Heatmap (Stride 2)."""

    def __init__(self, width: int = 48):
        super().__init__()
        self.enc1 = nn.Sequential(ConvBNAct(3, width), ConvBNAct(width, width))                       # 96
        self.enc2 = nn.Sequential(nn.MaxPool2d(2), ConvBNAct(width, 2 * width), ConvBNAct(2 * width, 2 * width))  # 48
        self.enc3 = nn.Sequential(nn.MaxPool2d(2), ConvBNAct(2 * width, 4 * width), ConvBNAct(4 * width, 4 * width))  # 24
        self.up = ConvBNAct(4 * width + 2 * width, 2 * width)
        self.out = nn.Conv2d(2 * width, 1, 1)
        nn.init.constant_(self.out.bias, -4.6)

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        x1 = self.enc1(x)
        x2 = self.enc2(x1)
        x3 = self.enc3(x2)
        y = F.interpolate(x3, size=x2.shape[-2:], mode="bilinear", align_corners=False)
        return self.out(self.up(torch.cat([y, x2], 1)))


def focal_heatmap_loss(logits: torch.Tensor, target: torch.Tensor, alpha: float = 2, beta: float = 4) -> torch.Tensor:
    """Penalty-reduced Focal Loss (CenterNet), normiert auf die Anzahl Peaks."""
    p = torch.sigmoid(logits).clamp(1e-4, 1 - 1e-4)
    pos = target.ge(0.99).float()
    neg = 1 - pos
    pos_loss = -torch.log(p) * (1 - p) ** alpha * pos
    neg_loss = -torch.log(1 - p) * p ** alpha * (1 - target) ** beta * neg
    n = pos.sum().clamp(min=1)
    return (pos_loss.sum() + neg_loss.sum()) / n


def build(task: str, pretrained: bool = True) -> nn.Module:
    if task == "board":
        import board
        return HeatmapNet(board.NUM_BOARD_CHANNELS, pretrained=pretrained)
    if task == "darts":
        return HeatmapNet(1, pretrained=pretrained)
    if task == "refine":
        return RefinerNet()
    raise ValueError(task)
