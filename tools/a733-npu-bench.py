# a733-npu-bench: run one quantized TensorFlow Lite model on the CPU and
# through a delegate (Mesa's Teflon for the NPU), report the latency of each
# and whether both give the same top classes.
# Usage: a733-npu-bench [--model M] [--delegate libteflon.so] [--runs N]
import argparse
import os
import statistics
import sys
import time

import numpy as np
from ai_edge_litert.interpreter import Interpreter, load_delegate

ap = argparse.ArgumentParser()
ap.add_argument("--model", default=os.environ.get("A733_BENCH_MODEL"))
ap.add_argument("--delegate", default=os.environ.get("A733_BENCH_DELEGATE"))
ap.add_argument("--runs", type=int, default=50)
args = ap.parse_args()
if not args.model:
    sys.exit("no model: give --model or A733_BENCH_MODEL")


def run(name, **kw):
    try:
        t0 = time.perf_counter()
        it = Interpreter(model_path=args.model, **kw)
        it.allocate_tensors()
        setup = time.perf_counter() - t0
    except Exception as e:  # report and go on with the other run
        print(f"{name}: could not load: {e}")
        return None
    inp = it.get_input_details()[0]
    out = it.get_output_details()[0]
    rng = np.random.default_rng(0)
    info = np.iinfo(inp["dtype"]) if np.issubdtype(inp["dtype"], np.integer) else None
    x = (
        rng.integers(info.min, info.max, inp["shape"], dtype=inp["dtype"], endpoint=True)
        if info
        else rng.random(inp["shape"], dtype=np.float32)
    )
    it.set_tensor(inp["index"], x)
    it.invoke()  # first run compiles for the NPU
    times = []
    for _ in range(args.runs):
        t = time.perf_counter()
        it.invoke()
        times.append((time.perf_counter() - t) * 1000)
    y = it.get_tensor(out["index"]).flatten()
    print(
        f"{name}: setup {setup:.2f} s, median {statistics.median(times):.2f} ms, "
        f"min {min(times):.2f} ms, {1000 / statistics.median(times):.1f} inferences/s"
    )
    return np.argsort(y)[-5:][::-1]


print(f"model {os.path.basename(args.model)}, {args.runs} runs")
cpu = run(f"cpu ({os.cpu_count()} threads)", num_threads=os.cpu_count())
npu = None
if args.delegate:
    try:
        d = load_delegate(args.delegate)
    except Exception as e:
        print(f"delegate {args.delegate}: could not load: {e}")
    else:
        npu = run("npu (teflon)", experimental_delegates=[d])
if cpu is not None and npu is not None:
    same = len(set(cpu) & set(npu))
    print(f"top-5 classes in common: {same} of 5 (top-1 {'same' if cpu[0] == npu[0] else 'different'})")
