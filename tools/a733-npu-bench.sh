# a733-npu-bench: a quantized MobileNet v1 on the CPU and on the NPU through
# Mesa's Teflon delegate, with TensorFlow Lite's own benchmark_model (speed)
# and label_image (the same first class on both is the correctness check).
# The model, the labels, the test picture and libteflon.so come from the
# environment the NixOS module sets.
# The last line is the verdict, "npu: ok" or "npu: FAILED" with the reason;
# the exit status is 1 when the NPU failed.
# Usage: a733-npu-bench [runs]   (default 50)

runs=${1:-50}
threads=$(nproc)
out=
failed=

# Runs a tool, leaves its output in $out, prints the lines that match and,
# when the tool fails or crashes, its exit status and its last lines.
run() {
  pattern=$1
  shift
  out=$("$@" 2>&1)
  status=$?
  grep -E "$pattern" <<< "$out" | head -8
  [ "$status" -eq 0 ] && return
  reason="$1 exited with $status"
  [ "$status" -gt 128 ] && reason+=" (SIG$(kill -l "$status"))"
  echo "$reason, its last lines:"
  tail -5 <<< "$out"
  failed=${failed:-$reason}
}

timings() {
  run 'Inference timings|ERROR|Failed|applied|executed|kernel device' \
    benchmark_model --graph="$A733_BENCH_MODEL" --num_runs="$runs" "$@"
}

classes() {
  run 'INFO: [0-9.]+: [0-9]+ |average time|ERROR|Failed' \
    label_image -m "$A733_BENCH_MODEL" -l "$A733_BENCH_LABELS" -i "$A733_BENCH_IMAGE" "$@"
}

first_class() { sed -nE 's/.*INFO: [0-9.]+: ([0-9]+ .*)/\1/p' <<< "$out" | head -1; }

echo "model $(basename "$A733_BENCH_MODEL"), $runs runs, times in microseconds"

echo "-- cpu, $threads threads"
timings --num_threads="$threads"
classes -t "$threads"
cpu=$(first_class)
[ -z "$failed" ] || echo "cpu: FAILED: $failed"

failed=
echo "-- npu, teflon"
timings --external_delegate_path="$A733_BENCH_DELEGATE"
# TensorFlow Lite goes on without the delegate, on the CPU.
grep -q 'Explicitly applied' <<< "$out" || failed=${failed:-the model did not run on the NPU}
classes --external_delegate_path="$A733_BENCH_DELEGATE"
npu=$(first_class)
if [ -z "$npu" ] || [ "$npu" != "$cpu" ]; then
  failed=${failed:-"wrong answer: ${npu:-none}, the CPU says ${cpu:-none}"}
fi

if [ -n "$failed" ]; then
  echo "npu: FAILED: $failed"
  exit 1
fi
echo "npu: ok, $npu"
