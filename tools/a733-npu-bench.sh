# a733-npu-bench: a quantized MobileNet v1 on the CPU and on the NPU through
# Mesa's Teflon delegate, with TensorFlow Lite's own benchmark_model (speed)
# and label_image (the same five classes on both is the correctness check).
# The model, the labels, the test picture and libteflon.so come from the
# environment the NixOS module sets.
# Usage: a733-npu-bench [runs]   (default 50)

runs=${1:-50}
threads=$(nproc)

# Prints the lines that matter and, when the tool fails or crashes (Teflon
# without a usable NPU may do either), its exit status.
run() {
  pattern=$1
  shift
  out=$("$@" 2>&1)
  status=$?
  grep -E "$pattern" <<< "$out" | head -8
  [ "$status" -eq 0 ] || echo "$1 failed (exit $status): $(tail -1 <<< "$out")"
}

timings() {
  run 'Inference timings|ERROR|Failed|applied|executed|kernel device' \
    benchmark_model --graph="$A733_BENCH_MODEL" --num_runs="$runs" "$@"
}

classes() {
  run 'INFO: [0-9.]+: [0-9]+ |average time|ERROR|Failed' \
    label_image -m "$A733_BENCH_MODEL" -l "$A733_BENCH_LABELS" -i "$A733_BENCH_IMAGE" "$@"
}

echo "model $(basename "$A733_BENCH_MODEL"), $runs runs, times in microseconds"

echo "-- cpu, $threads threads"
timings --num_threads="$threads"
classes -t "$threads"

echo "-- npu, teflon"
timings --external_delegate_path="$A733_BENCH_DELEGATE"
classes --external_delegate_path="$A733_BENCH_DELEGATE"
