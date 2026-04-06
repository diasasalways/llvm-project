#!/bin/bash
# Compare DataRaceBench results between baseline and TSan

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESULTS_DIR="$SCRIPT_DIR/../results"

BASELINE_FILE="${1:-$RESULTS_DIR/dataracebench_baseline.json}"
TSAN_FILE="${2:-$RESULTS_DIR/dataracebench_tsan.json}"
OUTPUT_FILE="${3:-$RESULTS_DIR/dataracebench_comparison.txt}"

if [[ ! -f "$BASELINE_FILE" ]]; then
    echo "Error: Baseline results not found: $BASELINE_FILE"
    exit 1
fi

if [[ ! -f "$TSAN_FILE" ]]; then
    echo "Error: TSan results not found: $TSAN_FILE"
    exit 1
fi

echo "========================================="
echo "DataRaceBench Comparison Report"
echo "========================================="
echo ""

# Use Python for JSON parsing and comparison
python3 - <<EOF | tee "$OUTPUT_FILE"
import json
import sys

def load_results(filename):
    with open(filename, 'r') as f:
        return json.load(f)

baseline = load_results('$BASELINE_FILE')
tsan = load_results('$TSAN_FILE')

baseline_benches = baseline.get('benchmarks', {})
tsan_benches = tsan.get('benchmarks', {})

# Find common successful benchmarks
common = []
for name in baseline_benches:
    if name in tsan_benches:
        b = baseline_benches[name]
        t = tsan_benches[name]
        if b.get('status') == 'success' and t.get('status') == 'success':
            common.append(name)

if not common:
    print("No common successful benchmarks found!")
    sys.exit(1)

common.sort()

print(f"Comparing {len(common)} benchmarks\\n")
print("=" * 120)
print(f"{'Benchmark':<50} {'Baseline':<12} {'TSan':<12} {'Slowdown':<10} {'Mem Overhead':<12} {'Race?'}")
print("=" * 120)

total_baseline_time = 0
total_tsan_time = 0
total_baseline_mem = 0
total_tsan_mem = 0
races_detected = 0

for name in common:
    b = baseline_benches[name]
    t = tsan_benches[name]
    
    baseline_time = float(b['wall_time_ms'])
    tsan_time = float(t['wall_time_ms'])
    baseline_mem = int(b['max_rss_kb'])
    tsan_mem = int(t['max_rss_kb'])
    
    slowdown = tsan_time / baseline_time if baseline_time > 0 else float('inf')
    mem_overhead = tsan_mem / baseline_mem if baseline_mem > 0 else float('inf')
    race_detected = "YES" if t.get('race_detected') else "NO"
    
    if t.get('race_detected'):
        races_detected += 1
    
    total_baseline_time += baseline_time
    total_tsan_time += tsan_time
    total_baseline_mem += baseline_mem
    total_tsan_mem += tsan_mem
    
    # Truncate name if too long
    display_name = name[:48] + '..' if len(name) > 50 else name
    
    print(f"{display_name:<50} {baseline_time:>10.2f}ms {tsan_time:>10.2f}ms {slowdown:>8.2f}x {mem_overhead:>10.2f}x {race_detected:>6}")

print("=" * 120)

avg_slowdown = total_tsan_time / total_baseline_time if total_baseline_time > 0 else 0
avg_mem_overhead = total_tsan_mem / total_baseline_mem if total_baseline_mem > 0 else 0

print(f"{'TOTAL':<50} {total_baseline_time:>10.2f}ms {total_tsan_time:>10.2f}ms {avg_slowdown:>8.2f}x {avg_mem_overhead:>10.2f}x")
print("")
print(f"Summary:")
print(f"  Benchmarks analyzed:  {len(common)}")
print(f"  Data races detected:  {races_detected} ({races_detected*100//len(common)}%)")
print(f"  Average slowdown:     {avg_slowdown:.2f}x")
print(f"  Average memory OH:    {avg_mem_overhead:.2f}x")
print(f"  Total baseline time:  {total_baseline_time:.2f}ms")
print(f"  Total TSan time:      {total_tsan_time:.2f}ms")

# Save detailed JSON comparison
comparison = {
    'baseline_file': '$BASELINE_FILE',
    'tsan_file': '$TSAN_FILE',
    'benchmarks_compared': len(common),
    'races_detected': races_detected,
    'avg_slowdown': avg_slowdown,
    'avg_memory_overhead': avg_mem_overhead,
    'total_baseline_time_ms': total_baseline_time,
    'total_tsan_time_ms': total_tsan_time,
    'details': []
}

for name in common:
    b = baseline_benches[name]
    t = tsan_benches[name]
    baseline_time = float(b['wall_time_ms'])
    tsan_time = float(t['wall_time_ms'])
    baseline_mem = int(b['max_rss_kb'])
    tsan_mem = int(t['max_rss_kb'])
    
    # Avoid division by zero
    slowdown = tsan_time / baseline_time if baseline_time > 0 else 0
    mem_oh = tsan_mem / baseline_mem if baseline_mem > 0 else 0
    
    comparison['details'].append({
        'name': name,
        'baseline_time_ms': baseline_time,
        'tsan_time_ms': tsan_time,
        'slowdown': slowdown,
        'baseline_mem_kb': baseline_mem,
        'tsan_mem_kb': tsan_mem,
        'memory_overhead': mem_oh,
        'race_detected': t.get('race_detected', False)
    })

with open('$RESULTS_DIR/dataracebench_comparison.json', 'w') as f:
    json.dump(comparison, f, indent=2)

print(f"\\nDetailed JSON saved to: $RESULTS_DIR/dataracebench_comparison.json")
EOF

echo ""
echo "Comparison saved to: $OUTPUT_FILE"
