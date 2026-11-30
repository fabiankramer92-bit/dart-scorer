"""Gruppierter Datensatz-Split.

Problem: Aufeinanderfolgende Aufnahmen derselben Spielsituation sind fast identisch
(gleiche Scheibe, gleiches Licht, gleiche Kameraposition, teils dieselben Pfeile).
Ein zufälliger Split pro Bild würde die Testgenauigkeit massiv überschätzen.

Lösung: Split nach Gruppen = (board, session). Alle Bilder einer Gruppe landen in genau
einem Teil. Zusätzlich kann eine komplette Scheibe/Umgebung als „ungesehen“ zurückgehalten
werden (--holdout-board), um die Generalisierung auf neue Aufstellungen zu messen.

Aufruf:
  python split.py --labels data/labels.jsonl --out data/splits.json --val 0.15 --test 0.15 --seed 7
"""
from __future__ import annotations

import argparse
import hashlib
import json
from collections import defaultdict
from pathlib import Path


def group_key(rec: dict) -> str:
    return f"{rec.get('board', 'board?')}::{rec.get('session', 'session?')}"


def stable_fraction(key: str, seed: int) -> float:
    """Deterministische Pseudo-Zufallszahl in [0,1) je Gruppe (unabhängig von der Reihenfolge)."""
    h = hashlib.sha256(f"{seed}:{key}".encode()).hexdigest()
    return int(h[:12], 16) / float(16**12)


def make_split(records: list[dict], val: float, test: float, seed: int, holdout_boards: set[str]) -> dict[str, list[str]]:
    groups: dict[str, list[str]] = defaultdict(list)
    for r in records:
        groups[group_key(r)].append(r["image"])

    split: dict[str, list[str]] = {"train": [], "val": [], "test": [], "test_unseen_board": []}
    for key, images in sorted(groups.items()):
        board = key.split("::")[0]
        if board in holdout_boards:
            split["test_unseen_board"] += images
            continue
        f = stable_fraction(key, seed)
        part = "test" if f < test else "val" if f < test + val else "train"
        split[part] += images
    return split


def check_leakage(records: list[dict], split: dict[str, list[str]]) -> None:
    part_of = {img: p for p, imgs in split.items() for img in imgs}
    parts_per_group: dict[str, set[str]] = defaultdict(set)
    for r in records:
        parts_per_group[group_key(r)].add(part_of[r["image"]])
    leaks = {g: p for g, p in parts_per_group.items() if len(p) > 1}
    if leaks:
        raise SystemExit(f"Datenleck: Gruppen in mehreren Splits: {list(leaks)[:5]}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--labels", required=True, nargs="+")
    ap.add_argument("--out", required=True)
    ap.add_argument("--val", type=float, default=0.15)
    ap.add_argument("--test", type=float, default=0.15)
    ap.add_argument("--seed", type=int, default=7)
    ap.add_argument("--holdout-board", action="append", default=[])
    a = ap.parse_args()

    records = []
    for path in a.labels:
        records += [json.loads(l) for l in Path(path).read_text(encoding="utf-8").splitlines() if l.strip()]
    split = make_split(records, a.val, a.test, a.seed, set(a.holdout_board))
    check_leakage(records, split)
    Path(a.out).write_text(json.dumps(split, indent=1), encoding="utf-8")
    n_groups = len({group_key(r) for r in records})
    print(f"{len(records)} Bilder in {n_groups} Gruppen → " + ", ".join(f"{k}: {len(v)}" for k, v in split.items()))


if __name__ == "__main__":
    main()
