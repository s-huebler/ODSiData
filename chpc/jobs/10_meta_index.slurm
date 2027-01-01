#!/bin/bash
#SBATCH -J meta_index
#SBATCH -N 1
#SBATCH -n 1
#SBATCH -c 1
#SBATCH --mem=8G
#SBATCH -t 00:30:00
#SBATCH -o /uufs/chpc.utah.edu/common/home/u1477302/Documents/ODSiData/chpc/logs/meta_index_%j.out
#SBATCH -e /uufs/chpc.utah.edu/common/home/u1477302/Documents/ODSiData/chpc/logs/meta_index_%j.err

# =============================================================================
# Rebuild MetaAnalysis/index.html after a meta_report array completes.
# Submitted by chpc/meta.sh with --dependency=afterany:<array-jobid>, so it
# runs whether or not every task succeeded.
# =============================================================================

set -euo pipefail

# Slurm runs a copy of this script from its spool dir, so BASH_SOURCE is
# unreliable. Land in SLURM_SUBMIT_DIR (the repo root when submitted
# correctly), export REPO_ROOT, and stop if chpc/config.sh isn't there.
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

load_r_env
Rscript "$REPO_ROOT/MetaAnalysis/build_index.R"
