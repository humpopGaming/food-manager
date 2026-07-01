# On-device item categorisation using sentence embeddings

## Decision

Items are categorised automatically using **`sentence-transformers/all-MiniLM-L6-v2`** running on-device via **ONNX Runtime** (`Microsoft.ML.OnnxRuntime` 1.20.x). The model is bundled as a static ONNX asset (~23 MB) and runs entirely on-device with no network dependency.

## Inference strategy

Categories are user-managed (dynamic), so a fixed-label classification head is not viable. Instead, the system uses **semantic embedding + cosine similarity**:

1. At startup (and whenever categories change), embed each category name into a vector using the model.
2. When the user adds an item, embed the item name into a vector.
3. Compute cosine similarity between the item vector and every category vector.
4. Assign the item to the category with the highest similarity score.
5. If the highest score is below **0.35**, assign the item to the `Uncategorized` category instead.

This approach requires no retraining when categories are added, renamed, or deleted — a category change simply re-embeds that category name.

## Model

**`sentence-transformers/all-MiniLM-L6-v2`** (ONNX export via Hugging Face `optimum`).

- Size: ~23 MB
- Architecture: MiniLM 6-layer transformer, 384-dimension embeddings
- Chosen over TinyBERT-4 (2020, no longer maintained) and MobileBERT (larger, ~25 MB, no embedding-focused variant) because MiniLM-L6 is the current community standard for on-device sentence similarity, is actively maintained, and its ONNX export is available pre-built without manual conversion.
- A rule-based lookup was rejected because it cannot handle novel, misspelled, or phrased item names.

## Fallback

A seeded `Uncategorized` category exists that the user cannot delete. Any item whose best similarity score falls below 0.35 is placed there. The threshold is a tuneable constant; 0.35 is the starting value based on MiniLM-L6 benchmark distributions for short food-domain strings.

## Corrections

The model does not learn from user overrides in v1. When a user drags an item to a different category, a `CategoryCorrection` record (item name, original category, corrected category, timestamp) is stored locally for potential future fine-tuning. The model and its embeddings are not modified at runtime.

## Runtime

`Microsoft.ML.OnnxRuntime` 1.20.x (CPU-only). The GPU variant is not used; CPU inference is sufficient for single-item classification on the add-item path and is simpler to ship on Android without NDK dependency concerns.
