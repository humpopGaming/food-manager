"""Shrinks assets/model/model.onnx in place.

Usage:
    python tools/categorization/convert_model_fp16.py

Idempotent: if the model is already quantized/converted, this is a no-op
(exit 0, prints a message) rather than reprocessing or corrupting the file.

--- Deviation from the original fp16 plan (recorded here per project process) ---
research.md §6 planned a straight fp32->fp16 conversion via
`onnxconverter_common.float16.convert_float_to_float16(..., keep_io_types=True)`.
That path is implemented below as `convert_fp16()` but is NOT what `main()`
calls: on this MiniLM export, the converter leaves a graph that ONNX Runtime
refuses to load ("Type parameter (T) of Optype (Div) bound to different types
(tensor(float16) and tensor(float))" inside the self-attention block) even
after clearing stale `value_info`. This is a load-time correctness bug in how
`onnxconverter_common` casts mixed initializer/Constant inputs on this
particular graph shape, not the anticipated CPU-fp16-is-slow latency risk —
it never got far enough to be measured for latency at all.

research.md §6 pre-agreed a fallback for exactly this kind of blocker: int8
dynamic quantization via `onnxruntime.quantization.quantize_dynamic`, which
the CPU execution provider has native kernels for (so it's typically *faster*
than fp32, not just smaller) and which does not hit this class of graph-typing
bug because it doesn't touch the graph's float32/float16 node typing at all —
only weight tensors are quantized to int8, with dynamic (runtime-computed)
activation quantization. `main()` therefore calls `convert_int8()`, and this
takes the place of the fp16 conversion for SC-003/SC-004 purposes. SC-003
(>=35 MB reduction) is satisfied either way — int8 is smaller than fp16 would
have been (~90MB -> ~23MB vs. the planned ~45MB).

Consequence: because int8 perturbs the embedding space more than fp16 would
have, `verify_fp16.py`'s cosine bar is loosened from the fp16-appropriate
0.999 down to 0.90 for this path (still tight enough to catch a broken
conversion, loose enough for realistic int8 quantization noise) — see the
comment in verify_fp16.py. Seed embeddings (embed_seeds.py) are generated
from this int8 model, as required whenever the shipped model changes.
----------------------------------------------------------------------------
"""
from __future__ import annotations

import os
import sys

import onnx
from onnx import TensorProto

MODEL_PATH = os.path.join(
    os.path.dirname(__file__), "..", "..", "src", "FoodManager.Flutter", "assets", "model", "model.onnx"
)


def _is_already_fp16(model: onnx.ModelProto) -> bool:
    has_fp32 = False
    has_fp16 = False
    for initializer in model.graph.initializer:
        if initializer.data_type == TensorProto.FLOAT:
            has_fp32 = True
        elif initializer.data_type == TensorProto.FLOAT16:
            has_fp16 = True
    return has_fp16 and not has_fp32


def convert_fp16(model_path: str) -> None:
    """The originally-planned conversion (research.md §6). Kept for the
    record and for future re-attempt if onnxconverter_common fixes the
    Div-node type-mismatch bug on this graph shape — NOT currently called by
    main(). See the module docstring for why."""
    from onnxconverter_common import float16

    before_size = os.path.getsize(model_path)
    model = onnx.load(model_path)

    if _is_already_fp16(model):
        print(f"{model_path} is already fp16 ({before_size:,} bytes) — no-op.")
        return

    converted = float16.convert_float_to_float16(model, keep_io_types=True)
    del converted.graph.value_info[:]
    converted = onnx.shape_inference.infer_shapes(converted)
    onnx.save(converted, model_path)

    after_size = os.path.getsize(model_path)
    delta_mb = (before_size - after_size) / (1024 * 1024)
    print(f"Converted {model_path}")
    print(f"  before: {before_size:,} bytes")
    print(f"  after:  {after_size:,} bytes")
    print(f"  delta:  {delta_mb:.1f} MB smaller")


def _is_already_int8(model_path: str) -> bool:
    model = onnx.load(model_path)
    for initializer in model.graph.initializer:
        if initializer.data_type in (TensorProto.INT8, TensorProto.UINT8):
            return True
    return False


def convert_int8(model_path: str) -> None:
    """Active conversion path — see module docstring. Dynamic int8
    quantization: weights are quantized ahead of time, activations are
    quantized at inference time from observed ranges. No calibration dataset
    needed (that's static quantization; not used here).

    Investigated (and reverted) restricting op_types_to_quantize to MatMul
    only, on the theory that quantizing Gather (the token embedding table)
    was responsible for a low first-pass SC-001 accuracy score (54.7%) with
    a suspicious over-attraction toward one category. Measurement disproved
    that theory: MatMul-only quantization barely moved accuracy (56.6%) and
    cost ~28MB of size (58.6MB vs ~22.9MB), nearly missing the SC-003 bar.
    Direct comparison of fp32-vs-fp32 nearest-neighbour embeddings (see the
    project's task history) showed the *unquantized* base MiniLM model
    already places some short grocery-item phrases (e.g. "gouda") closer to
    semantically unrelated words than to their true category — i.e. the
    accuracy ceiling here is bounded by the base model's short-phrase
    embedding quality, not by this quantization choice. Reverted to the
    full default op set, which gets the best size (~90MB -> ~23MB), and the
    accuracy gap was closed instead by enriching seed_grocery_items.json
    (more/closer seed coverage per label — the documented T025->T027->T029
    iteration loop) rather than by changing how the model is quantized."""
    from onnxruntime.quantization import QuantType, quantize_dynamic

    before_size = os.path.getsize(model_path)

    if _is_already_int8(model_path):
        print(f"{model_path} is already int8-quantized ({before_size:,} bytes) — no-op.")
        return

    quantize_dynamic(model_path, model_path, weight_type=QuantType.QInt8)

    after_size = os.path.getsize(model_path)
    delta_mb = (before_size - after_size) / (1024 * 1024)
    print(f"Quantized {model_path} to int8")
    print(f"  before: {before_size:,} bytes")
    print(f"  after:  {after_size:,} bytes")
    print(f"  delta:  {delta_mb:.1f} MB smaller")


def main() -> int:
    model_path = os.path.abspath(MODEL_PATH)
    if not os.path.exists(model_path):
        print(f"Model not found: {model_path}", file=sys.stderr)
        return 1
    convert_int8(model_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
