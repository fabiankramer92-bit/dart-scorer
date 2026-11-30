"""Training der drei Modelle.

  python train.py --task board  --labels data/deepdarts/labels.jsonl data/own/labels.jsonl --splits data/splits.json --out runs/board
  python train.py --task darts  ...  --out runs/darts
  python train.py --task refine ...  --out runs/refine

Validierung erfolgt ausschließlich auf dem gruppierten `val`-Split (siehe split.py).
"""
from __future__ import annotations

import argparse
import math
import time
from pathlib import Path

import torch
from torch.utils.data import DataLoader
from tqdm import tqdm

import dataset as ds
import model as mdl


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--task", choices=["board", "darts", "refine"], required=True)
    ap.add_argument("--labels", nargs="+", required=True)
    ap.add_argument("--splits", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--epochs", type=int, default=60)
    ap.add_argument("--batch", type=int, default=16)
    ap.add_argument("--lr", type=float, default=2e-3)
    ap.add_argument("--workers", type=int, default=6)
    ap.add_argument("--resume", default=None)
    a = ap.parse_args()

    device = "cuda" if torch.cuda.is_available() else "mps" if torch.backends.mps.is_available() else "cpu"
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)

    train_recs = ds.load_records(a.labels, a.splits, "train")
    val_recs = ds.load_records(a.labels, a.splits, "val")
    if a.task == "refine":
        train_set, val_set = ds.RefinerDataset(train_recs, augment=True), ds.RefinerDataset(val_recs)
    else:
        train_set = ds.HeatmapDataset(train_recs, a.task, augment=True)
        val_set = ds.HeatmapDataset(val_recs, a.task)
    print(f"[{a.task}] train={len(train_set)} val={len(val_set)} device={device}")

    tl = DataLoader(train_set, a.batch, shuffle=True, num_workers=a.workers, drop_last=True, persistent_workers=a.workers > 0)
    vl = DataLoader(val_set, a.batch, shuffle=False, num_workers=a.workers)

    net = mdl.build(a.task).to(device)
    if a.resume:
        net.load_state_dict(torch.load(a.resume, map_location=device))
    opt = torch.optim.AdamW(net.parameters(), lr=a.lr, weight_decay=1e-4)
    steps = a.epochs * len(tl)
    sched = torch.optim.lr_scheduler.LambdaLR(opt, lambda s: min(1.0, s / 500) * 0.5 * (1 + math.cos(math.pi * s / steps)))

    best = float("inf")
    for epoch in range(a.epochs):
        net.train()
        t0, total = time.time(), 0.0
        for x, y, _ in tqdm(tl, desc=f"epoch {epoch}", leave=False):
            x, y = x.to(device), y.to(device)
            loss = mdl.focal_heatmap_loss(net(x), y)
            opt.zero_grad(set_to_none=True)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(net.parameters(), 5.0)
            opt.step()
            sched.step()
            total += loss.item()

        net.eval()
        vloss, n = 0.0, 0
        with torch.no_grad():
            for x, y, _ in vl:
                vloss += mdl.focal_heatmap_loss(net(x.to(device)), y.to(device)).item() * len(x)
                n += len(x)
        vloss /= max(1, n)
        print(f"epoch {epoch}: train {total / len(tl):.4f}  val {vloss:.4f}  ({time.time() - t0:.0f}s)")
        torch.save(net.state_dict(), out / "last.pt")
        if vloss < best:
            best = vloss
            torch.save(net.state_dict(), out / "best.pt")
    print(f"fertig – bestes Val-Loss {best:.4f} → {out / 'best.pt'}")


if __name__ == "__main__":
    main()
