"""End-to-End-Auswertung auf einem gruppierten Test-Split.

Gleiche Kette wie in der App: Board-Keypoints → Homographie (RANSAC) → Spitzen → Refiner → Punkte.
Metriken:
  PCS               Anteil Bilder mit korrekter Gesamtpunktzahl (vergleichbar mit DeepDarts)
  segment_acc       Anteil korrekt erkannter Felder je Pfeil
  mean/p95 error    Lagefehler der Spitze in mm (über die GT-Homographie)
  miss / fp         nicht erkannte Pfeile / Fehldetektionen

  python evaluate.py --labels ... --splits data/splits.json --part test \
      --board runs/board/best.pt --darts runs/darts/best.pt --refine runs/refine/best.pt
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import cv2
import numpy as np
import torch

import board
import dataset as ds
import model as mdl


def decode(hm: np.ndarray, stride: float, thr: float, k: int) -> list[tuple[float, float, float]]:
    """Peaks (x, y, score) in Eingabepixeln – entspricht HeatmapDecoder.swift (3×3-NMS, 5×5-Schwerpunkt)."""
    pooled = cv2.dilate(hm, np.ones((3, 3), np.uint8))
    ys, xs = np.where((hm >= pooled) & (hm >= thr))
    order = np.argsort(-hm[ys, xs])[:k]
    out = []
    for y, x in zip(ys[order], xs[order]):
        y0, y1, x0, x1 = max(0, y - 2), min(hm.shape[0], y + 3), max(0, x - 2), min(hm.shape[1], x + 3)
        win = hm[y0:y1, x0:x1]
        gy, gx = np.mgrid[y0:y1, x0:x1]
        w = win.sum()
        cx, cy = (gx * win).sum() / w, (gy * win).sum() / w
        out.append(((cx + 0.5) * stride, (cy + 0.5) * stride, float(hm[y, x])))
    return out


class Pipeline:
    def __init__(self, board_ckpt: str, darts_ckpt: str, refine_ckpt: str | None, device: str):
        self.device = device
        self.board = self._load("board", board_ckpt)
        self.darts = self._load("darts", darts_ckpt)
        self.refine = self._load("refine", refine_ckpt) if refine_ckpt else None

    def _load(self, task: str, ckpt: str):
        net = mdl.build(task, pretrained=False)
        net.load_state_dict(torch.load(ckpt, map_location=self.device))
        return net.to(self.device).eval()

    @torch.no_grad()
    def heatmaps(self, net, img: np.ndarray) -> np.ndarray:
        x = ds.to_tensor(img)[None].to(self.device)
        return torch.sigmoid(net(x))[0].cpu().numpy()

    def run(self, img_rgb: np.ndarray):
        h, w = img_rgb.shape[:2]
        lb, s, ox, oy = ds.letterbox(img_rgb, 512)
        to_img = lambda p: ((p[0] - ox) / s, (p[1] - oy) / s)

        hms = self.heatmaps(self.board, lb)
        src, dst = [], []
        for c in range(board.NUM_REF_POINTS):
            pk = decode(hms[c], 4, 0.3, 1)
            if pk:
                src.append(to_img(pk[0]))
                dst.append(board.ref_point_board(c))
        if len(src) < 4:
            return None, []
        H, _ = cv2.findHomography(np.array(src), np.array(dst), cv2.RANSAC, 4.0)
        if H is None:
            return None, []

        tips = [to_img(p) + (p[2],) for p in decode(self.heatmaps(self.darts, lb)[0], 4, 0.25, 6)]
        if self.refine:
            refined = []
            for tx, ty, sc in tips:
                x0, y0 = int(round(tx - 48)), int(round(ty - 48))
                pad = cv2.copyMakeBorder(img_rgb, 96, 96, 96, 96, cv2.BORDER_CONSTANT)
                crop = pad[y0 + 96:y0 + 192, x0 + 96:x0 + 192]
                pk = decode(self.heatmaps(self.refine, crop)[0], 2, 0.1, 1)
                refined.append((x0 + pk[0][0], y0 + pk[0][1], (sc * pk[0][2]) ** 0.5) if pk else (tx, ty, sc))
            tips = refined
        return H, tips


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--labels", nargs="+", required=True)
    ap.add_argument("--splits", required=True)
    ap.add_argument("--part", default="test")
    ap.add_argument("--board", required=True)
    ap.add_argument("--darts", required=True)
    ap.add_argument("--refine", default=None)
    ap.add_argument("--report", default="eval_report.json")
    a = ap.parse_args()

    device = "cuda" if torch.cuda.is_available() else "cpu"
    pipe = Pipeline(a.board, a.darts, a.refine, device)
    recs = ds.load_records(a.labels, a.splits, a.part)

    pcs = n_imgs = n_darts = seg_ok = miss = fp = cal_fail = 0
    errors: list[float] = []
    for r in recs:
        img = cv2.cvtColor(cv2.imread(str(Path(r["_root"]) / r["image"])), cv2.COLOR_BGR2RGB)
        gt_kps = ds.complete_keypoints(r)
        if gt_kps is None:
            continue
        gt_H, _ = cv2.findHomography(gt_kps[:20], board.all_board_keypoints()[:20], 0)
        gt_tips = board.apply_h(gt_H, np.array(r.get("tips", []), dtype=np.float64).reshape(-1, 2))
        gt_scores = [board.segment(*p) for p in gt_tips]
        n_imgs += 1
        n_darts += len(gt_tips)

        H, tips = pipe.run(img)
        if H is None:
            cal_fail += 1
            miss += len(gt_tips)
            continue
        pred_board = board.apply_h(H, np.array([t[:2] for t in tips]).reshape(-1, 2)) if tips else np.zeros((0, 2))
        pred_scores = [board.segment(*p) for p in pred_board]

        used = set()
        for g, gs in zip(gt_tips, gt_scores):
            d = [np.linalg.norm(p - g) if j not in used else np.inf for j, p in enumerate(pred_board)]
            j = int(np.argmin(d)) if d else -1
            if j < 0 or d[j] > 12:
                miss += 1
                continue
            used.add(j)
            errors.append(float(d[j]))
            seg_ok += pred_scores[j][0] == gs[0]
        fp += len(pred_board) - len(used)
        pcs += sum(s[1] for s in pred_scores) == sum(s[1] for s in gt_scores) and len(pred_scores) == len(gt_scores)

    rep = {
        "part": a.part, "images": n_imgs, "darts": n_darts,
        "PCS": pcs / max(1, n_imgs),
        "segment_acc": seg_ok / max(1, n_darts),
        "mean_error_mm": float(np.mean(errors)) if errors else None,
        "p95_error_mm": float(np.percentile(errors, 95)) if errors else None,
        "missed": miss, "false_positives": fp, "calibration_failures": cal_fail,
    }
    Path(a.report).write_text(json.dumps(rep, indent=2), encoding="utf-8")
    print(json.dumps(rep, indent=2))


if __name__ == "__main__":
    main()
