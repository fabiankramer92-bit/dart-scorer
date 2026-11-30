# Core-ML-Modelle

Hier gehören die exportierten Modelle hin (werden von Xcode beim Build zu `.mlmodelc` kompiliert):

- `BoardKeypoints.mlpackage`
- `DartDetector.mlpackage`
- `TipRefiner.mlpackage`

Erzeugen mit der Trainingspipeline (siehe `ML/README.md`):

```
python ML/export_coreml.py --task board  --ckpt runs/board/best.pt   --out AIModels/Models/BoardKeypoints.mlpackage
python ML/export_coreml.py --task darts  --ckpt runs/darts/best.pt   --out AIModels/Models/DartDetector.mlpackage
python ML/export_coreml.py --task refine --ckpt runs/refine/best.pt  --out AIModels/Models/TipRefiner.mlpackage
```

Fehlen die Modelle, startet die App trotzdem: Die Kamera-Erkennung ist dann deaktiviert und es steht
nur die manuelle Eingabe zur Verfügung (`ModelLoadError.missing`).
