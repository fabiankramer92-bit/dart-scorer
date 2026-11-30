"""Dartscheiben-Geometrie und Punkteberechnung – exakte Spiegelung von Core/Sources/DartScoring.

Koordinaten: mm, Ursprung Bull, +x rechts, +y oben (Richtung 20).
Winkel: im Uhrzeigersinn ab 12 Uhr.
"""
from __future__ import annotations

import math

import numpy as np

INNER_BULL = 6.35
OUTER_BULL = 15.9
TRIPLE_IN, TRIPLE_OUT = 99.0, 107.0
DOUBLE_IN, DOUBLE_OUT = 162.0, 170.0

SEGMENT_ORDER = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5]
WIRE_ANGLES = [i * 18.0 - 9.0 for i in range(20)]

NUM_REF_POINTS = 20          # Kanäle 0..19
BULL_CHANNEL = 20            # Kanal 20
NUM_BOARD_CHANNELS = 21

# DeepDarts-Kalibrierpunkte 5|20, 13|6, 17|3, 8|11  →  Referenz-IDs
DEEPDARTS_REF_IDS = [0, 5, 10, 15]


def polar(radius: float, angle_deg: float) -> tuple[float, float]:
    a = math.radians(angle_deg)
    return radius * math.sin(a), radius * math.cos(a)


def ref_point_board(i: int) -> tuple[float, float]:
    return polar(DOUBLE_OUT, WIRE_ANGLES[i])


def all_board_keypoints() -> np.ndarray:
    """(21, 2): 20 Referenzpunkte + Bull."""
    pts = [ref_point_board(i) for i in range(NUM_REF_POINTS)] + [(0.0, 0.0)]
    return np.array(pts, dtype=np.float64)


def segment(x: float, y: float) -> tuple[str, int]:
    """Liefert (Code, Punkte), z. B. ('T20', 60)."""
    r = math.hypot(x, y)
    if r <= INNER_BULL:
        return "Bull", 50
    if r <= OUTER_BULL:
        return "25", 25
    if r > DOUBLE_OUT:
        return "Miss", 0
    ang = math.degrees(math.atan2(x, y)) % 360.0
    idx = int(((ang + 9.0) % 360.0) // 18.0) % 20
    n = SEGMENT_ORDER[idx]
    if r >= DOUBLE_IN:
        return f"D{n}", 2 * n
    if TRIPLE_IN <= r <= TRIPLE_OUT:
        return f"T{n}", 3 * n
    return f"S{n}", n


def apply_h(h: np.ndarray, pts: np.ndarray) -> np.ndarray:
    pts = np.asarray(pts, dtype=np.float64).reshape(-1, 2)
    hom = np.concatenate([pts, np.ones((len(pts), 1))], axis=1) @ h.T
    return hom[:, :2] / hom[:, 2:3]


def _selftest() -> None:
    assert segment(0, 0) == ("Bull", 50)
    assert segment(*polar(103, 0)) == ("T20", 60)
    assert segment(*polar(166, 90)) == ("D6", 12)
    assert segment(*polar(60, 351)) == ("S20", 20)
    assert segment(*polar(60, 350.9)) == ("S5", 5)
    assert segment(*polar(171, 0)) == ("Miss", 0)


if __name__ == "__main__":
    _selftest()
    print("board.py OK")
