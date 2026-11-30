"""Datensätze für die drei Modelle.

Label-Format (labels.jsonl, eine Zeile pro Bild):
  {"image": "images/x.jpg", "width": W, "height": H, "session": "...", "board": "...",
   "keypoints": [[id, x, y], ...],   # Referenz-IDs 0..19 (mind. 4), Pixel
   "tips": [[x, y], ...],            # Pfeilspitzen, Pixel
   "source": "deepdarts" | "app-devmode" | ...}

Heatmap-Konvention (identisch zu ComputerVision/HeatmapDecoder.swift):
  Eingabekoordinate x  ↔  Heatmap-Index  u = x / stride − 0.5
"""
from __future__ import annotations

import json
import math
import random
from pathlib import Path

import cv2
import numpy as np
import torch
from torch.utils.data import Dataset

import board

IMAGENET_MEAN = np.array([0.485, 0.456, 0.406], dtype=np.float32)
IMAGENET_STD = np.array([0.229, 0.224, 0.225], dtype=np.float32)


def load_records(label_files: list[str], split_file: str | None, part: str | None) -> list[dict]:
    records = []
    for lf in label_files:
        root = Path(lf).parent
        for line in Path(lf).read_text(encoding="utf-8").splitlines():
            if line.strip():
                r = json.loads(line)
                r["_root"] = str(root)
                records.append(r)
    if split_file and part:
        allowed = set(json.loads(Path(split_file).read_text(encoding="utf-8"))[part])
        records = [r for r in records if r["image"] in allowed]
    return records


def complete_keypoints(rec: dict) -> np.ndarray | None:
    """Ergänzt fehlende Referenzpunkte + Bull über die Homographie aus ≥4 bekannten Punkten.

    DeepDarts liefert nur 4 Punkte; da die Scheibengeometrie exakt bekannt ist, lassen sich die
    übrigen 16 Drahtschnittpunkte und das Bull projizieren. Ergebnis: (21, 2) in Pixeln.
    """
    kps = rec.get("keypoints", [])
    if len(kps) < 4:
        return None
    ids = [int(k[0]) for k in kps]
    img_pts = np.array([[k[1], k[2]] for k in kps], dtype=np.float64)
    board_pts = np.array([board.ref_point_board(i) for i in ids], dtype=np.float64)
    h, _ = cv2.findHomography(board_pts, img_pts, 0)
    if h is None:
        return None
    full = board.apply_h(h, board.all_board_keypoints())
    for i, p in zip(ids, img_pts):   # gemessene Punkte haben Vorrang
        full[i] = p
    return full


def letterbox(img: np.ndarray, size: int) -> tuple[np.ndarray, float, float, float]:
    """Wie Vision `.scaleFit`: Seitenverhältnis erhalten, zentriert, schwarz auffüllen."""
    h, w = img.shape[:2]
    s = size / max(w, h)
    nw, nh = round(w * s), round(h * s)
    resized = cv2.resize(img, (nw, nh), interpolation=cv2.INTER_AREA)
    out = np.zeros((size, size, 3), dtype=img.dtype)
    ox, oy = (size - w * s) / 2, (size - h * s) / 2
    out[int(round(oy)):int(round(oy)) + nh, int(round(ox)):int(round(ox)) + nw] = resized
    return out, s, ox, oy


def render_heatmap(points: np.ndarray, hm_size: int, stride: float, sigma: float) -> np.ndarray:
    """Ein Kanal mit Gauß-Peaks; points in Eingabepixeln, NaN = fehlt."""
    hm = np.zeros((hm_size, hm_size), dtype=np.float32)
    ys, xs = np.mgrid[0:hm_size, 0:hm_size].astype(np.float32)
    for x, y in points:
        if not (np.isfinite(x) and np.isfinite(y)):
            continue
        u, v = x / stride - 0.5, y / stride - 0.5
        if -3 * sigma <= u < hm_size + 3 * sigma and -3 * sigma <= v < hm_size + 3 * sigma:
            hm = np.maximum(hm, np.exp(-((xs - u) ** 2 + (ys - v) ** 2) / (2 * sigma ** 2)))
    return hm


def random_homography(w: int, h: int, strength: float) -> np.ndarray:
    """Zufällige Perspektive + Rotation + Skalierung → simuliert freie Kamerapositionierung."""
    src = np.float32([[0, 0], [w, 0], [w, h], [0, h]])
    jitter = (np.random.rand(4, 2).astype(np.float32) - 0.5) * 2 * strength * np.float32([w, h])
    dst = src + jitter
    ang = random.uniform(-25, 25)
    scale = random.uniform(0.75, 1.15)
    rot = cv2.getRotationMatrix2D((w / 2, h / 2), ang, scale)
    dst = cv2.transform(dst[None], rot)[0]
    return cv2.getPerspectiveTransform(src, dst.astype(np.float32))


def photometric(img: np.ndarray) -> np.ndarray:
    img = img.astype(np.float32)
    img *= random.uniform(0.6, 1.4)                                    # Helligkeit
    img = (img - img.mean()) * random.uniform(0.7, 1.3) + img.mean()   # Kontrast
    img *= np.random.uniform(0.9, 1.1, size=(1, 1, 3))                 # Farbstich
    if random.random() < 0.3:
        k = random.choice([3, 5])
        img = cv2.GaussianBlur(img, (k, k), 0)                         # Unschärfe
    if random.random() < 0.2:                                          # Bewegungsunschärfe
        k = random.choice([5, 7, 9])
        kernel = np.zeros((k, k), np.float32)
        kernel[k // 2, :] = 1 / k
        rot = cv2.getRotationMatrix2D((k / 2, k / 2), random.uniform(0, 180), 1)
        img = cv2.filter2D(img, -1, cv2.warpAffine(kernel, rot, (k, k)))
    img += np.random.normal(0, random.uniform(0, 6), img.shape)        # Sensorrauschen
    return np.clip(img, 0, 255).astype(np.uint8)


def to_tensor(img_rgb: np.ndarray) -> torch.Tensor:
    x = (img_rgb.astype(np.float32) / 255.0 - IMAGENET_MEAN) / IMAGENET_STD
    return torch.from_numpy(x.transpose(2, 0, 1).copy())


class HeatmapDataset(Dataset):
    """task = 'board' (21 Kanäle) oder 'darts' (1 Kanal: Spitzen)."""

    def __init__(self, records: list[dict], task: str, input_size: int = 512, stride: int = 4,
                 sigma: float = 1.5, augment: bool = False):
        assert task in ("board", "darts")
        self.records, self.task, self.size, self.stride, self.sigma, self.augment = records, task, input_size, stride, sigma, augment

    def __len__(self) -> int:
        return len(self.records)

    def __getitem__(self, i: int):
        rec = self.records[i]
        img = cv2.cvtColor(cv2.imread(str(Path(rec["_root"]) / rec["image"])), cv2.COLOR_BGR2RGB)
        h, w = img.shape[:2]
        kps = complete_keypoints(rec)
        if kps is None:
            kps = np.full((board.NUM_BOARD_CHANNELS, 2), np.nan)
        tips = np.array(rec.get("tips", []), dtype=np.float64).reshape(-1, 2)

        if self.augment:
            hmat = random_homography(w, h, strength=0.12)
            img = cv2.warpPerspective(img, hmat, (w, h), borderMode=cv2.BORDER_CONSTANT)
            kps = board.apply_h(hmat, kps) if np.isfinite(kps).all() else kps
            tips = board.apply_h(hmat, tips) if len(tips) else tips
            img = photometric(img)

        img, s, ox, oy = letterbox(img, self.size)
        kps = kps * s + [ox, oy]
        tips = tips * s + [ox, oy] if len(tips) else tips

        hm_size = self.size // self.stride
        if self.task == "board":
            target = np.stack([render_heatmap(kps[c:c + 1], hm_size, self.stride, self.sigma)
                               for c in range(board.NUM_BOARD_CHANNELS)])
        else:
            target = render_heatmap(tips, hm_size, self.stride, self.sigma)[None]
        return to_tensor(img), torch.from_numpy(target), {"image": rec["image"]}


class RefinerDataset(Dataset):
    """Ausschnitte (crop_px im Original) um jede Spitze, zufällig versetzt; Ziel: 48×48-Heatmap."""

    def __init__(self, records: list[dict], crop_px: int = 96, input_size: int = 96, stride: int = 2,
                 max_offset: float = 24, sigma: float = 1.2, augment: bool = False):
        self.items = [(r, t) for r in records for t in r.get("tips", [])]
        self.crop, self.size, self.stride, self.max_offset, self.sigma, self.augment = crop_px, input_size, stride, max_offset, sigma, augment

    def __len__(self) -> int:
        return len(self.items)

    def __getitem__(self, i: int):
        rec, (tx, ty) = self.items[i]
        img = cv2.cvtColor(cv2.imread(str(Path(rec["_root"]) / rec["image"])), cv2.COLOR_BGR2RGB)
        off = np.random.uniform(-self.max_offset, self.max_offset, 2) if self.augment else np.zeros(2)
        cx, cy = tx + off[0], ty + off[1]
        x0, y0 = int(round(cx - self.crop / 2)), int(round(cy - self.crop / 2))
        padded = cv2.copyMakeBorder(img, self.crop, self.crop, self.crop, self.crop, cv2.BORDER_CONSTANT)
        crop = padded[y0 + self.crop:y0 + 2 * self.crop, x0 + self.crop:x0 + 2 * self.crop]
        if self.augment:
            crop = photometric(crop)
        scale = self.size / self.crop
        crop = cv2.resize(crop, (self.size, self.size), interpolation=cv2.INTER_AREA)
        local = np.array([[(tx - x0) * scale, (ty - y0) * scale]])
        target = render_heatmap(local, self.size // self.stride, self.stride, self.sigma)[None]
        return to_tensor(crop), torch.from_numpy(target), {"image": rec["image"]}
