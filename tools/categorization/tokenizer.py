"""Behavioural port of `src/FoodManager.Flutter/lib/services/embedder.dart`.

This is a deliberate, line-for-line port of the *Dart* tokenizer and
mean-pooling logic — NOT HuggingFace `AutoTokenizer`. The Dart embedder is a
simplified tokenizer: lowercase, split on a single space only, no punctuation
splitting, no accent stripping. Any divergence from that exact behaviour here
would silently put seed vectors in a different embedding neighbourhood than
runtime item vectors, degrading accuracy in a way no test would catch. See
`specs/011-categorization-accuracy-size/research.md` §7.

Do not "fix" or "improve" this tokenizer relative to the Dart source without
updating both sides together.
"""
from __future__ import annotations

import numpy as np
import onnxruntime as ort

MAX_TOKENS = 128
HIDDEN_SIZE = 384
PAD_TOKEN_ID = 0
CLS_TOKEN_ID = 101
SEP_TOKEN_ID = 102
UNK_TOKEN_ID = 100


def load_vocab(vocab_path: str) -> dict[str, int]:
    """Mirrors embedder.dart's vocab parsing: one token per line, index = line number."""
    vocab: dict[str, int] = {}
    with open(vocab_path, "r", encoding="utf-8") as f:
        for i, line in enumerate(f):
            word = line.strip()
            if word:
                vocab[word] = i
    return vocab


def tokenize(text: str, vocab: dict[str, int]) -> list[int]:
    """Mirrors `_tokenize` in embedder.dart: lowercase happens by the caller,
    split on ' ' only, greedy longest-match WordPiece with '##' continuations,
    UNK on total failure for a word."""
    tokens: list[int] = []
    for word in text.split(" "):
        if not word:
            continue
        direct = vocab.get(word)
        if direct is not None:
            tokens.append(direct)
            continue

        remaining = word
        is_first = True
        while remaining:
            found = False
            for length in range(len(remaining), 0, -1):
                candidate = remaining[:length] if is_first else "##" + remaining[:length]
                sub_id = vocab.get(candidate)
                if sub_id is not None:
                    tokens.append(sub_id)
                    remaining = remaining[length:]
                    is_first = False
                    found = True
                    break
            if not found:
                tokens.append(UNK_TOKEN_ID)
                break
    return tokens


def build_input_ids(token_ids: list[int]) -> np.ndarray:
    ids = np.zeros(MAX_TOKENS, dtype=np.int64)
    ids[0] = CLS_TOKEN_ID
    content_len = min(len(token_ids), MAX_TOKENS - 2)
    for i in range(content_len):
        ids[i + 1] = token_ids[i]
    ids[content_len + 1] = SEP_TOKEN_ID
    return ids


def build_attention_mask(input_ids: np.ndarray) -> np.ndarray:
    return (input_ids != PAD_TOKEN_ID).astype(np.int64)


def mean_pool(token_embeddings: np.ndarray, attention_mask: np.ndarray) -> np.ndarray:
    """token_embeddings: [MAX_TOKENS, HIDDEN_SIZE]. Mirrors `_meanPool` exactly:
    sum over positions where attention_mask==1, divide by the count."""
    mask = attention_mask.astype(bool)
    count = int(mask.sum())
    if count == 0:
        return np.zeros(HIDDEN_SIZE, dtype=np.float64)
    selected = token_embeddings[mask].astype(np.float64)
    return selected.sum(axis=0) / count


def l2_normalize(v: np.ndarray) -> np.ndarray:
    magnitude = float(np.sqrt(np.sum(v * v)))
    if magnitude < 1e-8:
        return v
    return v / magnitude


class Embedder:
    """Loads an ONNX session + vocab once, embeds many strings. Mirrors the
    per-call pipeline in embedder.dart's `_embed`."""

    def __init__(self, model_path: str, vocab_path: str):
        options = ort.SessionOptions()
        self.session = ort.InferenceSession(model_path, sess_options=options, providers=["CPUExecutionProvider"])
        self.vocab = load_vocab(vocab_path)

    def embed(self, text: str, normalize: bool = True) -> np.ndarray:
        token_ids = tokenize(text.lower(), self.vocab)
        input_ids = build_input_ids(token_ids)
        attention_mask = build_attention_mask(input_ids)
        token_type_ids = np.zeros(MAX_TOKENS, dtype=np.int64)

        outputs = self.session.run(
            ["last_hidden_state"],
            {
                "input_ids": input_ids.reshape(1, MAX_TOKENS),
                "attention_mask": attention_mask.reshape(1, MAX_TOKENS),
                "token_type_ids": token_type_ids.reshape(1, MAX_TOKENS),
            },
        )
        # Shape [1, MAX_TOKENS, HIDDEN_SIZE].
        sequence = outputs[0][0]
        pooled = mean_pool(sequence, attention_mask)
        if normalize:
            pooled = l2_normalize(pooled)
        return pooled.astype(np.float32)
