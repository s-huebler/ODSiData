# fit_maaslin.R
# -----------------------------------------------------------------------------
# Fit one MaAsLin3 model per rank, reusing prepare_data() output. Mirrors
# maaslin3_pipeline() in MetaAnalysis/MaAsLin3.qmd: raw counts (or whatever
# the correction returns) go in, MaAsLin3 does its own normalization and
# transform per the correction's settings, and one row is kept per taxon
# for the outcome's abundance and prevalence streams.
# -----------------------------------------------------------------------------

suppressPackageStartupMessages({
  library(phyloseq)
  library(maaslin3)
  library(dplyr)
  library(tibble)
  library(tidyr)
})

# ----- Formula -----
# ~ outcome + fixed... + log_depth? + (1 | random1) + (1 | random2)...
make_formula <- function(params) {
  terms <- c(params$outcome, params$fixed)
  if (isTRUE(params$adjust_depth)) terms <- c(terms, "log_depth")
  rand <- paste0("(1 | ", params$random, ")")
  paste("~", paste(c(terms, rand), collapse = " + "))
}

# ----- Cores -----
# SLURM_CPUS_PER_TASK wins when running under Slurm; otherwise leave headroom.
n_cores <- function() {
  slurm <- suppressWarnings(as.integer(Sys.getenv("SLURM_CPUS_PER_TASK",
                                                  unset = "")))
  if (!is.na(slurm) && slurm > 0) return(slurm)
  max(1L, parallel::detectCores() - 2L)
}

# Label pattern used by agglomerate_rank() / persistence_tree.R for taxa with
# no assignment at a rank. ASVs (feature IDs) never match.
.is_unassigned_label <- function(x) {
  grepl(" \\(unassigned [A-Za-z]+\\)$|^Unassigned ", as.character(x))
}

# Fit one rank. Returns a tibble with one row per taxon x model for the outcome
# term only. MaAsLin3's per-feature output files land under out_root/<rank>/.
fit_one_rank <- function(ps, rank_name, formula, correction, params, out_root) {

  feat <- as(otu_table(ps), "matrix")
  if (taxa_are_rows(ps)) feat <- t(feat)
  meta <- as(sample_data(ps), "data.frame")
  stopifnot(identical(rownames(feat), rownames(meta)))

  # MaAsLin3 sanitises feature names, so map through safe IDs and translate
  # back at the end (same trick as MaAsLin3.qmd).
  ids    <- sprintf("F%05d", seq_len(ncol(feat)))
  id_map <- tibble::tibble(feature_id = ids, feature = colnames(feat))
  colnames(feat) <- ids

  fit <- maaslin3::maaslin3(
    input_data     = as.data.frame(feat),
    input_metadata = meta,
    output         = file.path(out_root, rank_name),
    formula        = formula,
    normalization  = correction$normalization,
    transform      = correction$transform,
    min_abundance  = 0,
    min_prevalence = 0,
    max_significance = 0.1,
    median_comparison_abundance = TRUE,
    small_random_effects = isTRUE(params$small_random_effects),
    plot_summary_plot = FALSE,
    plot_associations = FALSE,
    cores     = n_cores(),
    verbosity = "WARN"
  )

  tax <- as.data.frame(as(tax_table(ps), "matrix")) %>%
    tibble::rownames_to_column("feature")

  dplyr::bind_rows(fit$fit_data_abundance$results,
                   fit$fit_data_prevalence$results) %>%
    dplyr::filter(.data$metadata == params$outcome) %>%
    tibble::as_tibble() %>%
    dplyr::rename(feature_id = .data$feature) %>%
    dplyr::left_join(id_map, by = "feature_id") %>%
    dplyr::transmute(rank       = rank_name,
                     model      = .data$model,
                     feature    = .data$feature,
                     coef       = .data$coef,
                     stderr     = .data$stderr,
                     pval       = .data$pval_individual,
                     q_maaslin  = .data$qval_individual,
                     pval_joint = .data$pval_joint,
                     qval_joint = .data$qval_joint,
                     error      = .data$error,
                     N          = .data$N,
                     N_not_zero = .data$N_not_zero) %>%
    dplyr::left_join(tax, by = "feature") %>%
    dplyr::mutate(is_unassigned = .is_unassigned_label(.data$feature))
}

# BH on the outcome's p-values only, with errored fits masked to NA first.
# q_outcome          separately within each (rank, model)
# q_outcome_combined pooling abundance and prevalence within each rank
add_outcome_qvals <- function(results) {
  results %>%
    dplyr::mutate(.p_for_q = ifelse(is.na(.data$error),
                                    .data$pval, NA_real_)) %>%
    dplyr::group_by(.data$rank, .data$model) %>%
    dplyr::mutate(q_outcome = stats::p.adjust(.data$.p_for_q, method = "BH")) %>%
    dplyr::ungroup() %>%
    dplyr::group_by(.data$rank) %>%
    dplyr::mutate(q_outcome_combined =
                    stats::p.adjust(.data$.p_for_q, method = "BH")) %>%
    dplyr::ungroup() %>%
    dplyr::select(-".p_for_q")
}

# Fit every rank in prepared$ps_by_rank. Attaches log_depth per-sample when
# params$adjust_depth is TRUE.
fit_maaslin <- function(prepared, out_root) {
  params  <- prepared$params
  formula <- make_formula(params)
  message("Formula: ", formula)

  rows <- lapply(names(prepared$ps_by_rank), function(rk) {
    ps <- prepared$ps_by_rank[[rk]]
    if (isTRUE(params$adjust_depth)) {
      sd <- as(sample_data(ps), "data.frame")
      sd$log_depth <- unname(prepared$log10_depth[rownames(sd)])
      sample_data(ps) <- sample_data(sd)
    }
    message("Fitting rank ", rk, " (", ntaxa(ps), " taxa, ",
            nsamples(ps), " samples)")
    fit_one_rank(ps, rk, formula, prepared$correction, params, out_root)
  })

  add_outcome_qvals(dplyr::bind_rows(rows))
}
