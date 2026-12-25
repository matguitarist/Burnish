#!/usr/bin/env -S uv run --python 3.12 --script
# /// script
# requires-python = ">=3.11,<3.13"
# dependencies = ["torch==2.7.0", "coremltools==9.0", "numpy<2.4"]
# ///
"""Converts Real-ESRGAN's models (BSD-3-Clause) from their original weights to Models/<name>.mlpackage.

Usage: tools/convert_model.py <Clean or CleanDrawings> [work folder]
Writes the Core ML package, then compares it with PyTorch on five tiles: at most 1 level in 255 apart
on average, printed as CONVERT PASS or FAIL.
"""
import hashlib, subprocess, sys
from pathlib import Path

import coremltools as ct
import numpy as np
import torch
from torch import nn
from torch.nn import functional as F

BASE = "https://github.com/xinntao/Real-ESRGAN/releases/download/"
# Weights, their SHA-256, how many blocks, and what the model is for.
MODELS = {
    "Clean": ("v0.1.0/RealESRGAN_x4plus.pth", "4fa0d38905f75ac06eb49a7951b426670021be3018265fd191d2125df9d682f1", 23, "x4plus, for photos"),
    "CleanDrawings": ("v0.2.2.4/RealESRGAN_x4plus_anime_6B.pth", "f872d837d3c90ed2e05227bed711af5671a6fd1c9f7d7e91c911a61f155e99da", 6, "x4plus anime 6B, for drawings"),
}
TILE = 256


class Dense(nn.Module):
    def __init__(self, nf=64, gc=32):
        super().__init__()
        for i in range(5):
            setattr(self, f"conv{i + 1}", nn.Conv2d(nf + i * gc, gc if i < 4 else nf, 3, 1, 1))

    def forward(self, x):
        parts = [x]
        for i in range(4):
            parts.append(F.leaky_relu(getattr(self, f"conv{i + 1}")(torch.cat(parts, 1)), 0.2))
        return self.conv5(torch.cat(parts, 1)) * 0.2 + x


class RRDB(nn.Module):
    def __init__(self):
        super().__init__()
        self.rdb1, self.rdb2, self.rdb3 = Dense(), Dense(), Dense()

    def forward(self, x):
        return self.rdb3(self.rdb2(self.rdb1(x))) * 0.2 + x


class RRDBNet(nn.Module):
    def __init__(self, blocks=23, nf=64):
        super().__init__()
        self.conv_first = nn.Conv2d(3, nf, 3, 1, 1)
        self.body = nn.Sequential(*[RRDB() for _ in range(blocks)])
        for name in ("conv_body", "conv_up1", "conv_up2", "conv_hr"):
            setattr(self, name, nn.Conv2d(nf, nf, 3, 1, 1))
        self.conv_last = nn.Conv2d(nf, 3, 3, 1, 1)

    def forward(self, x):
        up = lambda t: F.interpolate(t, scale_factor=2, mode="nearest")
        f = self.conv_first(x)
        f = f + self.conv_body(self.body(f))
        f = F.leaky_relu(self.conv_up1(up(f)), 0.2)
        f = F.leaky_relu(self.conv_up2(up(f)), 0.2)
        return self.conv_last(F.leaky_relu(self.conv_hr(f), 0.2)).clamp(0, 1)


def main():
    repo = Path(__file__).resolve().parent.parent
    if len(sys.argv) < 2 or sys.argv[1] not in MODELS:
        sys.exit(__doc__)
    name = sys.argv[1]
    source, sha256, blocks, use = MODELS[name]
    work = Path(sys.argv[2]) if len(sys.argv) > 2 else Path("/tmp/burnish-convert")
    work.mkdir(parents=True, exist_ok=True)
    weights = work / Path(source).name
    if not weights.exists():
        subprocess.run(["curl", "-fsSL", "-o", str(weights), BASE + source], check=True)
    digest = hashlib.sha256(weights.read_bytes()).hexdigest()
    if digest != sha256:
        sys.exit(f"the weights don't match: {digest}")
    net = RRDBNet(blocks).eval()
    net.load_state_dict(torch.load(weights, map_location="cpu", weights_only=True)["params_ema"], strict=True)

    example = torch.rand(1, 3, TILE, TILE)
    with torch.no_grad():
        traced = torch.jit.trace(net, example)
    model = ct.convert(
        traced, convert_to="mlprogram", minimum_deployment_target=ct.target.macOS15,
        compute_precision=ct.precision.FLOAT16,
        inputs=[ct.TensorType("input", shape=example.shape, dtype=np.float16)],
        outputs=[ct.TensorType("output", dtype=np.float16)])
    model.author = "Xintao Wang et al. (Real-ESRGAN), converted for Burnish"
    model.license = "BSD-3-Clause"
    model.short_description = f"Real-ESRGAN {use}: 256 px tiles in, 1024 px out, RGB from 0 to 1."
    out = repo / "Models" / f"{name}.mlpackage"
    model.save(str(out))

    rng = np.random.default_rng(7)
    y, x = np.mgrid[0:TILE, 0:TILE] / (TILE - 1)
    base = np.stack([x, y, (x + y) / 2])
    waves = np.stack([np.sin(x * k) * np.cos(y * k) for k in (20, 33, 51)]) / 2 + 0.5
    tiles = [base, waves, (np.indices((TILE, TILE)).sum(0) // 16 % 2)[None].repeat(3, 0) * 0.8 + 0.1,
             np.clip(base + rng.normal(0, 0.05, base.shape), 0, 1), np.clip(waves + rng.normal(0, 0.04, waves.shape), 0, 1)]
    worst = 0
    for tile in tiles:
        t = tile[None].astype(np.float32)
        with torch.no_grad():
            want = net(torch.from_numpy(t)).numpy()
        got = model.predict({"input": t.astype(np.float16)})["output"]
        diff = np.abs(want - got) * 255
        worst = max(worst, float(diff.mean()))
        print(f"mean {diff.mean():.3f}  max {diff.max():.2f} levels")
    print("CONVERT PASS" if worst <= 1 else "CONVERT FAIL")
    sys.exit(0 if worst <= 1 else 1)


main()
