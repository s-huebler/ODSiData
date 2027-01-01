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

JOB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$JOB_DIR/../.." && pwd)"
# shellcheck disable=SC1091
source "$REPO_ROOT/chpc/config.sh"

load_r_env
Rscript "$REPO_ROOT/MetaAnalysis/build_index.R"
