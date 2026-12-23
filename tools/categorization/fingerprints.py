"""Content fingerprints of the shipped model and seed dictionary (spec 033, D-8).

`embed_seeds.py` writes them into `seed_embeddings.json`. Run this file directly to refresh only
the two fingerprints in the existing asset, without re-embedding (no third-party packages needed).
"""
from __future__ import annotations

import hashlib
import json
import os

_ASSETS = os.path.abspath(
    os.path.join(os.path.dirname(__file__), "..", "..", "src", "FoodManager.Flutter", "assets")
)


def model_sha(model_path: str) -> str:
    with open(model_path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()[:12]


def seed_sha(labels: list, items: list) -> str:
    canonical = json.dumps(
        {"labels": labels, "items": [{"name": i["name"], "label": i["label"]} for i in items]},
        sort_keys=True,
        separators=(",", ":"),
        ensure_ascii=False,
    )
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()[:12]


def main() -> int:
    path = os.path.join(_ASSETS, "data", "seed_embeddings.json")
    with open(path, "r", encoding="utf-8") as f:
        asset = json.load(f)
    asset["modelSha"] = model_sha(os.path.join(_ASSETS, "model", "model.onnx"))
    asset["seedSha"] = seed_sha(asset["labels"], asset["items"])
    with open(path, "w", encoding="utf-8") as f:
        json.dump(asset, f)
    print(f"modelSha={asset['modelSha']} seedSha={asset['seedSha']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
