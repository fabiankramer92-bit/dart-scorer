"""Export nach Core ML (.mlpackage, ML Program, FP16).

Die ImageNet-Normalisierung und das Sigmoid werden in das Modell eingebettet, damit die App
Vision-Pixelpuffer direkt übergeben kann und Heatmaps im Bereich [0, 1] erhält.

  python export_coreml.py --task board  --ckpt runs/board/best.pt  --out ../AIModels/Models/BoardKeypoints.mlpackage
  python export_coreml.py --task darts  --ckpt runs/darts/best.pt  --out ../AIModels/Models/DartDetector.mlpackage
  python export_coreml.py --task refine --ckpt runs/refine/best.pt --out ../AIModels/Models/TipRefiner.mlpackage
"""
from __future__ import annotations

import argparse

import coremltools as ct
import numpy as np
import torch
import torch.nn as nn

import dataset as ds
import model as mdl


class Deployable(nn.Module):
    def __init__(self, net: nn.Module):
        super().__init__()
        self.net = net
        self.register_buffer("mean", torch.tensor(ds.IMAGENET_MEAN).view(1, 3, 1, 1))
        self.register_buffer("std", torch.tensor(ds.IMAGENET_STD).view(1, 3, 1, 1))

    def forward(self, x):            # x: RGB in [0, 1]
        return torch.sigmoid(self.net((x - self.mean) / self.std))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--task", choices=["board", "darts", "refine"], required=True)
    ap.add_argument("--ckpt", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()

    size = 96 if a.task == "refine" else 512
    out_name = "heatmap" if a.task == "refine" else "heatmaps"

    net = mdl.build(a.task, pretrained=False)
    net.load_state_dict(torch.load(a.ckpt, map_location="cpu"))
    m = Deployable(net).eval()
    example = torch.rand(1, 3, size, size)
    traced = torch.jit.trace(m, example)

    mlmodel = ct.convert(
        traced,
        inputs=[ct.ImageType(name="image", shape=example.shape, scale=1 / 255.0, color_layout=ct.colorlayout.RGB)],
        outputs=[ct.TensorType(name=out_name, dtype=np.float16)],
        convert_to="mlprogram",
        compute_precision=ct.precision.FLOAT16,
        minimum_deployment_target=ct.target.iOS17,
    )
    mlmodel.short_description = {
        "board": "Dartscheiben-Referenzpunkte (20 Draht/Double-Schnittpunkte + Bull) als Heatmaps",
        "darts": "Pfeilspitzen (grob) als Heatmap",
        "refine": "Subpixel-Verfeinerung der Pfeilspitze im 96×96-Ausschnitt",
    }[a.task]
    mlmodel.save(a.out)

    # Plausibilitätsprüfung: PyTorch vs. Core ML (nur auf macOS ausführbar)
    try:
        from PIL import Image
        img = (np.random.rand(size, size, 3) * 255).astype(np.uint8)
        ref = m(torch.from_numpy(img.astype(np.float32) / 255).permute(2, 0, 1)[None]).detach().numpy()
        pred = mlmodel.predict({"image": Image.fromarray(img)})[out_name]
        print(f"max. Abweichung PyTorch/Core ML: {np.abs(ref - pred).max():.4f}")
    except Exception as e:  # noqa: BLE001
        print(f"(Vergleich übersprungen: {e})")
    print(f"gespeichert: {a.out}")


if __name__ == "__main__":
    main()
