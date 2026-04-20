#!/usr/bin/env bash
# fleet-test.sh v3 — robust per-file nav: always scroll to top before counting down.

set -u
MODE="${1:-sample}"

FB_BIN="/home/raptor-lab-laptop2/ti_nspire/firebird/tools/fbctl"
SOCK="/tmp/fb.sock"
FB() { "$FB_BIN" --socket "$SOCK" "$@"; }

TNS_DIR="/home/raptor-lab-laptop2/ti_nspire/ti_nspire/out"
OUT="/tmp/fleet-test-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"
LOG="$OUT/test.log"
log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" | tee -a "$LOG"; }

if [[ "$MODE" == "--all" ]]; then
    mapfile -t FILES < <(ls "$TNS_DIR"/p0*.tns | grep -E 'p0(2[3-9]|[3-8][0-9]|9[0-5])_' | sort)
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

log "Fleet test v3 starting. Output: $OUT. Files: ${#FILES[@]}"

if ! pgrep -x firebird-emu >/dev/null 2>&1; then
    log "Launching emu..."
    bash /home/raptor-lab-laptop2/.claude/skills/test-lua-tns/scripts/launch-emu.sh >/dev/null
    sleep 25
fi

# Forcefully close any open doc and dismiss modals
reset_to_home() {
    # Repeatedly press esc to back out of menus/modals
    for i in 1 2 3; do FB tap esc >/dev/null; sleep 0.15; done
    # Press on to guarantee home screen
    FB tap on >/dev/null; sleep 1.5
    # If a modal appeared (e.g., Document Received OK button), dismiss via click
    FB touchpad 0.5 0.5 true true >/dev/null; sleep 0.1
    FB touchpad 0.5 0.5 true false >/dev/null
    sleep 0.5
    FB tap on >/dev/null; sleep 1.5
}

# Wake CPU
FB touchpad 0.5 0.5 true true >/dev/null
FB touchpad 0.5 0.5 false false >/dev/null
sleep 2

reset_to_home
FB screenshot "$OUT/_pretest_home.png" >/dev/null

# PHASE 1: batch upload
log "PHASE 1: uploading ${#FILES[@]} files..."
for tns in "${FILES[@]}"; do
    [[ -f "$tns" ]] || continue
    name=$(basename "$tns" .tns)
    log "  uploading $name"
    FB send "$tns" / >/dev/null 2>&1
    sleep 6
done
log "  batch done. Settling..."
sleep 5

# Click OK on any "Document Received" modal from the last upload
FB tap on >/dev/null; sleep 1.5
FB touchpad 0.5 0.5 true true >/dev/null; sleep 0.1
FB touchpad 0.5 0.5 true false >/dev/null
sleep 1.5
FB tap esc >/dev/null; sleep 0.5
FB tap on >/dev/null; sleep 1.5

FB tap n2 >/dev/null; sleep 2
FB screenshot "$OUT/_after_batch_upload.png" >/dev/null
log "  post-upload browser state saved"

# PHASE 2: per-file open + screenshot
log "PHASE 2: opening each file..."
PASS=0
FAIL=0
INDEX=0

for tns in "${FILES[@]}"; do
    [[ -f "$tns" ]] || continue
    name=$(basename "$tns" .tns)
    log "=== [$((INDEX+1))/${#FILES[@]}] $name ==="

    # Close any open doc aggressively
    reset_to_home
    FB tap n2 >/dev/null; sleep 2

    # Scroll to TOP: swipe up many times to ensure cursor is on Unsaved Document
    for ((i=0; i<30; i++)); do
        FB swipe up >/dev/null
        sleep 0.08
    done
    sleep 0.5

    # Now cursor is at top (typically "My Documents" row, or "Unsaved Document" if present).
    # Files layout after extensive swipe-up:
    #   row 0: My Documents (folder header)
    #   row 1: Lua (empty subfolder)
    #   row 2..N: files alphabetical
    # So Nth file (INDEX=0 for first) is at (2 + INDEX) swipes down.
    swipes=$((2 + INDEX))
    for ((i=0; i<swipes; i++)); do
        FB swipe down >/dev/null
        sleep 0.12
    done
    sleep 0.8

    FB screenshot "$OUT/${name}_browser.png" >/dev/null
    sleep 0.3

    # Click-open
    FB touchpad 0.5 0.5 true true >/dev/null; sleep 0.2
    FB touchpad 0.5 0.5 true false >/dev/null
    sleep 5

    # Check for save modal (size ~12-14K)
    FB screenshot "$OUT/${name}_afterclick.png" >/dev/null
    sz=$(stat -c %s "$OUT/${name}_afterclick.png" 2>/dev/null || echo 0)
    if [[ $sz -gt 10000 && $sz -lt 20000 ]]; then
        log "  dismiss modal (sz=$sz)"
        FB tap tab >/dev/null; sleep 0.3
        FB touchpad 0.5 0.5 true true >/dev/null; sleep 0.2
        FB touchpad 0.5 0.5 true false >/dev/null
        sleep 3
    fi

    FB screenshot "$OUT/${name}_p1.png" >/dev/null
    sleep 0.3
    FB page-next >/dev/null 2>&1
    sleep 2
    FB screenshot "$OUT/${name}_p2.png" >/dev/null
    sleep 0.3

    p1_sz=$(stat -c %s "$OUT/${name}_p1.png" 2>/dev/null || echo 0)
    p2_sz=$(stat -c %s "$OUT/${name}_p2.png" 2>/dev/null || echo 0)
    log "  p1=$p1_sz p2=$p2_sz"
    if [[ $p1_sz -gt 5000 ]]; then
        PASS=$((PASS+1))
    else
        FAIL=$((FAIL+1))
    fi

    INDEX=$((INDEX+1))
done

log "=========="
log "Done. PASS=$PASS FAIL=$FAIL"
log "Artifacts: $OUT"

{
    echo "# Fleet test summary (v3)"
    echo "- Mode: $MODE"
    echo "- Files: ${#FILES[@]}"
    echo "- PASS: $PASS / FAIL: $FAIL"
    echo "- Output: \`$OUT\`"
    echo ""
    echo "## Screenshots"
    for tns in "${FILES[@]}"; do
        name=$(basename "$tns" .tns)
        echo "- $name: browser=\`${name}_browser.png\` p1=\`${name}_p1.png\` p2=\`${name}_p2.png\`"
    done
} > "$OUT/SUMMARY.md"
