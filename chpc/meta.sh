#!/usr/bin/env bash
# =============================================================================
# chpc/meta.sh — submit MetaAnalysis reports (fit + render) as a Slurm array.
#
# One task per run. Defaults target notchpeak-shared-short with throttle 2
# (that partition's running-job limit). After the array, a small follow-up
# job with an afterany dependency rebuilds MetaAnalysis/index.html.
#
# Usage (run from the repo root on CHPC):
#   ./chpc/meta.sh <run> [<run> ...]       named runs
#   ./chpc/meta.sh --pending               runs missing any result file or report.html
#   ./chpc/meta.sh --all                   every run with a params.R
#
# Options:
#   --stage all|fit|render    which step(s) to run (default: all)
#   --force                   pass --force to run_fit.R (otherwise --if-needed)
#   --dry-run                 print the sbatch invocations without submitting
#
# Overridable env vars (defaults in parentheses):
#   META_CLUSTER   (notchpeak)
#   META_ACCOUNT   (notchpeak-shared-short)
#   META_PARTITION (notchpeak-shared-short)
#   META_CORES     (8)
#   META_MEM       (24G)
#   META_TIME      (02:00:00)
#   META_THROTTLE  (2)
# =============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"
# shellcheck disable=SC1091
source chpc/config.sh
check_allocation

META_CLUSTER="${META_CLUSTER:-notchpeak}"
META_ACCOUNT="${META_ACCOUNT:-notchpeak-shared-short}"
META_PARTITION="${META_PARTITION:-notchpeak-shared-short}"
META_CORES="${META_CORES:-8}"
META_MEM="${META_MEM:-24G}"
META_TIME="${META_TIME:-02:00:00}"
META_THROTTLE="${META_THROTTLE:-2}"
META_JOB="chpc/jobs/10_meta_report.slurm"
INDEX_JOB="chpc/jobs/10_meta_index.slurm"

STAGE="all"
FORCE=0
DRY_RUN=0
declare -a REQUESTED=()

while (( $# )); do
    case "$1" in
        --stage)     STAGE="${2:?--stage needs a value}"; shift 2 ;;
        --stage=*)   STAGE="${1#*=}"; shift ;;
        --force)     FORCE=1; shift ;;
        --dry-run)   DRY_RUN=1; shift ;;
        --pending)   REQUESTED+=("__PENDING__"); shift ;;
        --all)       REQUESTED+=("__ALL__"); shift ;;
        -h|--help)   sed -n '2,/^# ===*$/p' "${BASH_SOURCE[0]}"; exit 0 ;;
        --*)         echo "Unknown option: $1" >&2; exit 1 ;;
        *)           REQUESTED+=("$1"); shift ;;
    esac
done

case "$STAGE" in
    all|fit|render) ;;
    *) echo "Unknown --stage '$STAGE' (expected: all|fit|render)" >&2; exit 1 ;;
esac

if (( ${#REQUESTED[@]} == 0 )); then
    echo "usage: chpc/meta.sh <run>... | --pending | --all   [--stage ...] [--force] [--dry-run]" >&2
    exit 1
fi

RUNS_DIR="$REPO_ROOT/MetaAnalysis/runs"
MARKERS=( model_results.rds model_input.rds run_record.txt session_info.txt )

_has_results() {
    local r="$1" d="$RUNS_DIR/$1/results"
    local m
    for m in "${MARKERS[@]}"; do
        [[ -f "$d/$m" ]] || return 1
    done
    return 0
}

# --- Expand --pending / --all / named-runs into one concrete RUNS list ------
declare -a RUNS=()
for token in "${REQUESTED[@]}"; do
    case "$token" in
        __ALL__)
            while IFS= read -r -d '' p; do
                RUNS+=("$(basename "$(dirname "$p")")")
            done < <(find "$RUNS_DIR" -maxdepth 2 -mindepth 2 -name params.R -print0 | sort -z)
            ;;
        __PENDING__)
            while IFS= read -r -d '' p; do
                r="$(basename "$(dirname "$p")")"
                if ! _has_results "$r" || [[ ! -f "$RUNS_DIR/$r/report.html" ]]; then
                    RUNS+=("$r")
                fi
            done < <(find "$RUNS_DIR" -maxdepth 2 -mindepth 2 -name params.R -print0 | sort -z)
            ;;
        *)
            d="$RUNS_DIR/$token"
            if [[ ! -d "$d" ]]; then
                echo "ERROR: run not found at $d" >&2; exit 1
            fi
            if [[ ! -f "$d/params.R" ]]; then
                echo "ERROR: missing params.R at $d/params.R" >&2; exit 1
            fi
            RUNS+=("$token")
            ;;
    esac
done

if (( ${#RUNS[@]} == 0 )); then
    echo "ERROR: empty run list (nothing matched --pending / --all)." >&2
    exit 1
fi

# Dedupe while preserving order. No associative arrays: macOS bash is 3.2.
declare -a UNIQ=()
for r in "${RUNS[@]}"; do
    dup=0
    if (( ${#UNIQ[@]} )); then
        for u in "${UNIQ[@]}"; do
            [[ "$u" == "$r" ]] && { dup=1; break; }
        done
    fi
    (( dup == 0 )) && UNIQ+=("$r")
done
RUNS=("${UNIQ[@]}")

# --- Sanity-check debiasm runs: the fit's corrected.rds must exist locally --
# Read correction, subcohort, outcome from params.R with sed — no R on the
# login node, per CLAUDE.md login-node policy. Expected format:
#   correction = "debiasm",
_param_val() {
    sed -nE "s/^[[:space:]]*$2[[:space:]]*=[[:space:]]*\"([^\"]+)\".*/\1/p" "$1" | head -1
}
_debiasm_folder() {
    case "$1" in
        baseline)             echo "Baseline" ;;
        full_fu)              echo "Full_FU" ;;
        early_fu)             echo "Early_FU" ;;
        trans_to_engraftment) echo "Trans_to_Engraftment" ;;
        *)                    echo "" ;;
    esac
}
for r in "${RUNS[@]}"; do
    pf="$RUNS_DIR/$r/params.R"
    corr="$(_param_val "$pf" correction)"
    if [[ "$corr" == "debiasm" ]]; then
        sub="$(_param_val "$pf" subcohort)"
        out="$(_param_val "$pf" outcome)"
        folder="$(_debiasm_folder "$sub")"
        [[ -n "$folder" ]] \
            || { echo "ERROR: $r has unknown subcohort '$sub' in $pf" >&2; exit 1; }
        corr_rds="$REPO_ROOT/Correcting/DebiasM/saved/$folder/Original_Objective/$out/corrected.rds"
        if [[ ! -f "$corr_rds" ]]; then
            echo "ERROR: $r uses correction=debiasm but $corr_rds is missing." >&2
            echo "       DEBIAS-M fits are never started inside a Slurm job." >&2
            echo "       Fit locally, then rsync Correcting/DebiasM/saved/ to CHPC." >&2
            exit 1
        fi
    fi
done

# --- Write a unique run-list file under chpc/logs/ so sbatch can export it ---
mkdir -p chpc/logs
RUN_LIST="$(mktemp chpc/logs/meta_runs.XXXXXX)"
printf '%s\n' "${RUNS[@]}" > "$RUN_LIST"
N=${#RUNS[@]}

echo "=== chpc/meta.sh ==="
echo "  stage      : $STAGE  (force=$FORCE)"
echo "  cluster    : $META_CLUSTER"
echo "  account    : $META_ACCOUNT"
echo "  partition  : $META_PARTITION"
echo "  cores/mem  : $META_CORES / $META_MEM"
echo "  time       : $META_TIME"
echo "  array size : $N  (throttle $META_THROTTLE)"
echo "  run list   : $RUN_LIST"
echo "  runs:"
printf '    %s\n' "${RUNS[@]}"

# --- Build the sbatch invocations -------------------------------------------
SB=(sbatch -A "$META_ACCOUNT" -p "$META_PARTITION" --parsable
    --export=ALL,RUN_LIST="$RUN_LIST",STAGE="$STAGE",FORCE="$FORCE"
    --array="1-${N}%${META_THROTTLE}"
    --cpus-per-task="$META_CORES"
    --mem="$META_MEM"
    --time="$META_TIME")
[[ -n "$META_CLUSTER" ]] && SB+=(--clusters="$META_CLUSTER")
SB+=("$META_JOB")

SB_INDEX=(sbatch -A "$META_ACCOUNT" -p "$META_PARTITION" --parsable --export=ALL)
[[ -n "$META_CLUSTER" ]] && SB_INDEX+=(--clusters="$META_CLUSTER")

if (( DRY_RUN )); then
    echo
    echo "DRY RUN (array):"
    printf '  %q' "${SB[@]}"; echo
    echo "DRY RUN (index, with afterany on the array's job id):"
    printf '  %q' "${SB_INDEX[@]}" "--dependency=afterany:<array-jobid>" "$INDEX_JOB"
    echo
    exit 0
fi

array_id=$("${SB[@]}"); array_id=${array_id%%;*}
echo "Submitted meta_report array: job $array_id (1-$N%$META_THROTTLE)"

SB_INDEX+=(--dependency="afterany:${array_id}" "$INDEX_JOB")
idx_id=$("${SB_INDEX[@]}"); idx_id=${idx_id%%;*}
echo "Submitted meta_index: job $idx_id (afterany $array_id)"

echo
echo "Track: squeue -M ${META_CLUSTER:-all} -u \$USER    Logs: chpc/logs/meta_*"
