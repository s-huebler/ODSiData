# debiasm.R
# -----------------------------------------------------------------------------
# R side of the DEBIAS-M round trip: export a phyloseq object to the CSVs the
# Python script expects, run that script in its conda env, and read the
# corrected table back into a phyloseq object.
#
#   ps_corrected <- debiasm_correct(filtered_ps)
#
# is the whole workflow. The CSV exchange happens in a temporary folder that is
# deleted afterwards, so a plain call writes nothing to the repo. To keep a
# result, name it, and load it by that name everywhere it is used:
#
#   debiasm_correct(filtered_ps, save_as = "analytic_cohort")
#   ps_corrected <- load_debiasm("analytic_cohort")
#
# That writes analytic_cohort.rds plus a readable analytic_cohort.txt record to
# DEBIASM_SAVE_DIR, and refuses to replace an existing one unless
# overwrite = TRUE. Pass the uncorrected object to load_debiasm() as well to
# have it stop if the data have changed since the correction was saved:
#
#   ps_corrected <- load_debiasm("analytic_cohort", filtered_ps)
#
# log = TRUE fits the log-additive model (run_logdebiasm.py) instead of the
# standard one (run_debiasm.py). Pass the same RAW counts either way; the CLR
# transform happens in Python. The two return different scales:
#
#   log = FALSE  relative abundances, each sample sums to 1
#   log = TRUE   corrected CLR values scaled per sample, many of them negative.
#                Use Euclidean distance, not Bray-Curtis or UniFrac, and do not
#                filter it with taxa_sums() > 0 or sample_sums() > 0
#
# The three steps are also available separately so the Python step can be run by
# hand (or on CHPC). They need an explicit folder:
#
#   export_for_debiasm(filtered_ps, dir = "some/folder")
#   # ... run run_debiasm.py or run_logdebiasm.py on that folder ...
#   ps_corrected <- import_debiasm(filtered_ps, dir = "some/folder")
#
# -----------------------------------------------------------------------------
# Why a subprocess and not reticulate: DEBIAS-M pulls in torch, and loading that
# into the same process as phyloseq/Bioconductor is a fragile combination that
# fails in ways that are hard to read. The interchange here is CSV either way,
# so an in-process Python buys nothing. Keeping the boundary at a subprocess
# means a Python failure surfaces as a non-zero exit status and a traceback
# rather than a segfault in the R session.
#
# Why `conda run` and not `conda activate`: `conda activate` is a shell
# function, not an executable, so system()/system2() cannot call it -- it fails
# with "CommandNotFoundError: Your shell has not been properly configured".
# `conda run -n <env> <cmd>` is the non-interactive equivalent and is what this
# file uses.
#
# Staleness guard: export_for_debiasm() records an md5 of the counts CSV it
# writes; run_debiasm.py records the md5 of the counts CSV it actually read;
# import_debiasm() refuses to build a phyloseq object unless the two agree. That
# catches the failure mode where the prevalence filter changes, the export
# re-runs, and the Python step does not -- which otherwise silently produces a
# corrected table built from counts that no longer exist.
# -----------------------------------------------------------------------------

library(phyloseq)

.DEBIASM_ROOT      <- Sys.getenv("ODSI_ROOT",
                                 unset = path.expand("~/Documents/ODSi/ODSiData"))
DEBIASM_SCRIPT     <- file.path(.DEBIASM_ROOT, "Functions", "run_debiasm.py")
DEBIASM_LOG_SCRIPT <- file.path(.DEBIASM_ROOT, "Functions", "run_logdebiasm.py")
DEBIASM_SAVE_DIR   <- file.path(.DEBIASM_ROOT, "Correcting", "DebiasM", "saved")

# -----------------------------------------------------------------------------
# Internal helpers
# -----------------------------------------------------------------------------

# Key=value manifest. Deliberately not JSON so this file has no package
# dependency beyond phyloseq itself.
.write_manifest <- function(path, values) {
  writeLines(paste0(names(values), "=", unname(unlist(values))), path)
}

.read_manifest <- function(path) {
  if (!file.exists(path)) return(NULL)
  lines <- readLines(path, warn = FALSE)
  lines <- lines[nzchar(trimws(lines))]
  parts <- regmatches(lines, regexpr("=", lines), invert = TRUE)
  setNames(vapply(parts, function(p) p[2], character(1)),
           vapply(parts, function(p) p[1], character(1)))
}

.md5 <- function(path) unname(tools::md5sum(path))

# RStudio and R.app launched from Finder do not inherit the login shell's PATH,
# so Sys.which("conda") is routinely empty on macOS even when conda works fine
# in Terminal. Probe the documented install locations before giving up.
find_conda <- function(conda = NULL) {
  if (!is.null(conda)) {
    if (file.exists(conda)) return(conda)
    stop("No conda executable at: ", conda, call. = FALSE)
  }
  candidates <- c(
    Sys.getenv("CONDA_EXE"),
    unname(Sys.which("conda")),
    path.expand("~/miniconda3/bin/conda"),   # documented arm64 default
    path.expand("~/anaconda3/bin/conda"),
    path.expand("~/miniforge3/bin/conda"),
    "/opt/homebrew/bin/conda",
    "/usr/local/bin/conda"
  )
  candidates <- candidates[nzchar(candidates)]
  hit <- candidates[file.exists(candidates)]
  if (length(hit) == 0) {
    stop("Could not find a conda executable. Pass conda = \"/full/path/to/conda\", ",
         "or run the Python step by hand.", call. = FALSE)
  }
  hit[1]
}

# -----------------------------------------------------------------------------
# 1) Export
# -----------------------------------------------------------------------------
# Filtering logic is unchanged from the inline chunk it replaces: keep taxa that
# are non-zero in at least one sample of at least two studies, then drop samples
# left with zero total counts.
export_for_debiasm <- function(phylo_obj,
                               dir,
                               outcome_col = "agvhd",
                               sample_id_col = "sample.id",
                               study_col = "study") {

  if (!dir.exists(dir)) dir.create(dir, recursive = TRUE)

  ## Taxa rows x sample cols (the orientation ComBat-seq and DEBIAS-M expect)
  count_matrix <- as(otu_table(phylo_obj), "matrix")
  if (!taxa_are_rows(phylo_obj)) {
    count_matrix <- t(count_matrix)
  }

  count_meta <- data.frame(sample_data(phylo_obj))
  count_meta <- count_meta[colnames(count_matrix), , drop = FALSE]

  missing_cols <- setdiff(c(sample_id_col, study_col, outcome_col), names(count_meta))
  if (length(missing_cols) > 0) {
    stop("sample_data() is missing column(s): ", paste(missing_cols, collapse = ", "),
         call. = FALSE)
  }

  batch_var <- droplevels(factor(count_meta[[study_col]]))

  ## 1) Taxa non-zero in at least one sample of at least two studies
  shared_taxa <- rowSums(sapply(levels(batch_var), function(b) {
    rowSums(count_matrix[, batch_var == b, drop = FALSE]) > 0
  })) >= 2

  ## 2) Filter to shared taxa
  shared_count_matrix <- count_matrix[shared_taxa, , drop = FALSE]

  ## 3) Drop samples with zero total counts after filtering
  sample_keep <- colSums(shared_count_matrix) > 0
  shared_count_matrix <- shared_count_matrix[, sample_keep, drop = FALSE]

  ## 4) Transpose to samples x taxa and write counts CSV
  counts_path <- file.path(dir, "debiasm-counts.csv")
  counts_df <- as.data.frame(t(shared_count_matrix))
  counts_df <- cbind(sampleid = rownames(counts_df), counts_df)
  write.csv(counts_df, counts_path, row.names = FALSE)

  ## 5) Metadata aligned to the filtered sample order
  meta_path <- file.path(dir, "debiasm-meta.csv")
  debiasm_meta <- count_meta[sample_keep, , drop = FALSE]
  debiasm_meta <- debiasm_meta[, c(sample_id_col, study_col, outcome_col)]
  names(debiasm_meta) <- c("sampleid", "study", "outcome")
  write.csv(debiasm_meta, meta_path, row.names = FALSE)

  ## 6) Manifest -- the hash the import step will check against
  counts_md5 <- .md5(counts_path)
  meta_md5   <- .md5(meta_path)
  .write_manifest(
    file.path(dir, "debiasm-export.txt"),
    list(counts_md5  = counts_md5,
         meta_md5    = meta_md5,
         outcome_col = outcome_col,
         n_samples   = ncol(shared_count_matrix),
         n_taxa      = nrow(shared_count_matrix),
         exported_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"))
  )

  message(sprintf("Exported %d samples x %d taxa to %s",
                  ncol(shared_count_matrix), nrow(shared_count_matrix), dir))
  message(sprintf("Dropped %d taxa (not shared by 2+ studies) and %d samples (zero counts after filtering)",
                  sum(!shared_taxa), sum(!sample_keep)))

  invisible(list(dir = dir,
                 counts_path = counts_path,
                 meta_path = meta_path,
                 counts_md5 = counts_md5,
                 meta_md5 = meta_md5,
                 n_samples = ncol(shared_count_matrix),
                 n_taxa = nrow(shared_count_matrix)))
}

# -----------------------------------------------------------------------------
# 2) Run the Python step
# -----------------------------------------------------------------------------
run_debiasm_python <- function(dir,
                               env = "debiasm",
                               log = FALSE,
                               script = if (log) DEBIASM_LOG_SCRIPT else DEBIASM_SCRIPT,
                               conda = NULL,
                               seed = 1234,
                               echo = TRUE) {

  if (!file.exists(script)) {
    stop("No Python script at: ", script, call. = FALSE)
  }
  if (!file.exists(file.path(dir, "debiasm-counts.csv"))) {
    stop("No debiasm-counts.csv in ", dir,
         " -- run export_for_debiasm() first.", call. = FALSE)
  }

  conda_bin <- find_conda(conda)

  # Output is captured rather than streamed (no --no-capture-output) so that a
  # failure can be reported with the traceback attached.
  args <- c("run", "-n", env, "python", shQuote(script), shQuote(path.expand(dir)),
            "--seed", as.integer(seed))
  if (echo) message("Running: ", conda_bin, " ", paste(args, collapse = " "))

  output <- suppressWarnings(
    system2(conda_bin, args, stdout = TRUE, stderr = TRUE)
  )
  status <- attr(output, "status")
  if (is.null(status)) status <- 0L

  if (echo && length(output) > 0) message(paste(output, collapse = "\n"))

  if (status != 0L) {
    stop(basename(script), " failed (exit status ", status, ") in conda env '", env,
         "'.\n", paste(output, collapse = "\n"), call. = FALSE)
  }

  invisible(list(status = status, output = output))
}

# -----------------------------------------------------------------------------
# 3) Import
# -----------------------------------------------------------------------------
# phylo_obj must be the SAME object that was exported -- the corrected table is
# pruned back onto it by sample and taxa name.
import_debiasm <- function(phylo_obj,
                           dir,
                           check_manifest = TRUE,
                           check = TRUE) {

  corrected_path <- file.path(dir, "debiasm-corrected.csv")
  if (!file.exists(corrected_path)) {
    stop("No debiasm-corrected.csv in ", dir,
         " -- run the Python step first.", call. = FALSE)
  }

  # --- Staleness guard -------------------------------------------------------
  if (check_manifest) {
    counts_path <- file.path(dir, "debiasm-counts.csv")
    run_manifest <- .read_manifest(file.path(dir, "debiasm-run.txt"))
    if (is.null(run_manifest) || is.na(run_manifest["counts_md5"])) {
      warning("No debiasm-run.txt found, so the corrected table cannot be tied ",
              "to the counts that produced it. Re-run the Python step to write one, ",
              "or pass check_manifest = FALSE.", call. = FALSE)
    } else if (!file.exists(counts_path)) {
      warning("debiasm-counts.csv is missing; skipping the staleness check.",
              call. = FALSE)
    } else if (!identical(unname(run_manifest["counts_md5"]), .md5(counts_path))) {
      stop("debiasm-corrected.csv is stale: it was produced from a different ",
           "debiasm-counts.csv than the one currently on disk.\n",
           "  counts now : ", .md5(counts_path), "\n",
           "  used by run: ", unname(run_manifest["counts_md5"]), "\n",
           "Re-run run_debiasm_python() (or debiasm_correct()) before importing.",
           call. = FALSE)
    }
  }

  corrected_df <- read.csv(corrected_path, row.names = 1, check.names = FALSE)

  # corrected_df is samples x taxa; prune the object to the retained samples and
  # taxa before swapping the otu_table
  retained_samples <- rownames(corrected_df)
  retained_taxa    <- colnames(corrected_df)

  debiasm_ps <- prune_samples(sample_names(phylo_obj) %in% retained_samples, phylo_obj)
  debiasm_ps <- prune_taxa(taxa_names(debiasm_ps) %in% retained_taxa, debiasm_ps)

  # Align the corrected matrix to the object's current sample and taxa order,
  # then transpose to taxa x samples for otu_table assignment
  corrected_mat <- as.matrix(corrected_df[sample_names(debiasm_ps),
                                          taxa_names(debiasm_ps)])
  stopifnot(identical(colnames(corrected_mat), taxa_names(debiasm_ps)))
  stopifnot(identical(rownames(corrected_mat), sample_names(debiasm_ps)))

  otu_table(debiasm_ps) <- otu_table(t(corrected_mat), taxa_are_rows = TRUE)

  if (check) {
    if (!exists("check_phyloseq")) {
      source(file.path(.DEBIASM_ROOT, "Functions", "check_phyloseq.R"))
    }
    check_phyloseq(debiasm_ps)
  }

  debiasm_ps
}

# -----------------------------------------------------------------------------
# Saved corrections
# -----------------------------------------------------------------------------
.debiasm_paths <- function(name, save_dir) {
  if (!is.character(name) || length(name) != 1 ||
      !grepl("^[A-Za-z0-9][A-Za-z0-9_.-]*$", name)) {
    stop("The name of a saved correction must be a single string of letters, ",
         "digits, '_', '-' or '.', without a folder.", call. = FALSE)
  }
  name <- sub("\\.rds$", "", name)
  list(rds    = file.path(save_dir, paste0(name, ".rds")),
       record = file.path(save_dir, paste0(name, ".txt")))
}

# phylo_obj is optional. When given, it must be the UNCORRECTED object; it is
# put through the same export filter and compared with what the saved correction
# was fitted to. `...` goes to export_for_debiasm(); if the caller does not pass
# outcome_col, the one recorded with the saved correction is used so the
# comparison export selects the same outcome column it was fitted to. A caller
# that does pass outcome_col gets theirs, which will then only match if it is
# the same column as the saved one.
load_debiasm <- function(name, phylo_obj = NULL, save_dir = DEBIASM_SAVE_DIR, ...) {
  paths <- .debiasm_paths(name, save_dir)
  if (!file.exists(paths$rds)) {
    saved <- sub("\\.rds$", "", list.files(save_dir, pattern = "\\.rds$"))
    stop("No saved correction at ", paths$rds, "\nAvailable: ",
         if (length(saved) > 0) paste(saved, collapse = ", ") else "none",
         call. = FALSE)
  }

  record <- .read_manifest(paths$record)
  if (!is.null(record)) {
    message(sprintf("Loaded '%s' (%s DEBIAS-M): %s samples x %s taxa, corrected %s\nOutcome: %s\nStudies: %s",
                    name, record["method"], record["n_samples"], record["n_taxa"], record["run_at"],
                    record["outcome_col"],
                    gsub("|", ", ", record["studies"], fixed = TRUE)))
  }

  if (!is.null(phylo_obj)) {
    if (is.null(record)) {
      stop("No record at ", paths$record, ", so '", name,
           "' cannot be compared with phylo_obj.", call. = FALSE)
    }
    tmp <- tempfile("debiasm-check-")
    on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
    dots <- list(...)
    if (!("outcome_col" %in% names(dots)) &&
        !is.null(record["outcome_col"]) && !is.na(record["outcome_col"])) {
      dots$outcome_col <- unname(record["outcome_col"])
    }
    now <- suppressMessages(do.call(export_for_debiasm,
                                    c(list(phylo_obj, dir = tmp), dots)))
    if (!identical(now$counts_md5, unname(record["counts_md5"])) ||
        !identical(now$meta_md5, unname(record["meta_md5"]))) {
      stop("Saved correction '", name, "' was fitted to different data than ",
           "phylo_obj.\n",
           "  saved    : ", record["n_samples"], " samples x ",
           record["n_taxa"], " taxa\n",
           "  phylo_obj: ", now$n_samples, " samples x ", now$n_taxa,
           " taxa after filtering\n",
           "Refit with debiasm_correct(..., save_as = \"", name,
           "\", overwrite = TRUE).", call. = FALSE)
    }
  }

  readRDS(paths$rds)
}

# -----------------------------------------------------------------------------
# The whole round trip
# -----------------------------------------------------------------------------
# save_as    name to save the corrected object under; NULL (default) saves nothing
# overwrite  allow save_as to replace an existing saved correction
# seed       passed to run_debiasm.py; same data + same seed gives the same fit
# log        FALSE runs run_debiasm.py, TRUE runs run_logdebiasm.py; see the top
#            of this file for how the returned scales differ
# dir        folder for the CSV exchange. NULL (default) uses a temporary folder
#            that is deleted afterwards; pass a path to keep the CSVs
# ...        passed to export_for_debiasm() (outcome_col, sample_id_col, study_col)
debiasm_correct <- function(phylo_obj,
                            save_as = NULL,
                            overwrite = FALSE,
                            seed = 1234,
                            log = FALSE,
                            dir = NULL,
                            save_dir = DEBIASM_SAVE_DIR,
                            env = "debiasm",
                            conda = NULL,
                            ...) {

  if (!isTRUE(log) && !isFALSE(log)) {
    stop("log must be TRUE or FALSE.", call. = FALSE)
  }

  # Checked before the fit, so a name clash does not cost a run
  if (!is.null(save_as)) {
    paths <- .debiasm_paths(save_as, save_dir)
    if (!overwrite && (file.exists(paths$rds) || file.exists(paths$record))) {
      stop("A saved correction named '", save_as, "' already exists in ", save_dir,
           ".\nChoose another name, or pass overwrite = TRUE to replace it.",
           call. = FALSE)
    }
  }

  if (is.null(dir)) {
    dir <- tempfile("debiasm-")
    on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  }

  export_for_debiasm(phylo_obj, dir = dir, ...)
  run_debiasm_python(dir = dir, env = env, conda = conda, seed = seed,
                     log = log)
  corrected <- import_debiasm(phylo_obj, dir = dir)

  if (!is.null(save_as)) {
    if (!dir.exists(save_dir)) dir.create(save_dir, recursive = TRUE)
    saveRDS(corrected, paths$rds)
    run_manifest    <- .read_manifest(file.path(dir, "debiasm-run.txt"))
    export_manifest <- .read_manifest(file.path(dir, "debiasm-export.txt"))
    record_values   <- c(as.list(run_manifest),
                         list(outcome_col = unname(export_manifest["outcome_col"])))
    .write_manifest(paths$record, record_values)
    message("Saved to ", paths$rds)
  }

  corrected
}
