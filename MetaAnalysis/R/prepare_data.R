# prepare_data.R
# -----------------------------------------------------------------------------
# Data stage of the parameterized MaAsLin3 pipeline.
#   validate_params(params, sdata)  -> stops on any malformed run
#   prepare_data(params)            -> loads, filters, corrects, agglomerates
#
# No model is fit here. Reuses helpers in Functions/ rather than copying them.
# Prefixes dplyr verbs with dplyr:: because phyloseq and others mask some.
# -----------------------------------------------------------------------------

suppressPackageStartupMessages({
  library(phyloseq)
})

repo_root <- function() {
  r <- Sys.getenv("ODSI_ROOT", unset = "")
  if (!nzchar(r)) r <- path.expand("~/Documents/ODSi/ODSiData")
  r
}

# ---- Functions/ helpers (do not modify over there, use them from here) -------
.ROOT <- repo_root()
source(file.path(.ROOT, "Functions", "check_phyloseq.R"))
source(file.path(.ROOT, "Functions", "filter_by_prevalence.R"))
source(file.path(.ROOT, "Functions", "agglomerate_rank.R"))
source(file.path(.ROOT, "Functions", "debiasm.R"))

source(file.path(.ROOT, "MetaAnalysis", "R", "corrections.R"))

# -----------------------------------------------------------------------------
# Static schema
# -----------------------------------------------------------------------------
.PARAM_FIELDS <- c(
  "subcohort", "outcome", "outcome_label", "correction", "adjust_depth",
  "min_prevalence", "min_studies", "fixed", "random",
  "small_random_effects", "refit_correction", "seed"
)
.KNOWN_SUBCOHORTS <- c("baseline", "full_fu", "early_fu", "trans_to_engraftment")
.RANKS_HIGHER     <- c("Species", "Genus", "Family", "Order", "Class", "Phylum")

# -----------------------------------------------------------------------------
# Validation
# -----------------------------------------------------------------------------
validate_params <- function(params, sdata) {
  if (!is.list(params) || is.null(names(params))) {
    stop("params must be a named list.", call. = FALSE)
  }
  unknown <- setdiff(names(params), .PARAM_FIELDS)
  if (length(unknown)) {
    stop("Unknown params field(s): ", paste(unknown, collapse = ", "),
         call. = FALSE)
  }
  missing <- setdiff(.PARAM_FIELDS, names(params))
  if (length(missing)) {
    stop("Missing params field(s): ", paste(missing, collapse = ", "),
         call. = FALSE)
  }

  if (!params$subcohort %in% .KNOWN_SUBCOHORTS) {
    stop("Unknown sub-cohort '", params$subcohort, "'. Known: ",
         paste(.KNOWN_SUBCOHORTS, collapse = ", "), call. = FALSE)
  }
  if (!params$correction %in% names(CORRECTIONS)) {
    stop("Unknown correction '", params$correction, "'. Known: ",
         paste(names(CORRECTIONS), collapse = ", "), call. = FALSE)
  }

  needed <- c(params$outcome, params$fixed, params$random, "study", "person")
  bad_cols <- setdiff(needed, names(sdata))
  if (length(bad_cols)) {
    stop("Missing sample_data() column(s): ", paste(bad_cols, collapse = ", "),
         call. = FALSE)
  }

  overlap <- intersect(params$fixed, params$random)
  if (length(overlap)) {
    stop("Term(s) listed as both fixed and random: ",
         paste(overlap, collapse = ", "), call. = FALSE)
  }

  y <- as.character(sdata[[params$outcome]])
  bad_vals <- setdiff(unique(stats::na.omit(y)), c("0", "1"))
  if (length(bad_vals)) {
    stop("Outcome '", params$outcome, "' has values other than 0/1/NA: ",
         paste(bad_vals, collapse = ", "), call. = FALSE)
  }
  classes <- unique(stats::na.omit(y))
  if (!setequal(classes, c("0", "1"))) {
    stop("Outcome '", params$outcome, "' must have both 0 and 1 in the loaded ",
         "sub-cohort; observed class(es): ",
         if (length(classes) == 0) "none"
         else paste(classes, collapse = ", "), call. = FALSE)
  }

  by_study <- tapply(y, as.character(sdata$study),
                     function(v) length(unique(stats::na.omit(v))))
  single <- names(by_study)[!is.na(by_study) & by_study < 2]
  if (length(single)) {
    warning("Studies with only one outcome class for '", params$outcome, "': ",
            paste(single, collapse = ", "),
            " -- kept, but may be dropped by the model.", call. = FALSE)
  }

  invisible(TRUE)
}

# -----------------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------------
.load_subcohort <- function(subcohort) {
  fp <- file.path(repo_root(), "AnalyticCohort", paste0(subcohort, "_ps.RData"))
  if (!file.exists(fp)) {
    stop("No sub-cohort file at ", fp, call. = FALSE)
  }
  obj_name <- paste0(subcohort, "_ps")
  env <- new.env()
  load(fp, envir = env)
  if (!obj_name %in% ls(env)) {
    stop("Sub-cohort file ", fp, " did not contain object '", obj_name, "'.",
         call. = FALSE)
  }
  env[[obj_name]]
}

# Numeric-looking character/factor columns get coerced to numeric; everything
# else is left alone. A fixed term's final type is message()d so the caller
# can see what entered the model.
.coerce_fixed <- function(x) {
  if (is.numeric(x) || is.logical(x)) return(x)
  xc <- as.character(x)
  y  <- suppressWarnings(as.numeric(xc))
  looks_numeric <- all(is.na(y) == is.na(xc))
  if (looks_numeric) y else x
}

.set_outcome_factor <- function(ps, outcome) {
  sd <- as(sample_data(ps), "data.frame")
  sd[[outcome]] <- factor(as.character(sd[[outcome]]), levels = c("0", "1"))
  sample_data(ps) <- sample_data(sd)
  ps
}

.set_fixed_types <- function(ps, fixed, log_prefix = "") {
  if (!length(fixed)) return(ps)
  sd <- as(sample_data(ps), "data.frame")
  for (f in fixed) {
    sd[[f]] <- .coerce_fixed(sd[[f]])
    message(log_prefix, "fixed term '", f, "' type: ",
            paste(class(sd[[f]]), collapse = "/"))
  }
  sample_data(ps) <- sample_data(sd)
  ps
}

.align_both <- function(a, b) {
  keep_s <- intersect(sample_names(a), sample_names(b))
  keep_t <- intersect(taxa_names(a),   taxa_names(b))
  a <- prune_samples(sample_names(a) %in% keep_s, a)
  a <- prune_taxa(  taxa_names(a)   %in% keep_t, a)
  b <- prune_samples(sample_names(b) %in% keep_s, b)
  b <- prune_taxa(  taxa_names(b)   %in% keep_t, b)
  list(a, b)
}

# -----------------------------------------------------------------------------
# prepare_data
# -----------------------------------------------------------------------------
prepare_data <- function(params) {

  # 1) Load sub-cohort and record raw read depth from the FULL sub-cohort counts.
  ps_sub    <- .load_subcohort(params$subcohort)
  raw_depth <- sample_sums(ps_sub)

  # Outcome / schema / data validity.
  sdata_full <- as(sample_data(ps_sub), "data.frame")
  validate_params(params, sdata_full)

  # 2 + 3) Apply the correction. For "none" the apply() does the min_studies
  # filter + zero-sample drop. For "debiasm" DEBIAS-M's built-in two-study
  # filter does the same job; its input is the UNTOUCHED sub-cohort so the
  # saved fit's md5 check runs against what the fit was made from.
  correction_info <- get_correction(params$correction)
  corr_out        <- correction_info$apply(ps_sub, params)
  ps_corrected    <- corr_out$corrected
  ps_uncorrected  <- corr_out$uncorrected

  # Make sure the two arms share samples / taxa going forward.
  aligned        <- .align_both(ps_corrected, ps_uncorrected)
  ps_corrected   <- aligned[[1]]
  ps_uncorrected <- aligned[[2]]

  # 4) Drop samples with a missing outcome or missing fixed term; count by
  # study and reason.
  sd_now <- as(sample_data(ps_corrected), "data.frame")
  outcome_missing <- is.na(sd_now[[params$outcome]])
  fixed_missing <- if (length(params$fixed)) {
    Reduce(`|`, lapply(params$fixed, function(f) is.na(sd_now[[f]])))
  } else {
    rep(FALSE, nrow(sd_now))
  }

  reason <- ifelse(outcome_missing, "outcome_na",
                   ifelse(fixed_missing, "fixed_na", NA_character_))
  sample_losses <- data.frame(
    study  = as.character(sd_now$study),
    reason = reason,
    stringsAsFactors = FALSE
  )
  sample_losses <- sample_losses[!is.na(sample_losses$reason), , drop = FALSE]
  sample_losses <- dplyr::count(dplyr::as_tibble(sample_losses),
                                .data$study, .data$reason, name = "n")

  keep_sample    <- !outcome_missing & !fixed_missing
  ps_corrected   <- prune_samples(keep_sample, ps_corrected)
  ps_uncorrected <- prune_samples(keep_sample, ps_uncorrected)
  ps_corrected   <- prune_taxa(taxa_sums(ps_corrected)   > 0, ps_corrected)
  ps_uncorrected <- prune_taxa(taxa_sums(ps_uncorrected) > 0, ps_uncorrected)
  aligned        <- .align_both(ps_corrected, ps_uncorrected)
  ps_corrected   <- aligned[[1]]
  ps_uncorrected <- aligned[[2]]

  # Pre-prevalence ASV tables (corrected and raw views of the same samples/taxa).
  ps_asv_prefilt             <- ps_corrected
  ps_asv_prefilt_uncorrected <- ps_uncorrected

  # Lineage labels at every higher rank. Depend only on the tax_table, so this
  # pre-prevalence table is the right scope.
  lineage <- lineage_labels(ps_asv_prefilt, .RANKS_HIGHER)

  # 5) Collapse to every higher rank BEFORE any prevalence filter, so a parent
  # aggregated from rare children is still available.
  ps_by_rank <- c(
    list(ASV = ps_asv_prefilt),
    lapply(stats::setNames(.RANKS_HIGHER, .RANKS_HIGHER), function(r) {
      agglomerate_rank(ps_asv_prefilt, r)
    })
  )

  # 6) Per rank: min_prevalence, then min_studies.
  ps_by_rank <- lapply(ps_by_rank, function(x) {
    if (!is.null(params$min_prevalence) && params$min_prevalence > 0) {
      x <- filter_by_prevalence(params$min_prevalence, x)
    }
    .apply_min_studies(x, params$min_studies)
  })

  # 7) Pin the sample set to the ASV-level survivors across every rank.
  asv_samples <- sample_names(ps_by_rank$ASV)
  samples_dropped_at_filter <- setdiff(sample_names(ps_asv_prefilt), asv_samples)
  ps_by_rank <- lapply(ps_by_rank, function(x) {
    keep <- intersect(sample_names(x), asv_samples)
    prune_samples(sample_names(x) %in% keep, x)
  })

  # Factor / numeric coercions applied at every rank, since each table carries
  # its own sample_data copy.
  ps_by_rank <- lapply(ps_by_rank, function(x) {
    x <- .set_outcome_factor(x, params$outcome)
    .set_fixed_types(x, params$fixed, log_prefix = "")
  })
  ps_asv_prefilt             <- .set_outcome_factor(ps_asv_prefilt, params$outcome)
  ps_asv_prefilt             <- .set_fixed_types(ps_asv_prefilt, params$fixed)
  ps_asv_prefilt_uncorrected <- .set_outcome_factor(ps_asv_prefilt_uncorrected,
                                                    params$outcome)
  ps_asv_prefilt_uncorrected <- .set_fixed_types(ps_asv_prefilt_uncorrected,
                                                 params$fixed)

  log10_depth <- log10(raw_depth[asv_samples])

  list(
    params                     = params,
    ps_by_rank                 = ps_by_rank,
    ps_asv_prefilt             = ps_asv_prefilt,
    ps_asv_prefilt_uncorrected = ps_asv_prefilt_uncorrected,
    lineage                    = lineage,
    log10_depth                = log10_depth,
    sample_losses              = sample_losses,
    samples_dropped_at_filter  = samples_dropped_at_filter,
    correction                 = list(
      name          = params$correction,
      normalization = correction_info$normalization,
      transform     = correction_info$transform,
      beta_distance = correction_info$beta_distance
    )
  )
}
