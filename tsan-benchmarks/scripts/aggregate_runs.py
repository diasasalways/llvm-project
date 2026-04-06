#!/usr/bin/env python3
import json
import sys
import statistics

if len(sys.argv) < 3:
    print("Usage: aggregate_runs.py <run1.json> <run2.json> ... <output.json>")
    sys.exit(1)

files = sys.argv[1:-1]
out_file = sys.argv[-1]

runs = []
for f in files:
    with open(f, 'r') as fd:
        runs.append(json.load(fd))

benches = {}
for r in runs:
    for name, data in r.get('benchmarks', {}).items():
        if data.get('status') == 'success':
            if name not in benches:
                benches[name] = {'wall_time_ms': [], 'max_rss_kb': []}
            benches[name]['wall_time_ms'].append(float(data['wall_time_ms']))
            benches[name]['max_rss_kb'].append(float(data['max_rss_kb']))

stable_benchmarks = {}
dropped = 0

for name, metrics in benches.items():
    if len(metrics['wall_time_ms']) == len(files):
        # Using minimum time across runs is standard practice for benchmarking to eliminate OS scheduling jitter 
        best_time = min(metrics['wall_time_ms'])
        
        mean_time = statistics.mean(metrics['wall_time_ms'])
        stdev_time = statistics.stdev(metrics['wall_time_ms']) if len(files) > 1 else 0
        cv = (stdev_time / mean_time) if mean_time > 0 else 0
        
        if cv <= 0.10:
            stable_benchmarks[name] = {
                'status': 'success',
                'wall_time_ms': best_time,
                'max_rss_kb': statistics.mean(metrics['max_rss_kb']),
                'cv_pct': cv * 100
            }
        else:
            dropped += 1

print(f"Aggregated {len(files)} runs.")
print(f"Found {len(stable_benchmarks)} stable benchmarks (CV <= 10%). Dropped {dropped} unstable ones.")

with open(out_file, 'w') as fd:
    json.dump({'benchmarks': stable_benchmarks}, fd, indent=2)
