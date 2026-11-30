"""Konvertiert die DeepDarts-Labels (labels.pkl, IEEE DataPort, CC BY 4.0) ins eigene Format.

Erwartetes DeepDarts-Format (pandas DataFrame) – vor dem ersten Training mit --preview prüfen:
  img_folder : Ordnername = Aufnahmesession (→ Gruppierungsschlüssel für den Split)
  img_name   : Dateiname
  xy         : Liste normierter [x, y] im (zugeschnittenen) Bild; die ersten 4 Einträge sind die
               Kalibrierpunkte (5|20, 13|6, 17|3, 8|11), alle weiteren die Pfeilspitzen.

Hinweis: Nur die Daten werden genutzt, kein DeepDarts-Code (das Repository hat keine Lizenzdatei).
Quellenangabe gemäß CC BY 4.0: McNally et al., „DeepDarts: Modeling Keypoints as Objects for
Automatic Scorekeeping in Darts using a Single Camera“, CVSports 2021; DOI 10.21227/05e7-xs69.

  python import_deepdarts.py --pkl deepdarts/labels.pkl --images deepdarts/cropped_images/800 \
      --out data/deepdarts/labels.jsonl [--preview 10]
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path

import cv2
import pandas as pd

import board


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pkl", required=True)
    ap.add_argument("--images", required=True, help="Ordner mit <img_folder>/<img_name>")
    ap.add_argument("--out", required=True)
    ap.add_argument("--board-tag", default=None, help="Standard: d1/d2 aus dem Ordnernamen")
    ap.add_argument("--preview", type=int, default=0, help="N Bilder mit eingezeichneten Labels nach preview/ schreiben")
    a = ap.parse_args()

    df = pd.read_pickle(a.pkl)
    out = Path(a.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    img_root = Path(a.images)
    rel_root = Path(os.path.relpath(img_root, out.parent))

    n = skipped = 0
    with out.open("w", encoding="utf-8") as f:
        for _, row in df.iterrows():
            path = img_root / row["img_folder"] / row["img_name"]
            img = cv2.imread(str(path))
            if img is None:
                skipped += 1
                continue
            h, w = img.shape[:2]
            xy = [(float(p[0]) * w, float(p[1]) * h) for p in row["xy"]]
            if len(xy) < 4:
                skipped += 1
                continue
            cal, tips = xy[:4], xy[4:]
            folder = str(row["img_folder"])
            rec = {
                "image": str(rel_root / folder / row["img_name"]).replace("\\", "/"),
                "width": w, "height": h,
                "session": folder,
                "board": a.board_tag or folder.split("_")[0],
                "keypoints": [[rid, x, y] for rid, (x, y) in zip(board.DEEPDARTS_REF_IDS, cal)],
                "tips": [[x, y] for x, y in tips],
                "source": "deepdarts",
            }
            f.write(json.dumps(rec) + "\n")

            if n < a.preview:
                pv = Path("preview")
                pv.mkdir(exist_ok=True)
                for rid, (x, y) in zip(board.DEEPDARTS_REF_IDS, cal):
                    cv2.circle(img, (int(x), int(y)), 6, (255, 255, 0), 2)
                    cv2.putText(img, str(rid), (int(x) + 8, int(y)), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (255, 255, 0), 2)
                for x, y in tips:
                    cv2.circle(img, (int(x), int(y)), 6, (0, 0, 255), 2)
                cv2.imwrite(str(pv / f"{n:03d}.jpg"), img)
            n += 1
    print(f"{n} Bilder konvertiert, {skipped} übersprungen → {out}")
    if a.preview:
        print("Bitte preview/ prüfen: ID 0 muss zwischen 5 und 20 liegen, ID 5 zwischen 13 und 6, usw.")


if __name__ == "__main__":
    main()
