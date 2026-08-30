"""Generates tools/categorization/parity_vectors.json — the fixture that
proves the Python tokenizer (tokenizer.py) and the Dart tokenizer
(lib/services/embedder.dart) agree.

Usage:
    python tools/categorization/dump_parity_vectors.py

Then copy the output into the Flutter test tree:
    Copy-Item tools/categorization/parity_vectors.json `
      src/FoodManager.Flutter/test/fixtures/parity_vectors.json

Embeds a handful of strings (including one with punctuation and one with an
out-of-vocabulary word, per research.md §7 / data-model.md §7) with the
*current* model.onnx and writes them out as base64 little-endian float32,
alongside the plain text, for a Dart integration test to reproduce and
compare via cosine >= 0.999 (an exact-tokenizer-parity bar — unrelated to,
and much stricter than, the int8-quantization COSINE_MIN in verify_fp16.py;
both sides here use the *same* already-quantized model, so this just proves
the tokenizers agree, with no quantization noise in the comparison).
"""
from __future__ import annotations

import base64
import json
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
from tokenizer import Embedder  # noqa: E402

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MODEL_PATH = os.path.join(REPO_ROOT, "src", "FoodManager.Flutter", "assets", "model", "model.onnx")
VOCAB_PATH = os.path.join(REPO_ROOT, "src", "FoodManager.Flutter", "assets", "model", "vocab.txt")
OUTPUT_PATH = os.path.join(os.path.dirname(__file__), "parity_vectors.json")
DIM = 384

TEST_STRINGS = [
    "cheddar",
    "spinach",
    "paper towels",
    "ben & jerry's",  # punctuation
    "xyzzyplonkqux",  # out-of-vocabulary -> WordPiece falls back to [UNK]
    "chicken breast",
    "tinned tomatoes",
    "oat milk",
]


def main() -> int:
    if not os.path.exists(MODEL_PATH):
        print(f"Model not found: {MODEL_PATH}", file=sys.stderr)
        return 1

    embedder = Embedder(MODEL_PATH, VOCAB_PATH)
    cases = []
    for text in TEST_STRINGS:
        vector = embedder.embed(text)
        assert vector.shape == (DIM,), f"unexpected embedding shape {vector.shape} for {text!r}"
        encoded = base64.b64encode(vector.astype("<f4").tobytes()).decode("ascii")
        cases.append({"text": text, "embedding": encoded})
        print(f"  embedded {text!r}")

    payload = {"dim": DIM, "cases": cases}
    with open(OUTPUT_PATH, "w", encoding="utf-8") as f:
        json.dump(payload, f, indent=2)
        f.write("\n")

    print(f"Wrote {OUTPUT_PATH} ({len(cases)} cases)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
