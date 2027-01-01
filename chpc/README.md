# CHPC preprocessing workflow

Runs the 16S preprocessing pipeline — everything from `Preprocessing.qmd` **up
to (not including) the BLAST Analysis section** — on the University of Utah CHPC
via SLURM. The heavy, long-running steps (SRA download of hundreds of runs, and
DADA2 denoising) run on compute nodes; BLAST decontamination stays local because
it needs your `~/blast_databases` and rBLAST.

CHPC is native x86 Linux, so **no Rosetta** here (that's only for QIIME2 on the
Mac). QIIME2 is loaded via `module load` on CHPC.

## What runs where

| Stage | Where | Script |
|-------|-------|--------|
| Fetch SRA runs (`prefetch` + `fasterq-dump`) | CHPC (job array) | `jobs/01_fetch.slurm` |
| Build manifest + import + demux summary | CHPC | `jobs/02_import.slurm` |
| *(inspect `demux_viz.qzv`)* | local | — |
| **Trim** primers with cutadapt → demux_trimmed summary | CHPC | `jobs/03_trim_paired.slurm` |
| *(inspect `demux_trimmed_viz.qzv`, set trunc lengths)* | local | — |
| **Denoise** (DADA2/Deblur) → summaries → export FASTA | CHPC | `jobs/04_dada2_paired.slurm` |
| **BLAST** human decontam + 16S classification | **local Mac** | `<Study>/Preprocessing.qmd` |
| **QC gate** — GG2 classify-consensus-vsearch, drop unconfident ASVs | CHPC | `jobs/05_qc.slurm` |
| **Map** ASVs onto the GG2 backbone (non-v4-16s) | CHPC | `jobs/06_gg2_map.slurm` |
| Filtering, trees, downstream taxonomy | local Mac | `<Study>/Preprocessing.qmd` |

The stages after import are **layout-aware** — the study file's `LAYOUT`
(`paired`/`single`) and `DENOISER` (`deblur`/`pyro`/`dada2-single`) pick the
matching jobs, so you always call the generic `trim` and `denoise` stages:

| Layout | Import | Trim | Denoise |
|--------|--------|------|---------|
| `paired` | `02_import.slurm` | `03_trim_paired.slurm` | `04_dada2_paired.slurm` |
| `single` + `deblur` | `02_import_single.slurm` | `03_trim_single.slurm` | `04_deblur.slurm` |
| `single` + `pyro` | `02_import_single.slurm` | `03_trim_single.slurm` | `04_dada2_pyro.slurm` |
| `single` + `dada2-single` | `02_import_single.slurm` | `03_trim_single.slurm` | `04_dada2_single.slurm` |

Import, trim, and denoise are split on purpose. `02_import` stops at
`demux_viz.qzv` so you can read the quality plots. **Trim** (cutadapt) then
strips primers by sequence into `demux_trimmed.qza` and writes a fresh
`demux_trimmed_viz.qzv` so you can choose `--p-trunc-len` on the primer-free
reads. If no primers are set in the study file the trim stage is a no-op and
denoise falls back to the raw `demux.qza`. The **denoise** job auto-detects
`demux_trimmed.qza` (prefers it, else raw demux), exports `rep-seqs.qza` to
`dna-sequences.fasta`, and copies it plus `table.qza` / `rep-seqs.qza` /
`stats.qza` and the `.qzv` summaries back into `<Study>/QiimeData/`. That FASTA
is exactly the input the BLAST chunk expects.

## The loop (develop local → push → pull → submit → retrieve)

```
# --- on your Mac ---------------------------------------------------------
# 1. edit params for the study, commit, push
git add chpc/ Artacho2024/RawData/run_accessions.txt
git commit -m "[Artacho2024] add CHPC preprocessing config"
git push

# --- on CHPC -------------------------------------------------------------
ssh <uid>@notchpeak.chpc.utah.edu
cd ~/Documents/ODSi/ODSiData          # your checkout
git pull
./chpc/submit.sh Artacho2024          # fetch array -> import (chained), then STOPS
squeue -u $USER                       # watch progress; logs in chpc/logs/

# import copies demux_viz.qzv into Artacho2024/QiimeData/. Inspect it (view.qiime2.org
# or 'qiime tools view').
./chpc/submit.sh Artacho2024 trim     # cutadapt primer removal (skip if no primers set)

# trim copies demux_trimmed_viz.qzv into Artacho2024/QiimeData/. Inspect it, then set
# TRUNC_LEN_F/TRUNC_LEN_R in chpc/studies/Artacho2024.sh.
./chpc/submit.sh Artacho2024 denoise  # denoise with your chosen trunc lengths

# when DADA2 finishes it has copied artifacts into Artacho2024/QiimeData/
git add Artacho2024/QiimeData chpc/studies/Artacho2024.sh
git commit -m "[Artacho2024] DADA2 table/rep-seqs from CHPC"
git push

# --- back on your Mac ----------------------------------------------------
git pull
# open Artacho2024/Preprocessing.qmd and run the BLAST Analysis section onward

# --- back on CHPC: Greengenes2 mapping (runs AFTER the local BLAST step) --
./chpc/submit.sh Artacho2024 qc       # GG2 classify gate; inspect Mapped/qc-*_viz.qzv
./chpc/submit.sh Artacho2024 map      # map the survivors onto the GG2 backbone
```

## First-time setup on CHPC

1. **Set your allocation.** `chpc/config.sh` defaults to `CHPC_ACCOUNT=qiaox` on
   `CHPC_PARTITION=lonepeak-shared` via `CHPC_CLUSTER=lonepeak` — a shared,
   generous-walltime partition that usually has free nodes. Override any of the
   three at submit time; see "Partitions, clusters & queue waits" below.
2. **Modules** are already set in `config.sh`:
   `sra-toolkit/3.1.1` for downloads, and `anaconda3/2023.03` + `qiime2/2023.5`
   for QIIME2 (anaconda must load first). If those version tags ever change on
   CHPC, run `module spider qiime2` / `module spider sra` and update the
   `load_*_env` functions. Note CHPC runs QIIME2 **2023.5** vs **2025.4** on the
   Mac — artifacts read forward fine, but keep versions noted in the .qmd.
3. Scratch: large files go to `/scratch/general/vast/$USER/ODSiData/<Study>/`
   (override with `SCRATCH_BASE`). Scratch is auto-scrubbed after ~60 days.

## Adding a new study

```
cp chpc/studies/_template.sh chpc/studies/Liu2017.sh
# edit STUDY, DADA2 trim/trunc (verify vs demux_viz.qzv), threads, metadata
./chpc/submit.sh Liu2017
```

## Partitions, clusters & queue waits

These jobs use a few cores + tens of GB — a fraction of a node — so they run on
**shared** partitions, not whole-node ones. Requesting a whole-node partition
makes Slurm wait for an *entire* free node, the main cause of long queue waits
(see CHPC's [slurm-priority-scores](https://www.chpc.utah.edu/documentation/software/slurm-priority-scores.php)).

**Each cluster runs its own Slurm controller,** so a partition is only valid on
its own cluster — submitting a notchpeak/lonepeak partition from a kingspeak
login context fails with `invalid partition specified`. `submit.sh` handles this
through three env vars (defaults in `config.sh`, overridable at submit time):

| Var | Default | Meaning |
|-----|---------|---------|
| `CHPC_CLUSTER` | `lonepeak` | scheduler to submit to (`sbatch --clusters=`); `""` = your login cluster |
| `CHPC_ACCOUNT` | `qiaox` | allocation account (`-A`) — must be paired to the partition |
| `CHPC_PARTITION` | `lonepeak-shared` | partition (`-p`) |

Pair account and partition exactly as `myallocation` lists them. Note sourcing
`config.sh` in your shell *exports* these — a stale export then overrides the
defaults, so `unset CHPC_ACCOUNT CHPC_PARTITION CHPC_CLUSTER` (or open a fresh
shell) if a change isn't taking effect.

**Find a live partition** (up, with idle nodes) across every cluster at once:

```
sinfo -M all -s | grep -iE 'PARTITION|shared|guest|freecycle'
```

Look for `AVAIL=up` and a nonzero **I** (idle) count in the `NODES(A/I/O/T)`
column — that partition will take a job now.

**Fallbacks when the shared partitions are drained/full** (e.g. `kingspeak-shared`
and `lonepeak-shared` both drain). Guest/freecycle partitions are shared with lots
of capacity but **preemptable** — a job can be killed if the node owner reclaims,
so prefer them for short stages (qc/map/import/trim, or denoise on small studies),
not long runs:

```
# free short partition — <=8h, max 2 running jobs:
CHPC_CLUSTER=notchpeak CHPC_ACCOUNT=notchpeak-shared-short CHPC_PARTITION=notchpeak-shared-short ./chpc/submit.sh <Study> <stage>

# guest shared — preemptable, high capacity, no job cap:
CHPC_CLUSTER=notchpeak CHPC_ACCOUNT=owner-guest CHPC_PARTITION=notchpeak-shared-guest ./chpc/submit.sh <Study> <stage>

# freecycle shared — preemptable, no allocation charge:
CHPC_CLUSTER=notchpeak CHPC_ACCOUNT=guo CHPC_PARTITION=notchpeak-shared-freecycle ./chpc/submit.sh <Study> <stage>
```

**Why a bad partition rejects instead of queuing:** if a partition is *up but
full*, Slurm accepts the job and parks it as pending (`PD`, reason
`Resources`/`Priority`). If the partition is `drain`/`inactive`, or you exceed a
hard limit (walltime over the partition max, the job-count cap, a wrong
account/partition pair), sbatch **rejects at submit** and the job never enters
the queue. So `Required partition not available (inactive or drain)` means that
partition is administratively down — switch to a live one from the picker above.

**Monitor across clusters.** Plain `squeue -u $USER` only sees your login
cluster, so a job on another scheduler looks invisible. Add `-M`:

```
squeue -M all -u $USER            # your jobs on every cluster, grouped
scancel -M notchpeak <jobid>      # cancel a job that's off your login cluster
sacct  -M notchpeak -j <jobid>    # accounting / exit status for it
```

**Right-size per stage** in the study file (`IMPORT_MEM`, `DENOISE_MEM`,
`QC_MEM`, `MAP_MEM`, and the matching `*_TIME` / `*_THREADS`) so you request only
what each stage needs — over-asking memory or walltime inflates your queue wait.

## Notes / gotchas

- **Verify DADA2 truncation.** Trim/trunc values come from each paper's methods
  but should be checked against the quality plot before you trust the run — use
  `demux_trimmed_viz.qzv` (post-primer, from the trim stage) if primers were set,
  else `demux_viz.qzv`. For a first pass you can submit `fetch`/`import` only,
  inspect the plot, run `trim`, re-inspect, set the numbers, then submit `denoise`.
- **Partial submissions:** `./chpc/submit.sh <Study> {fetch|import|trim|denoise|qc|map}`.
  The `trim` and `denoise` stages route by the study file's `LAYOUT`/`DENOISER`;
  `qc`/`map` are the Greengenes2 mapping stages that run after the local BLAST step.
- **Re-runs are cheap:** the fetch array skips SRRs whose FASTQs already exist;
  failed downloads are logged to `<scratch>/<Study>/failed_downloads.txt`.
- **Throttle downloads** with `ARRAY_THROTTLE=10 ./chpc/submit.sh ...` if NCBI
  rate-limits.

## R environment for MetaAnalysis reports (one-time build)

The `MetaAnalysis/` pipeline (`run_fit.R`, `render_report.R`) needs R 4.5 with
a specific set of CRAN and Bioconductor packages, plus Quarto. Build that
environment once from the repo root:

```
sbatch chpc/jobs/build_r_env.slurm
```

The job is 8 cores, 32G, 4h on `notchpeak-shared-short`. It:

1. Installs Quarto 1.10.18 (matching this Mac) under `$HOME/software/quarto`
   **only if** CHPC does not ship a `quarto/*` module. The `quarto/1.3.450`
   module is used when available.
2. Installs the R packages into `META_R_LIB` (default
   `$HOME/software/R/odsi-meta-4.5-bioc3.21` — the `bioc3.21` suffix keeps
   this library distinct from any older build, and from CHPC's shared
   `/uufs/.../r8/RLibs/4.5.2` which ships Bioconductor 3.22). Packages are
   pinned to **Bioconductor 3.21** (via `BiocManager::install(version =
   "3.21")`, which the build asserts after install) and to the
   **2026-12-31 Posit Package Manager `manylinux_2_28` snapshot** (an
   rhel-8-compatible binary lane whose builds bundle their system
   libraries — this replaces the earlier `rhel8` URL that PPM does not
   publish). The package list covers everything loaded by
   `MetaAnalysis/R/`, `MetaAnalysis/template/report.qmd` and the
   `Functions/` files they source, plus `rmarkdown`. The build fails early
   if the CRAN index can't be read, if a step leaves any requested package
   out of `META_R_LIB`, or if `BiocManager::version()` is not 3.21 after
   the release lock.
3. Loads every package and compares versions against `chpc/r_env_versions.tsv`
   (this Mac's exact versions) via `package_version()` so `2.1.0` and
   `2.1-0` count as equal. **Fails** if `maaslin3`, `phyloseq` or `lme4`
   differ — those are the load-bearing stack. Other differences are
   reported but do not fail the build.
4. Renders a small test `.qmd` with the same YAML header as
   `MetaAnalysis/template/report.qmd`, a parameter passed with `-P`, a
   tabset, one `ggplot` figure, and one `knitr::kable` table. Fails if the
   HTML is missing or has a `*_files/` sidecar (i.e. not self-contained).

The build is safe to rerun: the Quarto install, R package install and test
render each skip work that's already in place.

Later jobs (and your interactive shell on CHPC) pick the environment up by
sourcing `chpc/config.sh` and calling `load_r_env`:

```
source chpc/config.sh
load_r_env
Rscript MetaAnalysis/run_fit.R MetaAnalysis/runs/<run> --if-needed
Rscript MetaAnalysis/render_report.R MetaAnalysis/runs/<run>
```

`load_r_env` loads `R/4.5.2` and `quarto/1.3.450` (falling back to the
tarball), pins BLAS to single-threaded (MaAsLin3 runs its own workers), and
exports `R_LIBS_USER=$META_R_LIB` and `ODSI_ROOT=$REPO_ROOT` so both drivers
find the right library and anchor their file paths at the CHPC checkout.
It also points `R_LIBS_SITE` at a path that does not exist and `unset`s
`R_LIBS`. That alone isn't enough, though: CHPC's system
`Renviron.site`/`Rprofile.site` re-adds its shared
`/uufs/.../r8/RLibs/4.5.2` library (Bioconductor 3.22) to `.libPaths()` at
every R start, after the shell variables are read. `load_r_env` therefore
also exports `R_ENVIRON` / `R_ENVIRON_USER` → `chpc/r/Renviron.isolated`
(which only sets `R_LIBS_SITE=/nonexistent`) and `R_PROFILE` /
`R_PROFILE_USER` → `chpc/r/Rprofile.isolated` (empty of R code),
replacing both CHPC's site startup files and any stray
`~/.Renviron`/`~/.Rprofile`. Everything the pipeline needs from an R
profile (CRAN repository, HTTPUserAgent, Ncpus) is set explicitly inside
the R blocks in `chpc/jobs/build_r_env.slurm`, so the report-rendering
pipeline itself does not rely on any site-profile setting.
`chpc/jobs/build_r_env.slurm` and `chpc/jobs/10_meta_report.slurm` both
check `.libPaths()` and fail — pointing at the isolated startup files —
if any surprise library is present. Do
not run the MaAsLin3 fits themselves on a login node — submit them through
`sbatch`, same as every other compute stage (root `CLAUDE.md`, login-node
policy). DEBIAS-M fits in particular must never start inside a Slurm job;
fit locally, then rsync `Correcting/DebiasM/saved/` to CHPC before
submitting.

## MetaAnalysis reports — Slurm submission (`meta.sh`)

`chpc/meta.sh` is the sibling of `submit.sh` / `merge.sh` for the
MetaAnalysis pipeline. It submits one Slurm array with one task per run
(`chpc/jobs/10_meta_report.slurm`), plus a small follow-up job with an
`afterany` dependency that rebuilds `MetaAnalysis/index.html`
(`chpc/jobs/10_meta_index.slurm`).

```
# on CHPC, from the repo root
./chpc/meta.sh <run> [<run> ...]       # named runs
./chpc/meta.sh --pending               # runs missing any result file or report.html
./chpc/meta.sh --all                   # every run with a params.R
```

Options:

| option | effect |
|---|---|
| `--stage all\|fit\|render` | which step(s) to run (default: `all`) |
| `--force` | pass `--force` to `run_fit.R`; otherwise `--if-needed` |
| `--dry-run` | print the `sbatch` commands without submitting |

Defaults — each overridable on the command line — target
`notchpeak-shared-short` (8 cores, 24G, 2h, at most 2 tasks running at once):

| env var | default |
|---|---|
| `META_CLUSTER` | `notchpeak` |
| `META_ACCOUNT` | `notchpeak-shared-short` |
| `META_PARTITION` | `notchpeak-shared-short` |
| `META_CORES` | `8` |
| `META_MEM` | `24G` |
| `META_TIME` | `02:00:00` |
| `META_THROTTLE` | `2` |

The driver refuses an unknown run name, a missing `params.R`, or an empty
list (so `--pending` with nothing stale is a hard stop, not a silent
submission). For runs with `correction = "debiasm"`, it reads `subcohort`
and `outcome` from `params.R` with `sed` — never R on the login node — and
stops if `Correcting/DebiasM/saved/<Cohort>/Original_Objective/<outcome>/
corrected.rds` is missing. DEBIAS-M fits are **never** started inside a
Slurm job.

The run list for each submission is written to a unique file under
`chpc/logs/meta_runs.XXXXXX.txt`; the array job reads its assigned run from
line `SLURM_ARRAY_TASK_ID`. Per-task TMPDIR lives at
`$WORK_BASE/tmp/meta_<jobid>_<taskid>` and is removed on exit.

## Merge phase — cohort assembly (`merge.sh`)

After every study has finished `map` (`06_gg2_map.slurm`), the merge phase
assembles a cohort. It is driven by **`chpc/merge.sh`** (a sibling of
`submit.sh`, not an extension of it): `submit.sh` is per-study, `merge.sh` is
per-cohort. A "cohort" — which studies, which artifact per study, resources — is
defined in **`chpc/merging/<cohort>.sh`** (see `_template.sh`; `full_cohort.sh`
is the 7-study set). Outputs are namespaced under **`Merging/Samples/<cohort>/`**, so
reruns and alternate subsets never collide.

| Stage | Script | Produces |
|-------|--------|----------|
| `merge` | `jobs/07_merge.slurm` | `merged-table.qza`, `merged-seqs.qza` |
| `phylogeny` | `jobs/08_phylogeny.slurm` | `merged-tree.nwk` + `merged-tree.qza` (GG2 tree pruned to the cohort via `lib/prune_gg2_tree.py`) |
| `tax-gg` | `jobs/09_taxonomy_gg.slurm` | `taxonomy-gg.qza` (tree-based; needs the gg2 env) |
| `tax-classifier` | `jobs/09_taxonomy_classifier.slurm` | `taxonomy-classifier.qza` (full-length sklearn) |

```
# on CHPC, from the repo root
./chpc/merge.sh full_cohort            # all four, chained (afterok): 07 -> 08 -> 09gg -> 09cl
./chpc/merge.sh full_cohort merge      # or run one stage at a time
./chpc/merge.sh full_cohort tax-classifier   # e.g. re-run just this after changing CLASSIFIER_CONFIDENCE
```

`all` chains the stages sequentially with `--dependency=afterok`, so each starts
only if the previous succeeds. The stages are kept sequential for clarity even
though phylogeny and the two taxonomies don't strictly depend on each other.

Notes:
- **Output vs scratch:** committed artifacts land in `Merging/Samples/<cohort>/`
  (the `MDEST` variable in each job script). The scratch working directory is
  `$WORK_BASE/Merging/<cohort>` (the `MW` variable) — it is on cluster scratch
  and is never committed.
- **Read-count TSVs** are written to `Merging/Samples/ReadCounts/` by
  `chpc/lib/extract_read_counts.py` (run on a login node after the job completes).
- **Compute target:** `merge.sh` defaults every stage to `notchpeak-shared-short`
  (modern AVX2 nodes, free, <=8h) to avoid the lonepeak Nehalem SIGILL that hit
  qc/map. Override with `MERGE_PARTITION`/`MERGE_CLUSTER`/`MERGE_ACCOUNT`.
- **References** (`config.sh`): `tax-gg` needs `<version>.taxonomy.asv.nwk.qza`
  in `Greengenes2/` (download from the GG2 FTP); `phylogeny` and `tax-classifier`
  use artifacts already present.
- **Sparse-checkout:** `/Merging/` is included whole (see root `CLAUDE.md`); it
  covers `Merging/Samples/` and `Merging/Metadata/` automatically.
