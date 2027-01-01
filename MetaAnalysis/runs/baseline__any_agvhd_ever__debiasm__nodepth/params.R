# Baseline sub-cohort, any_agvhd_ever outcome, DEBIAS-M correction, depth NOT
# adjusted. Paired with baseline__any_agvhd_ever__none__depth so the two runs
# are comparable before / after batch correction.

params <- list(
  # Analytic sub-cohort to load from AnalyticCohort/<subcohort>_ps.RData.
  subcohort = "baseline",

  # Binary outcome column in sample_data(), coded 0 / 1 / NA.
  outcome = "any_agvhd_ever",

  # Short human-readable outcome label for plots and headings.
  outcome_label = "aGVHD",

  # Batch correction to apply before MaAsLin3; see MetaAnalysis/R/corrections.R.
  correction = "debiasm",

  # TRUE adds log10 raw read depth as a fixed-effect covariate in the fit.
  adjust_depth = FALSE,

  # Minimum per-rank sample prevalence. NULL disables the filter.
  min_prevalence = 0.10,

  # Minimum number of studies a taxon must appear in. DEBIAS-M fixes this at 2.
  min_studies = 2,

  # Fixed-effect covariates besides the outcome (and log_depth when adjust_depth).
  fixed = character(0),

  # Random-effect grouping variables. "person" nested in "study".
  random = c("study", "person"),

  # MaAsLin3 small-random-effects adjustment for groups with few samples each.
  small_random_effects = FALSE,

  # TRUE refits DEBIAS-M and overwrites the saved correction.
  refit_correction = FALSE,

  # Seed for stochastic steps (DEBIAS-M, any bootstraps).
  seed = 9134
)
