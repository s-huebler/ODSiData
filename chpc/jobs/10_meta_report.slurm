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

# Slurm runs a copy of this script from its spool dir, so BASH_SOURCE points
# at the spool — follow 07_merge.slurm's pattern: land in SLURM_SUBMIT_DIR
# (the repo root when submitted correctly), export REPO_ROOT, and stop with a
# clear message if chpc/config.sh isn't next to us.
cd "${SLURM_SUBMIT_DIR:-.}"
export REPO_ROOT
REPO_ROOT="$(pwd)"
if [[ ! -f chpc/config.sh ]]; then
    echo "ERROR: chpc/config.sh not found at $REPO_ROOT." >&2
    echo "       Submit from the repo root (or set SLURM_SUBMIT_DIR=<repo-root>)." >&2
    exit 1
fi
# shellcheck disable=SC1091
source chpc/config.sh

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

# Library isolation guard (mirrors chpc/jobs/build_r_env.slurm). load_r_env
# points R_ENVIRON / R_ENVIRON_USER / R_PROFILE / R_PROFILE_USER at the
# chpc/r/*.isolated substitutes so CHPC's site startup files can't re-add
# their /uufs/.../r8/RLibs/4.5.2 library (Bioc 3.22) over our Bioc 3.21
# fits. If .libPaths() has anything beyond META_R_LIB and R's base library
# here, one of those startup redirects isn't in effect.
Rscript - <<'RSCRIPT'
meta <- Sys.getenv("META_R_LIB")
actual  <- normalizePath(.libPaths(),                    mustWork = FALSE)
allowed <- normalizePath(c(meta, R.home("library")),     mustWork = FALSE)
extra <- setdiff(actual, allowed)
if (length(extra)) {
  cat(".libPaths():\n"); for (p in .libPaths()) cat("  ", p, "\n", sep = "")
  stop("Unexpected entries on .libPaths(): ",
       paste(extra, collapse = ", "),
       ". Check that chpc/r/Renviron.isolated and chpc/r/Rprofile.isolated ",
       "are present in the repo and that load_r_env has been called (it ",
       "exports R_ENVIRON / R_ENVIRON_USER / R_PROFILE / R_PROFILE_USER).")
}
cat("library isolation OK (", length(actual), " entries)\n", sep = "")
RSCRIPT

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
