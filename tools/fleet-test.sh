#!/usr/bin/env bash
# fleet-test.sh — test Lua .tns files on real firebird-emu, one at a time.
#
# For each file:
#   1. Kill any running emu
#   2. Start fresh emu from snapshot
#   3. Upload the .tns file
#   4. Open it via touchpad click
#   5. Screenshot page 1.1 (and page 1.2 if two-page)
#
# Simple, bulletproof, slow (~45 seconds per file). No state drift.
#
# Usage:
#   ./fleet-test.sh                # runs a 10-file sample
#   ./fleet-test.sh --all          # all 74 files (~55 minutes)
#   ./fleet-test.sh file1 file2    # specific files

set -u

# --------------------------------------------------------------------
# Config
# --------------------------------------------------------------------
FBCTL="/home/raptor-lab-laptop2/ti_nspire/firebird/tools/fbctl"
SOCK="/tmp/fb.sock"
TNS_DIR="/home/raptor-lab-laptop2/ti_nspire/ti_nspire/out"
EMU_BIN="/home/raptor-lab-laptop2/ti_nspire/firebird/firebird-emu"
IMG="/home/raptor-lab-laptop2/.local/share/firebird/images"
LAUNCH_SCRIPT="/home/raptor-lab-laptop2/.claude/skills/test-lua-tns/scripts/launch-emu.sh"

OUT_DIR="/tmp/fleet-test-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT_DIR"
LOG="$OUT_DIR/log.txt"

# Short alias for fbctl
fb() { "$FBCTL" --socket "$SOCK" "$@"; }

# Log and print
say() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" | tee -a "$LOG"; }

# --------------------------------------------------------------------
# Pick files based on mode
# --------------------------------------------------------------------
MODE="${1:-sample}"

if [[ "$MODE" == "--all" ]]; then
    mapfile -t FILES < <(ls "$TNS_DIR"/p0*.tns \
        | grep -E 'p0(2[3-9]|[3-8][0-9]|9[0-5])_' | sort)
elif [[ "$MODE" == "sample" || "$MODE" == "--sample" ]]; then
    FILES=(
        "$TNS_DIR/p023_classify_sep_x_over_y.tns"
        "$TNS_DIR/p029_population_growth.tns"
        "$TNS_DIR/p037_substitution_y_minus_x_plus_5.tns"
        "$TNS_DIR/p046_homogeneous_solve_quadratic.tns"
        "$TNS_DIR/p053_non_exact_mu_y3.tns"
        "$TNS_DIR/p057_undet_coef_linear.tns"
        "$TNS_DIR/p063_vp_exp.tns"
        "$TNS_DIR/p072_higher_order_complex_double.tns"
        "$TNS_DIR/p084_laplace_ivp_third_order.tns"
        "$TNS_DIR/p095_eigen_repeated_r5.tns"
    )
else
    FILES=("$@")
fi

say "Testing ${#FILES[@]} files. Output: $OUT_DIR"

# --------------------------------------------------------------------
# Helper: restart the emu cleanly
# --------------------------------------------------------------------
restart_emu() {
    pkill -KILL -x firebird-emu 2>/dev/null
    sleep 2
    bash "$LAUNCH_SCRIPT" > /dev/null
    sleep 20   # full boot from snapshot

    # Wake the CPU (touchpad tap)
    fb touchpad 0.5 0.5 true true  > /dev/null
    fb touchpad 0.5 0.5 false false > /dev/null
    sleep 2
}

# --------------------------------------------------------------------
# Helper: test one file
# --------------------------------------------------------------------
test_file() {
    local tns="$1"
    local name=$(basename "$tns" .tns)

    say "=== $name ==="

    # 1. Fresh emu
    restart_emu

    # 2. Upload (no --wait; we poll status for usblink)
    say "  uploading..."
    fb send "$tns" / > /dev/null 2>&1

    # Wait up to 30 seconds for USB link to come up
    for i in {1..30}; do
        sleep 1
        fb status 2>/dev/null | grep -q 'usblink: true' && break
    done

    # Extra wait for the file to actually land in YAFFS2
    sleep 5

    # 3. Dismiss the "Document Received" modal (click OK button in center)
    fb touchpad 0.5 0.5 true true  > /dev/null; sleep 0.2
    fb touchpad 0.5 0.5 true false > /dev/null
    sleep 1.5

    # 4. Navigate: home -> My Documents
    fb tap on  > /dev/null; sleep 1.5
    fb tap n2  > /dev/null; sleep 2

    # 4. Select the uploaded file. It's the ONLY file in the list, at position 2:
    #    row 0: My Documents folder (cursor starts here)
    #    row 1: Lua subfolder
    #    row 2: our file
    fb swipe down > /dev/null; sleep 0.3
    fb swipe down > /dev/null; sleep 0.3

    fb screenshot "$OUT_DIR/${name}_browser.png" > /dev/null

    # 5. Open via touchpad click (not Enter — Enter doesn't open files)
    fb touchpad 0.5 0.5 true true  > /dev/null; sleep 0.2
    fb touchpad 0.5 0.5 true false > /dev/null
    sleep 5

    # 6. Capture page 1.1
    fb screenshot "$OUT_DIR/${name}_p1.png" > /dev/null
    sleep 0.3

    # 7. Navigate to page 1.2 (for two-page docs) and capture
    fb page-next > /dev/null 2>&1
    sleep 2
    fb screenshot "$OUT_DIR/${name}_p2.png" > /dev/null

    # 8. Report size as a rough liveness signal
    local p1_size=$(stat -c %s "$OUT_DIR/${name}_p1.png" 2>/dev/null || echo 0)
    local p2_size=$(stat -c %s "$OUT_DIR/${name}_p2.png" 2>/dev/null || echo 0)
    say "  p1=$p1_size p2=$p2_size"
}

# --------------------------------------------------------------------
# Main loop
# --------------------------------------------------------------------
for tns in "${FILES[@]}"; do
    if [[ ! -f "$tns" ]]; then
        say "SKIP missing: $tns"
        continue
    fi
    test_file "$tns"
done

say "=========="
say "Done. Output: $OUT_DIR"
say "Review: ls $OUT_DIR/*_p1.png"
