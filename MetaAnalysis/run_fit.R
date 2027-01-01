#!/usr/bin/env Rscript
# run_fit.R
# -----------------------------------------------------------------------------
# Rscript MetaAnalysis/run_fit.R <run_dir>
#                                [--force | --if-needed]
#                                [--ranks Phylum,Class]
#
# Default      refuse to overwrite existing results
# --force      refit and overwrite
# --if-needed  skip silently when the existing results still match params.R
#              AND the md5 of the sub-cohort file (and any DEBIAS-M correction
#              file) matches the one recorded with the fit; refit otherwise
#
# Validates the parameters, calls prepare_data() then fit_maaslin(), and writes
# <run_dir>/results/ (or <run_dir>/results_test/ when --ranks is used). Every
# file is written to a .tmp name and renamed, so a crashed run leaves no
# "complete" directory behind.
# -----------------------------------------------------------------------------

suppressPackageStartupMessages({
  library(phyloseq)
})

args <- commandArgs(trailingOnly = TRUE)
if (!length(args)) {
  stop("Usage: run_fit.R <run_dir> [--force | --if-needed] [--ranks a,b,...]",
       call. = FALSE)
}

run_dir <- normalizePath(args[1], mustWork = TRUE)
force     <- "--force"     %in% args
if_needed <- "--if-needed" %in% args
if (force && if_needed) {
  stop("--force and --if-needed are mutually exclusive.", call. = FALSE)
}
ranks_arg_idx <- which(args == "--ranks")
test_ranks <- NULL
if (length(ranks_arg_idx)) {
  if (ranks_arg_idx == length(args)) {
    stop("--ranks requires a comma-separated list after it.", call. = FALSE)
  }
  test_ranks <- strsplit(args[ranks_arg_idx + 1L], ",", fixed = TRUE)[[1]]
  test_ranks <- trimws(test_ranks)
}

root <- Sys.getenv("ODSI_ROOT", unset = path.expand("~/Documents/ODSi/ODSiData"))
source(file.path(root, "MetaAnalysis", "R", "check_record.R"))
source(file.path(root, "MetaAnalysis", "R", "prepare_data.R"))
source(file.path(root, "MetaAnalysis", "R", "fit_maaslin.R"))

# ---- Params --------------------------------------------------------------
params_file <- file.path(run_dir, "params.R")
if (!file.exists(params_file)) {
  stop("No params.R in ", run_dir, call. = FALSE)
}
env <- new.env()
source(params_file, local = env)
if (!"params" %in% ls(env)) {
  stop("params.R in ", run_dir, " did not define 'params'.", call. = FALSE)
}
params <- env$params

# ---- Output directory ----------------------------------------------------
out_dir <- file.path(run_dir, if (is.null(test_ranks)) "results" else "results_test")
MARKERS <- c("model_results.rds", "model_input.rds",
             "run_record.txt", "session_info.txt")

sub_fp <- file.path(root, "AnalyticCohort",
                    paste0(params$subcohort, "_ps.RData"))

# ---- --if-needed: skip if current ----------------------------------------
# "Current" = all four marker files exist, params match the recorded ones,
# the sub-cohort file's md5 matches, and (for debiasm) the saved correction
# file's md5 matches. Any mismatch falls through to a normal refit, which
# --if-needed implicitly authorises (equivalent to --force there).
is_current <- function() {
  if (!all(file.exists(file.path(out_dir, MARKERS)))) return(FALSE)
  rec <- parse_key_value(file.path(out_dir, "run_record.txt"))
  if (length(compare_params_to_record(params, rec))) return(FALSE)

  if (file.exists(sub_fp)) {
    if (!identical(unname(tools::md5sum(sub_fp)),
                   unname(rec[["subcohort_md5"]]))) return(FALSE)
  } else {
    return(FALSE)
  }

  if (identical(params$correction, "debiasm")) {
    corr_path <- file.path(.debiasm_save_dir(params), "corrected.rds")
    if (!file.exists(corr_path)) return(FALSE)
    if (!identical(unname(tools::md5sum(corr_path)),
                   unname(rec[["correction_md5"]]))) return(FALSE)
  }

  TRUE
}

if (if_needed && is_current()) {
  cat("[", format(Sys.time()), "] results at ", out_dir,
      " are current; skipping fit.\n", sep = "")
  quit(save = "no", status = 0L)
}

if (dir.exists(out_dir) && !force && !if_needed) {
  present <- file.exists(file.path(out_dir, MARKERS))
  if (any(present)) {
    stop("Results already exist at ", out_dir,
         ". Pass --force (refit) or --if-needed (refit only when stale).",
         call. = FALSE)
  }
}
if (!dir.exists(out_dir)) dir.create(out_dir, recursive = TRUE)

# ---- Prepare -------------------------------------------------------------
t0 <- Sys.time()
cat("[", format(t0), "] prepare_data(", basename(run_dir), ")\n", sep = "")
prepared <- prepare_data(params)

if (!is.null(test_ranks)) {
  missing <- setdiff(test_ranks, names(prepared$ps_by_rank))
  if (length(missing)) {
    stop("--ranks includes unknown rank(s): ", paste(missing, collapse = ", "),
         ". Known: ", paste(names(prepared$ps_by_rank), collapse = ", "),
         call. = FALSE)
  }
  prepared$ps_by_rank <- prepared$ps_by_rank[test_ranks]
}

# ---- Fit -----------------------------------------------------------------
maaslin_scratch <- tempfile("maaslin3_run_")
dir.create(maaslin_scratch)
on.exit(unlink(maaslin_scratch, recursive = TRUE), add = TRUE)

cat("[", format(Sys.time()), "] fit_maaslin\n", sep = "")
results <- fit_maaslin(prepared, out_root = maaslin_scratch)
t1 <- Sys.time()

# ---- Atomic writes -------------------------------------------------------
save_atomic <- function(obj, path, lines = FALSE) {
  tmp <- paste0(path, ".tmp")
  if (lines) writeLines(obj, tmp) else saveRDS(obj, tmp)
  file.rename(tmp, path)
}

save_atomic(results, file.path(out_dir, "model_results.rds"))

model_input <- list(
  params     = params,
  prepared   = prepared,
  formula    = make_formula(params),
  correction = prepared$correction,
  results    = results
)
save_atomic(model_input, file.path(out_dir, "model_input.rds"))

sub_md5 <- unname(tools::md5sum(sub_fp))

corr_path <- NA_character_
corr_md5  <- NA_character_
if (params$correction == "debiasm") {
  corr_path <- file.path(.debiasm_save_dir(params), "corrected.rds")
  if (file.exists(corr_path)) corr_md5 <- unname(tools::md5sum(corr_path))
}

pkg_vers <- sapply(c("maaslin3", "phyloseq", "dplyr", "tidyr", "tibble",
                     "lme4", "parallel"),
                   function(p) tryCatch(as.character(packageVersion(p)),
                                        error = function(e) NA_character_))

record_lines <- c(
  paste0("run_dir=", run_dir),
  paste0("out_dir=", normalizePath(out_dir)),
  paste0("subcohort=", params$subcohort),
  paste0("outcome=", params$outcome),
  paste0("outcome_label=", params$outcome_label),
  paste0("correction=", params$correction),
  paste0("adjust_depth=", params$adjust_depth),
  paste0("min_prevalence=", params$min_prevalence),
  paste0("min_studies=", params$min_studies),
  paste0("fixed=", paste(params$fixed, collapse = ",")),
  paste0("random=", paste(params$random, collapse = ",")),
  paste0("small_random_effects=", params$small_random_effects),
  paste0("refit_correction=", params$refit_correction),
  paste0("seed=", params$seed),
  paste0("formula=", make_formula(params)),
  paste0("ranks=", paste(names(prepared$ps_by_rank), collapse = ",")),
  paste0("cores=", n_cores()),
  paste0("subcohort_file=", sub_fp),
  paste0("subcohort_md5=", sub_md5),
  paste0("correction_file=", corr_path),
  paste0("correction_md5=", corr_md5),
  paste0("R_version=", paste(R.version$major, R.version$minor, sep = ".")),
  paste0(names(pkg_vers), "_version=", unname(pkg_vers)),
  paste0("start=", format(t0, "%Y-%m-%dT%H:%M:%S%z")),
  paste0("end=",   format(t1, "%Y-%m-%dT%H:%M:%S%z")),
  paste0("elapsed_sec=",
         sprintf("%.1f", as.numeric(difftime(t1, t0, units = "secs"))))
)
save_atomic(record_lines, file.path(out_dir, "run_record.txt"), lines = TRUE)
save_atomic(capture.output(sessionInfo()),
            file.path(out_dir, "session_info.txt"), lines = TRUE)

cat("[", format(Sys.time()), "] wrote ", out_dir,
    " in ", format(difftime(t1, t0)), "\n", sep = "")
