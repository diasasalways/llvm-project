#!/usr/bin/env python3
import json
import sys

if len(sys.argv) != 4:
    print("Usage: generate_summary_json.py <baseline.json> <optimized.json> <summary_out.json>")
    sys.exit(1)

baseline_file = sys.argv[1]
optimized_file = sys.argv[2]
summary_file = sys.argv[3]

with open(baseline_file, 'r') as f:
    base_data = json.load(f).get("benchmarks", {})

with open(optimized_file, 'r') as f:
    opt_data = json.load(f).get("benchmarks", {})

common = []
for name in base_data:
    if name in opt_data and base_data[name].get('status') == 'success' and opt_data[name].get('status') == 'success':
        common.append(name)

orig_total = 0.0
opt_total = 0.0
distribution = {"improved": 0, "unchanged": 0, "regressed": 0}
improvements = []

for name in common:
    orig = float(base_data[name].get('wall_time_ms', 0))
    opt = float(opt_data[name].get('wall_time_ms', 0))
    
    if orig > 0:
        imp = ((orig - opt) / orig) * 100.0
    else:
        imp = 0.0

    orig_total += orig
    opt_total += opt

    if imp > 1.0:
        distribution['improved'] += 1
    elif imp < -1.0:
        distribution['regressed'] += 1
    else:
        distribution['unchanged'] += 1

    opt_cv = opt_data[name].get('cv_pct', 0.0)

    improvements.append({
        'name': name,
        'orig': orig,
        'optimized': opt,
        'improvement_pct': imp,
        'cv_pct': opt_cv
    })

# Sort by improvement descending
improvements.sort(key=lambda x: x['improvement_pct'], reverse=True)

total_imp = 0.0
if orig_total > 0:
    total_imp = ((orig_total - opt_total) / orig_total) * 100.0

summary = {
    "count": len(common),
    "orig_total": orig_total,
    "opt_total": opt_total,
    "opt_improvement": total_imp,
    "distribution": distribution,
    "top8_improvements": improvements[:8],
    "top8_regressions": sorted(improvements, key=lambda x: x['improvement_pct'])[:8]
}

with open(summary_file, 'w') as f:
    json.dump(summary, f, indent=2)

print(f"JSON summary successfully generated at: {summary_file}")
