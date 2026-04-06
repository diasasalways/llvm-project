#!/bin/bash
# Build DataRaceBench with baseline and TSan configurations

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DRB_DIR="$SCRIPT_DIR/../dataracebench"
BUILD_DIR="$SCRIPT_DIR/../dataracebench-build"
CLANG_BASE="/home/user/llvm-project/build-tsan/bin/clang"
CLANG_PP_BASE="/home/user/llvm-project/build-tsan/bin/clang++"

echo "========================================="
echo "Building DataRaceBench Benchmarks"
echo "========================================="

# Create build directories
mkdir -p "$BUILD_DIR/baseline"
mkdir -p "$BUILD_DIR/tsan"

# Get list of C benchmarks (only ones with main function)
C_BENCHMARKS=$(grep -l "int main" "$DRB_DIR/micro-benchmarks"/*.c 2>/dev/null || true)
CPP_BENCHMARKS=$(grep -l "int main" "$DRB_DIR/micro-benchmarks"/*.cpp 2>/dev/null || true)

TOTAL_BENCHMARKS=0
BUILT_BASELINE=0
BUILT_TSAN=0
FAILED=0

# Function to build a single benchmark
build_benchmark() {
    local src_file=$1
    local compiler=$2
    local output_dir=$3
    local flags=$4
    local label=$5
    
    local basename=$(basename "$src_file" | sed 's/\.[^.]*$//')
    local output="$output_dir/$basename"
    
    echo -n "  Building $basename ($label)... "
    
    # Check file extension for C vs C++
    if [[ "$src_file" == *.cpp ]]; then
        compiler="${compiler}++"
    fi
    
    if $compiler $flags -fopenmp "$src_file" -o "$output" 2>"$output.build.log"; then
        echo "✓"
        return 0
    else
        echo "✗ (see $output.build.log)"
        return 1
    fi
}

echo ""
echo "Building C benchmarks..."

for src in $C_BENCHMARKS; do
    TOTAL_BENCHMARKS=$((TOTAL_BENCHMARKS + 1))
    
    # Build baseline version
    if build_benchmark "$src" "$CLANG_BASE" "$BUILD_DIR/baseline" "-O2" "baseline"; then
        BUILT_BASELINE=$((BUILT_BASELINE + 1))
    else
        FAILED=$((FAILED + 1))
    fi
    
    # Build TSan version
    if build_benchmark "$src" "$CLANG_BASE" "$BUILD_DIR/tsan" "-O2 -fsanitize=thread -g" "tsan"; then
        BUILT_TSAN=$((BUILT_TSAN + 1))
    else
        FAILED=$((FAILED + 1))
    fi
done

echo ""
echo "Building C++ benchmarks..."

for src in $CPP_BENCHMARKS; do
    TOTAL_BENCHMARKS=$((TOTAL_BENCHMARKS + 1))
    
    # Build baseline version
    if build_benchmark "$src" "$CLANG_PP_BASE" "$BUILD_DIR/baseline" "-O2" "baseline"; then
        BUILT_BASELINE=$((BUILT_BASELINE + 1))
    else
        FAILED=$((FAILED + 1))
    fi
    
    # Build TSan version
    if build_benchmark "$src" "$CLANG_PP_BASE" "$BUILD_DIR/tsan" "-O2 -fsanitize=thread -g" "tsan"; then
        BUILT_TSAN=$((BUILT_TSAN + 1))
    else
        FAILED=$((FAILED + 1))
    fi
done

echo ""
echo "========================================="
echo "Build Summary"
echo "========================================="
echo "Total benchmarks: $TOTAL_BENCHMARKS"
echo "Baseline built:   $BUILT_BASELINE"
echo "TSan built:       $BUILT_TSAN"
echo "Failed builds:    $FAILED"
echo ""
echo "Binaries location:"
echo "  Baseline: $BUILD_DIR/baseline/"
echo "  TSan:     $BUILD_DIR/tsan/"
echo "========================================="
