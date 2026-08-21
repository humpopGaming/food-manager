# Contract: `assets/data/seed_embeddings.json`

**Feature**: `011-categorization-accuracy-size`

The interface between the offline Python tooling (`tools/categorization/embed_seeds.py`,
the **producer**) and the Flutter app (`lib/services/seed_dictionary.dart`, the
**consumer**). Neither side may change unilaterally.

---

## Schema

```jsonc
{
  "version": 1,                       // int, bumped on any breaking shape change
  "dim": 384,                         // int, embedding dimensionality
  "model": "all-MiniLM-L6-v2-fp16",   // string, provenance — which weights produced this
  "generatedAt": "2026-08-21T00:00:00Z",

  "labels": ["dairy", "fruit and vegetables", "..."],   // List<String>, order significant
  "labelEmbeddings": "<base64>",      // labels.length * dim little-endian float32, row-major

  "items": [                          // List<Object>, order significant
    { "name": "cheddar", "label": "dairy" }
  ],
  "itemEmbeddings": "<base64>"        // items.length * dim little-endian float32, row-major
}
```

## Producer guarantees

1. Every vector is **L2-normalized** (‖v‖ = 1 ± 1e-4). The consumer performs no
   normalization.
2. Vectors are produced by the **tokenizer in `tools/categorization/tokenizer.py`**,
   which is a byte-for-byte behavioural port of `lib/services/embedder.dart`
   (lowercase → split on `' '` → greedy WordPiece with `##` → `[CLS]`/`[SEP]` →
   pad to 128 → mean-pool over the attention mask). **Not** HuggingFace `AutoTokenizer`.
   See `research.md` §7.
3. Vectors are produced by the **same `model.onnx` weights that ship in the app**.
   Changing the model REQUIRES regenerating this asset in the same commit.
4. `labelEmbeddings` decodes to exactly `labels.length * dim * 4` bytes;
   `itemEmbeddings` to exactly `items.length * dim * 4` bytes.
5. Every `items[].label` appears in `labels`. `items[].name` values are unique.
6. Float32 is little-endian (asserted explicitly by the script, not assumed from the
   build host).

## Consumer guarantees

1. Loads the asset **at most once** per app lifetime, lazily on first use — never on
   the widget-build path.
2. **Fails closed, never throws.** On a missing asset, malformed JSON, `version != 1`,
   `dim` mismatch against the embedder's actual output length, or a byte-length
   mismatch, it logs and returns `SeedDictionary.empty()`. Categorization then falls
   back to corrections + category names, i.e. no worse than today's behaviour.
3. Treats the asset as **read-only**. Nothing at runtime writes to it.
4. Does not depend on `labels`/`items` ordering beyond its pairing with the matrix
   rows — the app must not hardcode an index for any particular label.

## Compatibility

- `version` is checked for **exact equality** with `1`. A future producer change that
  alters row layout, endianness, normalization, or the meaning of a field MUST bump
  `version`, and the consumer MUST reject the unknown version rather than
  best-effort parse it.
- Adding a purely informational top-level field (e.g. `notes`) does not require a
  version bump; the consumer ignores unknown fields.

## Registration

`src/FoodManager.Flutter/pubspec.yaml`, under `flutter: assets:`, alongside the
existing `assets/data/*.json` entries:

```yaml
    - assets/data/seed_embeddings.json
```
