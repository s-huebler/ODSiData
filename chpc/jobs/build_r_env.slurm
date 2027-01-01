#!/bin/bash
#SBATCH -J build_r_env
#SBATCH -N 1
#SBATCH -n 1
#SBATCH -c 8
#SBATCH --mem=32G
#SBATCH -t 4:00:00
#SBATCH -A notchpeak-shared-short
#SBATCH -p notchpeak-shared-short
#SBATCH -M notchpeak
#SBATCH -o /uufs/chpc.utah.edu/common/home/u1477302/Documents/ODSiData/chpc/logs/build_r_env_%j.out
#SBATCH -e /uufs/chpc.utah.edu/common/home/u1477302/Documents/ODSiData/chpc/logs/build_r_env_%j.err

# =============================================================================
# One-time R environment build for MetaAnalysis/ on CHPC.
#   * installs Quarto 1.10.18 (matches the local Mac) under $HOME/software/quarto
#     only if CHPC has no quarto module
#   * installs the R packages the pipeline needs into $META_R_LIB, pinned to
#     Bioconductor 3.21 and the 2026-12-31 Posit Package Manager CRAN snapshot
#     for Rocky Linux 8, so CRAN versions line up with this Mac
#   * verifies every package loads and fails on any mismatch in phyloseq,
#     maaslin3 or lme4 (the load-bearing stack)
#   * renders a small test doc with the same YAML as the report template, and
#     fails if the HTML is missing or has a sidecar asset folder
#
# Safe to rerun: Quarto install, R package install, and the test render all
# skip the work that has already been done. Submit once from the repo root:
#
#   sbatch chpc/jobs/build_r_env.slurm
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

QUARTO_VERSION="1.10.18"
BIOC_VERSION="3.21"
CRAN_SNAPSHOT="2026-12-31"
# Posit Package Manager Linux binary target. PPM does NOT publish an "rhel8"
# repo (that returned 404 for every request in build 18593779, so every CRAN
# install fell through to source and compiled against CHPC's shared library).
# manylinux_2_28 is PPM's rhel-8-compatible binary lane; its builds also
# bundle their system libraries, which makes them portable across CHPC
# generations. Probe dates backwards with:
#   curl -I "https://packagemanager.posit.co/cran/__linux__/manylinux_2_28/YYYY-MM-DD/src/contrib/PACKAGES.gz"
CRAN_URL="https://packagemanager.posit.co/cran/__linux__/manylinux_2_28/${CRAN_SNAPSHOT}"

mkdir -p "$REPO_ROOT/chpc/logs" "$META_R_LIB" "$QUARTO_HOME"

# -----------------------------------------------------------------------------
# 1) Quarto (tarball fallback only; no-op when a module is present)
# -----------------------------------------------------------------------------
module purge 2>/dev/null || true
if module spider "$QUARTO_MODULE" >/dev/null 2>&1; then
    echo "[$(date)] quarto module '$QUARTO_MODULE' available; skipping tarball install."
elif [[ -x "$QUARTO_HOME/bin/quarto" ]]; then
    echo "[$(date)] quarto already installed at $QUARTO_HOME/bin/quarto; skipping."
else
    echo "[$(date)] installing Quarto $QUARTO_VERSION tarball to $QUARTO_HOME ..."
    tmpdir="$(mktemp -d)"
    trap 'rm -rf "$tmpdir"' EXIT
    curl -fsSL \
        "https://github.com/quarto-dev/quarto-cli/releases/download/v${QUARTO_VERSION}/quarto-${QUARTO_VERSION}-linux-amd64.tar.gz" \
        -o "$tmpdir/quarto.tar.gz"
    tar -xzf "$tmpdir/quarto.tar.gz" -C "$QUARTO_HOME" --strip-components=1
    rm -rf "$tmpdir"
    trap - EXIT
fi

# -----------------------------------------------------------------------------
# 2) Load the real run-time environment (modules, PATH, BLAS thread pins)
# -----------------------------------------------------------------------------
load_r_env

# -----------------------------------------------------------------------------
# 3) Install R packages (idempotent: checks which are already present)
# -----------------------------------------------------------------------------
export BUILD_META_R_LIB="$META_R_LIB"
export BUILD_CRAN_URL="$CRAN_URL"
export BUILD_BIOC_VERSION="$BIOC_VERSION"
export BUILD_CORES="${SLURM_CPUS_PER_TASK:-8}"
export BUILD_VERSIONS_FILE="$REPO_ROOT/chpc/r_env_versions.tsv"

echo "[$(date)] installing R packages into $META_R_LIB ..."
Rscript - <<'RSCRIPT'
lib    <- Sys.getenv("BUILD_META_R_LIB")
cran   <- Sys.getenv("BUILD_CRAN_URL")
biocv  <- Sys.getenv("BUILD_BIOC_VERSION")
vers_f <- Sys.getenv("BUILD_VERSIONS_FILE")
ncpus  <- as.integer(Sys.getenv("BUILD_CORES", "8"))

dir.create(lib, recursive = TRUE, showWarnings = FALSE)

# -- Library isolation guard ------------------------------------------------
# load_r_env points R_ENVIRON / R_ENVIRON_USER at chpc/r/Renviron.isolated
# and R_PROFILE / R_PROFILE_USER at chpc/r/Rprofile.isolated, so CHPC's site
# startup files can't re-add /uufs/.../r8/RLibs/4.5.2 to .libPaths() after
# the shell-level R_LIBS_SITE=/nonexistent we also set. At this point
# .libPaths() must contain only META_R_LIB and R's own base library.
# Anything else means a startup file is still being sourced.
actual  <- normalizePath(.libPaths(),                              mustWork = FALSE)
allowed <- normalizePath(c(lib, R.home("library")),                mustWork = FALSE)
extra <- setdiff(actual, allowed)
if (length(extra)) {
  cat(".libPaths():\n"); for (p in .libPaths()) cat("  ", p, "\n", sep = "")
  stop("Unexpected entries on .libPaths(): ",
       paste(extra, collapse = ", "),
       ". Check that chpc/r/Renviron.isolated and chpc/r/Rprofile.isolated ",
       "are present in the repo and that load_r_env has been called (it ",
       "exports R_ENVIRON / R_ENVIRON_USER / R_PROFILE / R_PROFILE_USER).")
}
cat("library isolation OK; .libPaths():\n")
for (p in .libPaths()) cat("  ", p, "\n", sep = "")

# Posit Package Manager serves precompiled Linux binaries only when the
# client announces its platform via HTTPUserAgent. Without this, R silently
# falls back to source tarballs and tries to compile against whatever is on
# the system. The format is the one PPM documents.
options(
  HTTPUserAgent = sprintf(
    "R/%s R (%s)",
    getRversion(),
    paste(getRversion(), R.version$platform, R.version$arch, R.version$os)
  ),
  Ncpus = ncpus,
  repos = c(CRAN = cran),
  install.packages.compile.from.source = "never"
)

# "Is this package installed?" — look only in META_R_LIB, not in R's base
# library or any site library. `installed.packages(lib.loc = lib)` reads
# the given library directly and bypasses the internal cache, so it sees
# packages just installed in this session.
pkgs_in_lib <- function() {
  if (!dir.exists(lib)) return(character(0))
  tryCatch(rownames(installed.packages(lib.loc = lib)),
           error = function(e) character(0))
}
need <- function(p) !(p %in% pkgs_in_lib())

# After an install step, stop if any requested package is not in META_R_LIB.
require_in_lib <- function(pkgs, step) {
  miss <- pkgs[vapply(pkgs, need, logical(1))]
  if (length(miss)) {
    stop(step, " failed: missing from META_R_LIB: ",
         paste(miss, collapse = ", "))
  }
}

cran_pkgs <- c("dplyr", "tidyr", "tibble", "ggplot2", "ggExtra", "knitr",
               "vegan", "compositions", "tidygraph", "ggraph", "ape",
               "rmarkdown", "lme4")
bioc_pkgs <- c("phyloseq", "ggtree", "Biostrings", "sva", "maaslin3")

# -- CRAN index reachable? --------------------------------------------------
# If the snapshot URL is wrong (e.g. "rhel8" — PPM does not publish it),
# available.packages() returns a 0-row matrix and install.packages() silently
# installs nothing. Fail loudly instead.
cat("Checking CRAN index at ", cran, " ...\n", sep = "")
ap <- tryCatch(available.packages(repos = cran),
               error = function(e) { message(conditionMessage(e)); NULL })
if (is.null(ap) || !nrow(ap)) {
  stop("Could not read a usable CRAN index at ", cran,
       " -- check the __linux__/<name> / date in BUILD_CRAN_URL.")
}
cat("  index OK (", nrow(ap), " packages).\n", sep = "")

# -- Step: BiocManager + Bioconductor release lock --------------------------
if (need("BiocManager")) install.packages("BiocManager", lib = lib)
require_in_lib("BiocManager", "install BiocManager")
BiocManager::install(version = biocv, ask = FALSE, update = FALSE, lib = lib)
bm_ver <- as.character(BiocManager::version())
if (!identical(bm_ver, biocv)) {
  stop("BiocManager::version() is ", bm_ver, " after install(version = ",
       biocv, "). Install failed to lock the release; refusing to continue.")
}
cat("BiocManager release locked to ", biocv, "\n", sep = "")

# -- Step: CRAN packages ----------------------------------------------------
miss_cran <- cran_pkgs[vapply(cran_pkgs, need, logical(1))]
if (length(miss_cran)) {
  cat("Installing from CRAN snapshot: ", paste(miss_cran, collapse = ", "),
      "\n", sep = "")
  install.packages(miss_cran, lib = lib)
}
require_in_lib(cran_pkgs, "install CRAN packages")

# -- Step: Bioconductor packages (no GitHub fallback for maaslin3 -----------
#    the GitHub tip moves ahead of Bioc and pinned versions diverge).
miss_bioc <- bioc_pkgs[vapply(bioc_pkgs, need, logical(1))]
if (length(miss_bioc)) {
  cat("Installing from Bioconductor ", biocv, ": ",
      paste(miss_bioc, collapse = ", "), "\n", sep = "")
  BiocManager::install(miss_bioc, ask = FALSE, update = FALSE, lib = lib)
}
require_in_lib(bioc_pkgs, "install Bioconductor packages")

# -- Reinstall critical packages when META_R_LIB's version drifts from -----
#    r_env_versions.tsv. Use package_version() so "2.1.0" and "2.1-0" are
#    equal (lme4 on PPM is tagged with a hyphen).
mac <- read.table(vers_f, header = TRUE, sep = "\t", stringsAsFactors = FALSE)
v_eq <- function(a, b) {
  if (is.na(a) || is.na(b)) return(FALSE)
  tryCatch(package_version(a) == package_version(b),
           error = function(e) FALSE)
}
for (p in c("phyloseq", "maaslin3", "lme4")) {
  want_row <- mac[mac$package == p, , drop = FALSE]
  if (!nrow(want_row)) next
  want <- want_row$version[1]
  ip   <- installed.packages(lib.loc = lib)
  have <- if (p %in% rownames(ip)) ip[p, "Version"] else NA_character_
  if (!v_eq(have, want)) {
    cat("Reinstalling ", p, " in META_R_LIB: have ",
        if (is.na(have)) "none" else have, ", want ", want, "\n", sep = "")
    if (p %in% bioc_pkgs) {
      BiocManager::install(p, ask = FALSE, update = FALSE, lib = lib,
                           force = TRUE)
    } else {
      install.packages(p, lib = lib)
    }
  }
}
require_in_lib(c(cran_pkgs, bioc_pkgs, "BiocManager"), "final install check")
cat("All packages present in ", lib, "\n", sep = "")
RSCRIPT

# -----------------------------------------------------------------------------
# 4) Load every package, and compare versions to r_env_versions.tsv
# -----------------------------------------------------------------------------
echo "[$(date)] verifying installed versions against $BUILD_VERSIONS_FILE ..."
Rscript - <<'RSCRIPT'
# .libPaths() is already correct because load_r_env set R_LIBS_USER. The
# install step above already verified there are no surprise libraries.
mac <- read.table(Sys.getenv("BUILD_VERSIONS_FILE"),
                  header = TRUE, sep = "\t", stringsAsFactors = FALSE)

v_eq <- function(a, b) {
  if (is.na(a) || is.na(b)) return(FALSE)
  tryCatch(package_version(a) == package_version(b),
           error = function(e) FALSE)
}

rows <- lapply(seq_len(nrow(mac)), function(i) {
  p <- mac$package[i]
  v <- tryCatch({ suppressPackageStartupMessages(library(p, character.only = TRUE))
                  as.character(packageVersion(p)) },
                error = function(e) NA_character_)
  data.frame(package = p, mac_version = mac$version[i], chpc_version = v,
             stringsAsFactors = FALSE)
})
cmp <- do.call(rbind, rows)
cmp$match <- vapply(seq_len(nrow(cmp)),
                    function(i) v_eq(cmp$mac_version[i], cmp$chpc_version[i]),
                    logical(1))
print(cmp, row.names = FALSE)

failed_to_load <- cmp$package[is.na(cmp$chpc_version)]
if (length(failed_to_load)) {
  stop("Packages that failed to load: ", paste(failed_to_load, collapse = ", "))
}

critical <- c("phyloseq", "maaslin3", "lme4")
bad_crit <- cmp[cmp$package %in% critical & !cmp$match, , drop = FALSE]
if (nrow(bad_crit)) {
  stop("Critical packages differ from this Mac:\n",
       paste(capture.output(print(bad_crit, row.names = FALSE)), collapse = "\n"))
}

# Non-critical differences are reported but never stop the build. The
# version mismatches come up at the report-rendering level, where a
# ggplot2-scale-name change is a headache but not a wrong statistic.
other_diff <- cmp[!cmp$package %in% critical & !cmp$match, , drop = FALSE]
if (nrow(other_diff)) {
  cat("NOTE: non-critical packages differ from this Mac (reported, not fatal):\n")
  print(other_diff, row.names = FALSE)
}
cat("All packages load; critical versions match this Mac.\n")
RSCRIPT

# -----------------------------------------------------------------------------
# 5) Render a small test document with the same YAML as report.qmd
# -----------------------------------------------------------------------------
echo "[$(date)] rendering test document ..."
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT
cat > "$TEST_DIR/test.qmd" <<'QMD'
---
title: "R env self-test"
format:
  html:
    toc: true
    toc-depth: 3
    embed-resources: true
    code-fold: true
    fig-align: center
params:
  message: "default"
execute:
  echo: false
  warning: false
  message: false
---

**Parameter:** `r params$message`

::: {.panel-tabset}

## Figure

```{r}
library(ggplot2)
ggplot(mtcars, aes(mpg, hp, colour = factor(cyl))) +
  geom_point(size = 2) +
  labs(x = "mpg", y = "hp", colour = "cylinders")
```

## Table

```{r}
knitr::kable(head(mtcars), caption = "First six rows of mtcars.")
```

:::
QMD

(
    cd "$TEST_DIR"
    quarto render test.qmd -P message:portable
)

if [[ ! -f "$TEST_DIR/test.html" ]]; then
    echo "ERROR: quarto render did not produce test.html" >&2
    exit 1
fi
if [[ -d "$TEST_DIR/test_files" ]]; then
    echo "ERROR: $TEST_DIR/test_files/ exists; the HTML is not self-contained." >&2
    exit 1
fi
test_size=$(wc -c < "$TEST_DIR/test.html")
if (( test_size < 20000 )); then
    echo "ERROR: test.html is suspiciously small ($test_size bytes)." >&2
    exit 1
fi
# Inline `r params$message` with -P message:portable must substitute the
# parameter. Missing 'portable' means the knit happened with the default,
# the -P flag was dropped, or (on CHPC's Quarto 1.3.450) the doc used the
# 1.4+ `{r} ...` syntax.
if ! grep -q 'portable' "$TEST_DIR/test.html"; then
    echo "ERROR: 'portable' not found in test.html — parameter substitution failed." >&2
    exit 1
fi
echo "[$(date)] test render OK ($test_size bytes, self-contained, no sidecar dir, parameter substituted)."

echo "[$(date)] build_r_env complete. Sourced env lives at:"
echo "           R_LIBS_USER = $R_LIBS_USER"
echo "           ODSI_ROOT   = $ODSI_ROOT"
echo "           quarto      = $(command -v quarto)"
