# test_prepare_data.R
# -----------------------------------------------------------------------------
# Runs prepare_data() on the two seed runs and checks the shape of the result.
# Stops on the first mismatch instead of adjusting expectations.
#
# Run with:
#   Rscript MetaAnalysis/R/test_prepare_data.R
# from the repo root, or set ODSI_ROOT first.
# -----------------------------------------------------------------------------

suppressPackageStartupMessages({
  library(phyloseq)
  library(dplyr)
  library(tidyr)
  library(tibble)
})

root <- Sys.getenv("ODSI_ROOT", unset = path.expand("~/Documents/ODSi/ODSiData"))
source(file.path(root, "MetaAnalysis", "R", "prepare_data.R"))

load_params <- function(path) {
  env <- new.env()
  source(path, local = env)
  if (!"params" %in% ls(env)) stop("No 'params' object in ", path)
  env$params
}

run_names <- c(none = "baseline__any_agvhd_ever__none__depth",
               debiasm = "baseline__any_agvhd_ever__debiasm__nodepth")
run_paths <- file.path(root, "MetaAnalysis", "runs", run_names, "params.R")
names(run_paths) <- names(run_names)

# -----------------------------------------------------------------------------
# Run both
# -----------------------------------------------------------------------------
results <- lapply(run_paths, function(p) {
  cat("\n===== prepare_data(", basename(dirname(p)), ") =====\n", sep = "")
  prepare_data(load_params(p))
})

# -----------------------------------------------------------------------------
# Shape checks at pre-prevalence ASV level
# -----------------------------------------------------------------------------
expected_people <- tribble(
  ~study,        ~`0`, ~`1`,
  "Artacho",       48L,  56L,
  "DAmico",        10L,  10L,
  "Fujimoto",      25L,  21L,
  "Ingham",        10L,  10L,
  "Liu",           27L,  30L,
  "Orberg",        29L,  36L,
  "Vallet",         9L,  20L
) %>% dplyr::arrange(study)

check_run <- function(name, r) {
  cat("\n---- ", name, " ----\n", sep = "")
  ps <- r$ps_asv_prefilt
  sd <- as(sample_data(ps), "data.frame")
  n_sam  <- nsamples(ps)
  n_tax  <- ntaxa(ps)
  n_pers <- dplyr::n_distinct(sd$person)
  cat("pre-prevalence ASV: ", n_sam, " samples, ", n_pers,
      " people, ", n_tax, " ASVs\n", sep = "")

  if (!(n_sam == 407 && n_pers == 341 && n_tax == 1753)) {
    stop("Pre-prevalence shape differs from (407 samples, 341 people, 1753 ASVs).")
  }

  got <- sd %>%
    dplyr::mutate(outcome = as.character(.data[[r$params$outcome]])) %>%
    dplyr::distinct(study, person, outcome) %>%
    dplyr::count(study, outcome) %>%
    tidyr::pivot_wider(names_from = outcome, values_from = n, values_fill = 0L) %>%
    dplyr::arrange(study) %>%
    dplyr::select(study, `0`, `1`)
  print(got, n = Inf)

  if (!identical(as.data.frame(got), as.data.frame(expected_people))) {
    cat("\nEXPECTED:\n"); print(expected_people, n = Inf)
    stop("Per-study people-by-outcome counts do not match expected.")
  }
}

for (nm in names(results)) check_run(nm, results[[nm]])

# -----------------------------------------------------------------------------
# Both runs should end with the same samples and taxa at every rank
# -----------------------------------------------------------------------------
cat("\n---- same samples and taxa at every rank ----\n")
r1 <- results$none; r2 <- results$debiasm
stopifnot(identical(names(r1$ps_by_rank), names(r2$ps_by_rank)))
for (rk in names(r1$ps_by_rank)) {
  s1 <- sample_names(r1$ps_by_rank[[rk]]); s2 <- sample_names(r2$ps_by_rank[[rk]])
  t1 <- taxa_names(r1$ps_by_rank[[rk]]);   t2 <- taxa_names(r2$ps_by_rank[[rk]])
  cat(sprintf("%-8s none: %4d samp / %4d taxa   debiasm: %4d samp / %4d taxa",
              rk, length(s1), length(t1), length(s2), length(t2)))
  if (!setequal(s1, s2)) { cat("  SAMPLES DIFFER\n"); stop("samples differ at ", rk) }
  if (!setequal(t1, t2)) { cat("  TAXA DIFFER\n");    stop("taxa differ at ", rk) }
  cat("  OK\n")
}

# -----------------------------------------------------------------------------
# baseline + any_agvhd_current must be rejected (only one outcome class)
# -----------------------------------------------------------------------------
cat("\n---- baseline + any_agvhd_current should be rejected ----\n")
bad <- load_params(run_paths[["none"]])
bad$outcome <- "any_agvhd_current"
rej <- try(prepare_data(bad), silent = TRUE)
if (!inherits(rej, "try-error")) {
  stop("prepare_data() accepted an outcome that has only one class.")
}
msg <- attr(rej, "condition")$message
cat("Rejected with: ", msg, "\n", sep = "")
if (!grepl("both 0 and 1", msg, fixed = TRUE)) {
  stop("Rejection message does not mention the missing class.")
}

cat("\nALL CHECKS PASSED\n")
