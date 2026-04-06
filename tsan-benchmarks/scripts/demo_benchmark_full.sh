#!/bin/bash
# ==============================================================================
# TSan Optimization Live Demo Script
# This script wraps the benchmarking process to provide an end-to-end evaluation
# of the optimizations applied to ThreadSanitizer.
# ==============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
RESULTS_DIR="$SCRIPT_DIR/../results"

# Ensure results directory exists
mkdir -p "$RESULTS_DIR"

echo "======================================================================"
echo "    ThreadSanitizer Optimization Live Demo - Build & Evaluation"
echo "======================================================================"
echo ""

echo "[1/5] Ensuring TSan is Built with Current Optimizations (Variant 7)..."
cd "$ROOT_DIR/build-tsan"
ninja compiler-rt

echo ""
echo "[2/5] Building DataRaceBench..."
cd "$SCRIPT_DIR/.."
if [ -d "dataracebench-build" ]; then
    rm -rf dataracebench-build
fi
./scripts/build_dataracebench.sh > build_log.txt 2>&1
echo "✓ DataRaceBench built successfully."

echo ""
echo "[3/5] Running DataRaceBench 5 Independent Times..."
RUN_FILES=""
for i in {1..5}; do
    echo "--- Initiating Run $i of 5 ---"
    ./scripts/run_dataracebench.sh tsan
    cp "$RESULTS_DIR/dataracebench_tsan.json" "$RESULTS_DIR/demo_run_${i}.json"
    RUN_FILES="$RUN_FILES $RESULTS_DIR/demo_run_${i}.json"
done

echo ""
echo "[4/5] Archiving and Filtering Results (CV <= 10%)..."
# Aggregate the 5 runs and only keep benchmarks with coefficient of variation <= 10%
python3 "$SCRIPT_DIR/aggregate_runs.py" $RUN_FILES "$RESULTS_DIR/demo_dataracebench_tsan_v7.json"

echo "✓ Demo runs (x5) complete and aggregated!"
echo "✓ Results saved to: $RESULTS_DIR/demo_dataracebench_tsan_v7.json"
echo ""
echo "[5/5] Generating Comparison with Original TSan..."
if [ -f "$RESULTS_DIR/dataracebench_tsan_original.json" ]; then
    "$SCRIPT_DIR/compare_dataracebench.sh" "$RESULTS_DIR/dataracebench_tsan_original.json" "$RESULTS_DIR/demo_dataracebench_tsan_v7.json" "$RESULTS_DIR/demo_benchmark_results.json"
    echo "✓ Full JSON comparison saved to: $RESULTS_DIR/demo_benchmark_results.json"
    
    # Generate the specialized summary JSON (top 8, improvement/regression distribution, overall totals)
    python3 "$SCRIPT_DIR/generate_summary_json.py" \
        "$RESULTS_DIR/dataracebench_tsan_original.json" \
        "$RESULTS_DIR/demo_dataracebench_tsan_v7.json" \
        "$RESULTS_DIR/demo_dataracebench_tsan_v7_summary.json"
    
    echo "✓ Minimal Summary JSON saved to: $RESULTS_DIR/demo_dataracebench_tsan_v7_summary.json"
else
    echo "⚠ Warning: Original baseline results not found at $RESULTS_DIR/dataracebench_tsan_original.json"
    echo "         Run the baseline benchmark first to generate comparisons."
fi
echo "======================================================================"
