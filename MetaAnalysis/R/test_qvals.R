# test_qvals.R
# -----------------------------------------------------------------------------
# Unit test for add_outcome_qvals(): q_outcome (BH per rank+model) and
# q_outcome_combined (BH per rank, pooling abundance + prevalence). Fits with a
# non-NA error must have their p-values masked to NA before adjustment.
# -----------------------------------------------------------------------------

suppressPackageStartupMessages({
  library(dplyr)
  library(tibble)
})

root <- Sys.getenv("ODSI_ROOT", unset = path.expand("~/Documents/ODSi/ODSiData"))
source(file.path(root, "MetaAnalysis", "R", "fit_maaslin.R"))

# Toy frame with two ranks, both models, and one errored fit.
df <- tibble::tribble(
  ~rank,  ~model,       ~pval,  ~error,
  "ASV",  "abundance",  0.001,  NA_character_,
  "ASV",  "abundance",  0.02,   NA_character_,
  "ASV",  "abundance",  0.5,    NA_character_,
  "ASV",  "abundance",  0.8,    NA_character_,
  "ASV",  "abundance",  0.03,   "fit failed",      # masked -> NA
  "ASV",  "prevalence", 0.04,   NA_character_,
  "ASV",  "prevalence", 0.2,    NA_character_,
  "ASV",  "prevalence", 0.01,   NA_character_,
  "ASV",  "prevalence", 0.9,    NA_character_,
  "ASV",  "prevalence", NA_real_, NA_character_,   # already NA
  "Genus","abundance",  0.005,  NA_character_,
  "Genus","abundance",  0.07,   NA_character_,
  "Genus","abundance",  0.3,    NA_character_,
  "Genus","prevalence", 0.02,   NA_character_,
  "Genus","prevalence", 0.4,    NA_character_,
  "Genus","prevalence", 0.6,    NA_character_
)

out <- add_outcome_qvals(df)

# ---- Check 1: q_outcome equals BH per (rank, model) on masked p-values ----
check_group <- function(grp) {
  masked <- ifelse(is.na(grp$error), grp$pval, NA_real_)
  expect <- stats::p.adjust(masked, method = "BH")
  stopifnot(isTRUE(all.equal(expect, grp$q_outcome,
                             tolerance = 1e-12,
                             check.attributes = FALSE)))
}

for (key in unique(paste(out$rank, out$model, sep = "||"))) {
  parts <- strsplit(key, "||", fixed = TRUE)[[1]]
  grp <- out[out$rank == parts[1] & out$model == parts[2], ]
  check_group(grp)
}

# ---- Check 2: q_outcome_combined equals BH per rank, pooled across models --
for (rk in unique(out$rank)) {
  grp <- out[out$rank == rk, ]
  masked <- ifelse(is.na(grp$error), grp$pval, NA_real_)
  expect <- stats::p.adjust(masked, method = "BH")
  stopifnot(isTRUE(all.equal(expect, grp$q_outcome_combined,
                             tolerance = 1e-12,
                             check.attributes = FALSE)))
}

# ---- Check 3: errored row's q values are NA --------------------------------
err_row <- out[!is.na(out$error), ]
stopifnot(nrow(err_row) == 1L,
          is.na(err_row$q_outcome),
          is.na(err_row$q_outcome_combined))

cat("q-value unit test: ALL CHECKS PASSED\n")
print(out)
