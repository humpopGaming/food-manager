"""Generates src/FoodManager.Flutter/assets/data/seed_embeddings.json from
tools/categorization/seed_grocery_items.json.

Usage:
    python tools/categorization/embed_seeds.py

Must run AFTER the model has been converted (convert_model_fp16.py) — the
seed vectors must come from the exact weights that ship. Validates the
source dictionary (every item label is known, names unique, 300-500 items),
embeds every label and item with the shared tokenizer.py against the current
model.onnx, L2-normalizes, and writes the asset exactly per
specs/011-categorization-accuracy-size/contracts/seed-embeddings-asset.md.
"""
from __future__ import annotations

import base64
import datetime
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
from fingerprints import model_sha, seed_sha  # noqa: E402
from tokenizer import Embedder  # noqa: E402

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SOURCE_PATH = os.path.join(os.path.dirname(__file__), "seed_grocery_items.json")
MODEL_PATH = os.path.join(REPO_ROOT, "src", "FoodManager.Flutter", "assets", "model", "model.onnx")
VOCAB_PATH = os.path.join(REPO_ROOT, "src", "FoodManager.Flutter", "assets", "model", "vocab.txt")
OUTPUT_PATH = os.path.join(REPO_ROOT, "src", "FoodManager.Flutter", "assets", "data", "seed_embeddings.json")
DIM = 384
MODEL_PROVENANCE = "all-MiniLM-L6-v2-int8-dynamic"  # see convert_model_fp16.py module docstring for why int8, not fp16


def validate_source(source: dict) -> None:
    labels = source.get("labels")
    items = source.get("items")
    if not isinstance(labels, list) or not labels:
        raise ValueError("source 'labels' must be a non-empty list")
    if not isinstance(items, list):
        raise ValueError("source 'items' must be a list")
    if not (300 <= len(items) <= 500):
        raise ValueError(f"expected 300-500 items, got {len(items)}")

    label_set = set(labels)
    names_seen = set()
    for i, item in enumerate(items):
        name = item.get("name")
        label = item.get("label")
        if not name or not isinstance(name, str):
            raise ValueError(f"items[{i}] missing/invalid 'name'")
        if label not in label_set:
            raise ValueError(f"items[{i}] ({name!r}) has unknown label {label!r}")
        if name in names_seen:
            raise ValueError(f"duplicate item name: {name!r}")
        names_seen.add(name)

    print(f"Source valid: {len(labels)} labels, {len(items)} items, all names unique.")


def embed_all(texts: list[str], embedder: Embedder) -> np.ndarray:
    matrix = np.zeros((len(texts), DIM), dtype=np.float32)
    for i, text in enumerate(texts):
        matrix[i] = embedder.embed(text)
    return matrix


def matrix_to_base64(matrix: np.ndarray) -> str:
    # Explicit little-endian float32 assertion — not assumed from the build host.
    le = matrix.astype("<f4")
    return base64.b64encode(le.tobytes()).decode("ascii")


def main() -> int:
    if not os.path.exists(SOURCE_PATH):
        print(f"Source dictionary not found: {SOURCE_PATH}", file=sys.stderr)
        return 1
    if not os.path.exists(MODEL_PATH):
        print(f"Model not found: {MODEL_PATH}", file=sys.stderr)
        return 1

    with open(SOURCE_PATH, "r", encoding="utf-8") as f:
        source = json.load(f)
    validate_source(source)

    labels: list[str] = source["labels"]
    items: list[dict] = source["items"]

    print(f"Loading model from {MODEL_PATH}...")
    embedder = Embedder(MODEL_PATH, VOCAB_PATH)

    print(f"Embedding {len(labels)} labels...")
    label_matrix = embed_all(labels, embedder)

    print(f"Embedding {len(items)} items...")
    item_names = [item["name"] for item in items]
    item_matrix = embed_all(item_names, embedder)

    payload = {
        "version": 1,
        "dim": DIM,
        "model": MODEL_PROVENANCE,
        "modelSha": model_sha(MODEL_PATH),
        "seedSha": seed_sha(labels, items),
        "generatedAt": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "labels": labels,
        "labelEmbeddings": matrix_to_base64(label_matrix),
        "items": [{"name": item["name"], "label": item["label"]} for item in items],
        "itemEmbeddings": matrix_to_base64(item_matrix),
    }

    os.makedirs(os.path.dirname(OUTPUT_PATH), exist_ok=True)
    with open(OUTPUT_PATH, "w", encoding="utf-8") as f:
        json.dump(payload, f)

    size_kb = os.path.getsize(OUTPUT_PATH) / 1024
    print(f"Wrote {OUTPUT_PATH} ({size_kb:.1f} KB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
