# Trainings- und Testpipeline

Ziel: drei kleine, lizenzrechtlich unproblematische Heatmap-Modelle, die auf der Neural Engine laufen.

| Modell | Datei | Eingang | Ausgang |
|---|---|---|---|
| Board-Keypoints | `BoardKeypoints.mlpackage` | 512×512 (Letterbox) | 21 Heatmaps (20 Referenzpunkte + Bull), Stride 4 |
| Pfeilspitzen grob | `DartDetector.mlpackage` | 512×512 (Letterbox) | 1 Heatmap, Stride 4 |
| Spitzen-Refiner | `TipRefiner.mlpackage` | 96×96 Ausschnitt in Originalauflösung | 1 Heatmap, Stride 2 |

## Ablauf

```bash
pip install -r requirements.txt
python board.py                                   # Selbsttest der Geometrie (muss "OK" ausgeben)

# 1) Daten zusammenführen
python import_deepdarts.py --pkl deepdarts/labels.pkl --images deepdarts/cropped_images/800 \
    --out data/deepdarts/labels.jsonl --preview 10   # preview/ VISUELL PRÜFEN (Punktreihenfolge!)
#    + eigene Aufnahmen: Export aus dem Testmodus der App (ZIP mit images/ + labels.jsonl)

# 2) Gruppierter Split (keine Session in Training UND Test)
python split.py --labels data/deepdarts/labels.jsonl data/own/labels.jsonl \
    --out data/splits.json --holdout-board my-board-2

# 3) Training
python train.py --task board  --labels data/*/labels.jsonl --splits data/splits.json --out runs/board
python train.py --task darts  --labels data/*/labels.jsonl --splits data/splits.json --out runs/darts
python train.py --task refine --labels data/*/labels.jsonl --splits data/splits.json --out runs/refine

# 4) Auswertung – getrennt für "test" (ungesehene Sessions) und "test_unseen_board" (ungesehene Scheibe)
python evaluate.py --labels data/*/labels.jsonl --splits data/splits.json --part test \
    --board runs/board/best.pt --darts runs/darts/best.pt --refine runs/refine/best.pt
python evaluate.py ... --part test_unseen_board

# 5) Export (auf macOS, für die Plausibilitätsprüfung PyTorch ↔ Core ML)
python export_coreml.py --task board  --ckpt runs/board/best.pt  --out ../AIModels/Models/BoardKeypoints.mlpackage
python export_coreml.py --task darts  --ckpt runs/darts/best.pt  --out ../AIModels/Models/DartDetector.mlpackage
python export_coreml.py --task refine --ckpt runs/refine/best.pt --out ../AIModels/Models/TipRefiner.mlpackage
```

## Warum gruppierter Split?

Bilder derselben Session (gleiche Scheibe, Licht, Kameraposition, oft dieselben steckenden Pfeile) sind
nahezu Duplikate. Ein zufälliger Split pro Bild misst dann Auswendiglernen statt Generalisierung.
`split.py` teilt deshalb nach `(board, session)` und bricht mit Fehler ab, wenn eine Gruppe in mehreren
Teilen landet. `--holdout-board` hält eine komplette Scheibe/Umgebung zurück – das ist die ehrlichste
Messung für „neue Wohnung, neue Kameraposition“.

## Freie Kamerapositionierung

DeepDarts d1 ist überwiegend frontal aufgenommen. Damit die App jede Kameraposition verkraftet, erzeugt
`dataset.py` beim Training zufällige Perspektiven (Homographie-Augmentation inkl. Rotation/Skalierung)
sowie Licht-, Unschärfe- und Rauschvarianten. Entscheidend bleiben aber **eigene Aufnahmen aus vielen
Positionen** (Ziel: ≥ 30 Sessions, ≥ 5 Scheiben/Umgebungen, ≥ 3 000 Bilder).

## Status

Der Code ist geschrieben, aber in dieser Umgebung **nicht ausgeführt** worden (kein Python verfügbar).
Vor dem ersten Lauf: `python board.py` und die `--preview`-Bilder des Imports prüfen.
