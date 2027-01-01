# corrections.R
# -----------------------------------------------------------------------------
# One entry per batch-correction method. Each entry declares:
#   label         short name, matching the key
#   normalization MaAsLin3 normalization argument
#   transform     MaAsLin3 transform argument
#   beta_distance distance used for beta-diversity plots at this scale
#   apply(ps_sub, params) -> list(corrected = ps, uncorrected = ps)
#                 both tables share the same samples and taxa; "uncorrected" is
#                 the raw-count view of those same samples/taxa for before/after
#                 comparisons.
#
# Adding a new method is one new entry in CORRECTIONS.
# -----------------------------------------------------------------------------

# Depends on repo_root() (defined in prepare_data.R) and on load_debiasm() /
# debiasm_correct() from Functions/debiasm.R. Both are sourced in prepare_data.R
# before this file is used.

# "baseline" -> "Baseline", etc. The saved DEBIAS-M fits live under these names.
.DEBIASM_COHORT_FOLDERS <- c(
  baseline             = "Baseline",
  full_fu              = "Full_FU",
  early_fu             = "Early_FU",
  trans_to_engraftment = "Trans_to_Engraftment"
)

.debiasm_save_dir <- function(params) {
  folder <- .DEBIASM_COHORT_FOLDERS[[params$subcohort]]
  if (is.null(folder)) {
    stop("No DEBIAS-M cohort folder defined for sub-cohort '", params$subcohort,
         "'.", call. = FALSE)
  }
  file.path(repo_root(), "Correcting", "DebiasM", "saved", folder,
            "Original_Objective", params$outcome)
}

# Load the saved DEBIAS-M fit if there is one (passing the untouched sub-cohort
# so load_debiasm() runs its staleness check and stops if the data changed), or
# fit and save one if there is none. refit_correction = TRUE forces a refit.
.debiasm_load_or_fit <- function(ps_sub, params) {
  dir <- .debiasm_save_dir(params)
  rds <- file.path(dir, "corrected.rds")

  if (!params$refit_correction && file.exists(rds)) {
    return(load_debiasm("corrected", ps_sub, save_dir = dir,
                        outcome_col = params$outcome))
  }

  # DEBIAS-M needs its conda environment and GPU/torch; CHPC Slurm jobs should
  # never start a fresh fit. Fit locally and copy Correcting/DebiasM/saved/ to
  # CHPC before submitting.
  if (nzchar(Sys.getenv("SLURM_JOB_ID"))) {
    reason <- if (params$refit_correction)
      "refit_correction = TRUE requires a fresh fit"
    else
      paste0("no saved fit at ", rds)
    stop("Cannot start a DEBIAS-M fit inside a Slurm job (", reason, "). ",
         "Fit locally, then rsync Correcting/DebiasM/saved/ to CHPC before ",
         "resubmitting.", call. = FALSE)
  }

  if (!dir.exists(dir)) dir.create(dir, recursive = TRUE)
  debiasm_correct(ps_sub, outcome_col = params$outcome, seed = params$seed,
                  save_as = "corrected", save_dir = dir,
                  overwrite = params$refit_correction)
}

# Count taxon presence across studies, then prune taxa seen in fewer than
# min_studies. Used both inside the "none" correction and as a post-filter
# on the DEBIAS-M output when min_studies > 2.
.apply_min_studies <- function(ps, min_studies) {
  if (is.null(min_studies) || min_studies <= 1) return(ps)
  otu <- as(phyloseq::otu_table(ps), "matrix")
  if (!phyloseq::taxa_are_rows(ps)) otu <- t(otu)
  study <- as.character(phyloseq::sample_data(ps)$study)
  n_studies <- apply(otu > 0, 1, function(present) {
    sum(tapply(present, study, any))
  })
  phyloseq::prune_taxa(unname(n_studies) >= min_studies, ps)
}

.drop_zero_samples <- function(ps) {
  phyloseq::prune_samples(phyloseq::sample_sums(ps) > 0, ps)
}

.match_uncorrected <- function(ps_sub, ps_corrected) {
  u <- phyloseq::prune_samples(phyloseq::sample_names(ps_sub) %in%
                                 phyloseq::sample_names(ps_corrected), ps_sub)
  phyloseq::prune_taxa(phyloseq::taxa_names(u) %in%
                         phyloseq::taxa_names(ps_corrected), u)
}

CORRECTIONS <- list(

  none = list(
    label         = "none",
    normalization = "TSS",
    transform     = "LOG",
    beta_distance = "bray",
    apply = function(ps_sub, params) {
      ps <- .apply_min_studies(ps_sub, params$min_studies)
      ps <- .drop_zero_samples(ps)
      list(corrected = ps, uncorrected = ps)
    }
  ),

  debiasm = list(
    label         = "debiasm",
    normalization = "TSS",
    transform     = "LOG",
    beta_distance = "bray",
    apply = function(ps_sub, params) {
      if (params$min_studies < 2) {
        stop("DEBIAS-M itself filters to taxa present in >= 2 studies; ",
             "min_studies < 2 is not supported with correction = 'debiasm'.",
             call. = FALSE)
      }
      corrected <- .debiasm_load_or_fit(ps_sub, params)
      if (params$min_studies > 2) {
        corrected <- .apply_min_studies(corrected, params$min_studies)
      }
      list(corrected   = corrected,
           uncorrected = .match_uncorrected(ps_sub, corrected))
    }
  ),

  debiasm_log = list(
    label         = "debiasm_log",
    normalization = "NONE",
    transform     = "NONE",
    beta_distance = "euclidean",
    apply = function(ps_sub, params) {
      stop("correction = 'debiasm_log' is not supported yet. ",
           "MaAsLin3 treats values at or below 0 as absent, and log-additive ",
           "DEBIAS-M produces negative, sample-scaled CLR values that cannot ",
           "be summed to higher taxonomic ranks.", call. = FALSE)
    }
  )
)

get_correction <- function(name) {
  if (!name %in% names(CORRECTIONS)) {
    stop("Unknown correction '", name, "'. Known: ",
         paste(names(CORRECTIONS), collapse = ", "), call. = FALSE)
  }
  CORRECTIONS[[name]]
}
