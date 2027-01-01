#!/bin/bash
#SBATCH -J meta_report
#SBATCH -N 1
#SBATCH -n 1
#SBATCH -o /uufs/chpc.utah.edu/common/home/u1477302/Documents/ODSiData/chpc/logs/meta_%A_%a.out
#SBATCH -e /uufs/chpc.utah.edu/common/home/u1477302/Documents/ODSiData/chpc/logs/meta_%A_%a.err

# =============================================================================
# One array task = one MetaAnalysis run. Fits (with --if-needed or --force)
# and/or renders the HTML report. Submitted by chpc/meta.sh, which passes
# RUN_LIST, STAGE and FORCE via --export=ALL. Allocation, cpus, mem, time
# and the --array spec all come from that submit call.
# =============================================================================

set -euo pipefail

JOB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$JOB_DIR/../.." && pwd)"
# shellcheck disable=SC1091
source "$REPO_ROOT/chpc/config.sh"

: "${RUN_LIST:?RUN_LIST must be set (path to run-list file; chpc/meta.sh writes it)}"
: "${STAGE:=all}"
: "${FORCE:=0}"

case "$STAGE" in
    all|fit|render) ;;
    *) echo "ERROR: STAGE must be one of all|fit|render (got '$STAGE')" >&2; exit 1 ;;
esac

[[ -f "$RUN_LIST" ]] \
    || { echo "ERROR: RUN_LIST not found: $RUN_LIST" >&2; exit 1; }
: "${SLURM_ARRAY_TASK_ID:?must be run as an array task}"

RUN_NAME="$(sed -n "${SLURM_ARRAY_TASK_ID}p" "$RUN_LIST")"
[[ -n "$RUN_NAME" ]] \
    || { echo "ERROR: no run on line $SLURM_ARRAY_TASK_ID of $RUN_LIST" >&2; exit 1; }

RUN_DIR="$REPO_ROOT/MetaAnalysis/runs/$RUN_NAME"
[[ -d "$RUN_DIR" ]] \
    || { echo "ERROR: run dir not found: $RUN_DIR" >&2; exit 1; }

# Per-task scratch TMPDIR under $WORK_BASE, removed on exit so the node has a
# clean slate even if this task was preempted and rerun. Each array task gets a
# unique folder keyed on $SLURM_ARRAY_JOB_ID / $SLURM_ARRAY_TASK_ID.
export TMPDIR="$WORK_BASE/tmp/meta_${SLURM_ARRAY_JOB_ID}_${SLURM_ARRAY_TASK_ID}"
mkdir -p "$TMPDIR"
trap 'rm -rf "$TMPDIR"' EXIT

load_r_env

CORES="${SLURM_CPUS_PER_TASK:-1}"
echo "============================================================"
echo "[$(date)] run   = $RUN_NAME"
echo "[$(date)] node  = $(hostname)"
echo "[$(date)] cores = $CORES"
echo "[$(date)] stage = $STAGE  (force = $FORCE)"
echo "[$(date)] dir   = $RUN_DIR"
echo "============================================================"

# Time one step and echo its wall time to the job log.
_time_step() {
    local label="$1"; shift
    local t0 t1
    t0=$(date +%s)
    echo "[$(date)] ---> $label"
    "$@"
    t1=$(date +%s)
    printf '[%s] <--- %s (%ds)\n' "$(date)" "$label" "$(( t1 - t0 ))"
}

FIT_FLAG="--if-needed"
[[ "$FORCE" == "1" ]] && FIT_FLAG="--force"

case "$STAGE" in
    all)
        _time_step "fit ($FIT_FLAG)" \
            Rscript "$REPO_ROOT/MetaAnalysis/run_fit.R" "$RUN_DIR" "$FIT_FLAG"
        _time_step "render" \
            Rscript "$REPO_ROOT/MetaAnalysis/render_report.R" "$RUN_DIR"
        ;;
    fit)
        _time_step "fit ($FIT_FLAG)" \
            Rscript "$REPO_ROOT/MetaAnalysis/run_fit.R" "$RUN_DIR" "$FIT_FLAG"
        ;;
    render)
        _time_step "render" \
            Rscript "$REPO_ROOT/MetaAnalysis/render_report.R" "$RUN_DIR"
        ;;
esac

echo "[$(date)] done."
