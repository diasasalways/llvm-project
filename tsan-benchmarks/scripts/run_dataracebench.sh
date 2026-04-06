#!/bin/bash
# Run DataRaceBench benchmarks and collect performance metrics

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$SCRIPT_DIR/../dataracebench-build"
RESULTS_DIR="$SCRIPT_DIR/../results"

# Parse arguments
MODE=${1:-baseline}  # baseline, tsan, or both
OUTPUT_FILE="${2:-$RESULTS_DIR/dataracebench_${MODE}.json}"

if [[ "$MODE" == "both" ]]; then
    echo "Running both baseline and tsan benchmarks..."
    bash "$0" baseline "$RESULTS_DIR/dataracebench_baseline.json"
    bash "$0" tsan "$RESULTS_DIR/dataracebench_tsan.json"
    exit 0
fi

if [[ "$MODE" != "baseline" && "$MODE" != "tsan" ]]; then
    echo "Usage: $0 [baseline|tsan|both] [output_file]"
    exit 1
fi

BIN_DIR="$BUILD_DIR/$MODE"

if [[ ! -d "$BIN_DIR" ]]; then
    echo "Error: Build directory $BIN_DIR does not exist"
    echo "Run build_dataracebench.sh first"
    exit 1
fi

mkdir -p "$RESULTS_DIR"

echo "========================================="
echo "Running DataRaceBench - $MODE mode"
echo "========================================="

# Get list of executables
BENCHMARKS=$(find "$BIN_DIR" -maxdepth 1 -type f -executable ! -name "*.log" | sort)
TOTAL=$(echo "$BENCHMARKS" | wc -l)

echo "Found $TOTAL benchmarks to run"
echo "Output: $OUTPUT_FILE"
echo ""

# Start JSON output
echo "{" > "$OUTPUT_FILE"
echo "  \"mode\": \"$MODE\"," >> "$OUTPUT_FILE"
echo "  \"timestamp\": \"$(date -Iseconds)\"," >> "$OUTPUT_FILE"
echo "  \"benchmarks\": {" >> "$OUTPUT_FILE"

FIRST=true
COUNT=0
SUCCESS=0
FAILED=0
TIMEOUT=0

for bench in $BENCHMARKS; do
    COUNT=$((COUNT + 1))
    BENCH_NAME=$(basename "$bench")
    
    # Skip if not executable
    if [[ ! -x "$bench" ]]; then
        continue
    fi
    
    echo -n "[$COUNT/$TOTAL] Running $BENCH_NAME... "
    
    # Add comma if not first entry
    if [[ "$FIRST" == "false" ]]; then
        echo "," >> "$OUTPUT_FILE"
    fi
    FIRST=false
    
    # Run benchmark with timeout (30 seconds) and collect metrics
    TEMP_LOG=$(mktemp)
    TEMP_OUTPUT=$(mktemp)
    
    # Set OMP_NUM_THREADS for consistent results
    export OMP_NUM_THREADS=4
    
    # Set TSan options with suppressions file for TSan mode
    if [[ "$MODE" == "tsan" ]]; then
        export TSAN_OPTIONS="suppressions=$SCRIPT_DIR/../tsan_suppressions.txt"
    fi
    
    # Run with /usr/bin/time for detailed metrics, with timeout
    if timeout 30s /usr/bin/time -v "$bench" > "$TEMP_OUTPUT" 2> "$TEMP_LOG"; then
        # Parse metrics from time output
        USER_TIME=$(grep "User time" "$TEMP_LOG" | awk '{print $4}')
        SYS_TIME=$(grep "System time" "$TEMP_LOG" | awk '{print $4}')
        WALL_TIME=$(grep "Elapsed (wall clock)" "$TEMP_LOG" | awk '{print $8}' | tr -d '():' | awk -F: '{if (NF==3) print ($1*60 + $2 + $3/1000); else print ($1 + $2/1000)}')
        MAX_RSS=$(grep "Maximum resident set size" "$TEMP_LOG" | awk '{print $6}')
        
        # Convert times to milliseconds
        USER_MS=$(echo "$USER_TIME * 1000" | bc -l | xargs printf "%.2f")
        SYS_MS=$(echo "$SYS_TIME * 1000" | bc -l | xargs printf "%.2f")
        WALL_MS=$(echo "$WALL_TIME * 1000" | bc -l | xargs printf "%.2f")
        
        # Check if race was detected (for TSan mode)
        RACE_DETECTED="false"
        if [[ "$MODE" == "tsan" ]]; then
            if grep -q "WARNING: ThreadSanitizer: data race" "$TEMP_OUTPUT"; then
                RACE_DETECTED="true"
            fi
        fi
        
        # Write JSON entry
        echo "    \"$BENCH_NAME\": {" >> "$OUTPUT_FILE"
        echo "      \"status\": \"success\"," >> "$OUTPUT_FILE"
        echo "      \"user_time_ms\": $USER_MS," >> "$OUTPUT_FILE"
        echo "      \"system_time_ms\": $SYS_MS," >> "$OUTPUT_FILE"
        echo "      \"wall_time_ms\": $WALL_MS," >> "$OUTPUT_FILE"
        echo "      \"max_rss_kb\": $MAX_RSS," >> "$OUTPUT_FILE"
        echo "      \"race_detected\": $RACE_DETECTED" >> "$OUTPUT_FILE"
        echo -n "    }" >> "$OUTPUT_FILE"
        
        SUCCESS=$((SUCCESS + 1))
        echo "✓ (${WALL_MS}ms, ${MAX_RSS}KB)"
        
    elif [[ $? -eq 124 ]]; then
        # Timeout
        echo "    \"$BENCH_NAME\": {" >> "$OUTPUT_FILE"
        echo "      \"status\": \"timeout\"," >> "$OUTPUT_FILE"
        echo "      \"timeout_seconds\": 30" >> "$OUTPUT_FILE"
        echo -n "    }" >> "$OUTPUT_FILE"
        
        TIMEOUT=$((TIMEOUT + 1))
        echo "⏱ TIMEOUT"
    else
        # Failed
        echo "    \"$BENCH_NAME\": {" >> "$OUTPUT_FILE"
        echo "      \"status\": \"failed\"" >> "$OUTPUT_FILE"
        echo -n "    }" >> "$OUTPUT_FILE"
        
        FAILED=$((FAILED + 1))
        echo "✗ FAILED"
    fi
    
    rm -f "$TEMP_LOG" "$TEMP_OUTPUT"
done

# Close JSON
echo "" >> "$OUTPUT_FILE"
echo "  }," >> "$OUTPUT_FILE"
echo "  \"summary\": {" >> "$OUTPUT_FILE"
echo "    \"total\": $TOTAL," >> "$OUTPUT_FILE"
echo "    \"success\": $SUCCESS," >> "$OUTPUT_FILE"
echo "    \"failed\": $FAILED," >> "$OUTPUT_FILE"
echo "    \"timeout\": $TIMEOUT" >> "$OUTPUT_FILE"
echo "  }" >> "$OUTPUT_FILE"
echo "}" >> "$OUTPUT_FILE"

echo ""
echo "========================================="
echo "Results Summary"
echo "========================================="
echo "Total:    $TOTAL"
echo "Success:  $SUCCESS"
echo "Failed:   $FAILED"
echo "Timeout:  $TIMEOUT"
echo ""
echo "Results saved to: $OUTPUT_FILE"
echo "========================================="
