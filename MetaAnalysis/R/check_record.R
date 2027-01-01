# check_record.R
# -----------------------------------------------------------------------------
# Compare params.R against results/run_record.txt. Shared between run_fit.R
# (--if-needed skip check) and render_report.R (refuse to render if params
# have drifted since the fit).
# -----------------------------------------------------------------------------

# Parse a key=value file (the format run_fit.R writes) into a named character
# vector. Lines without '=' are ignored. The value can itself contain '='.
parse_key_value <- function(path) {
  lines <- readLines(path, warn = FALSE)
  out <- character()
  for (line in lines) {
    if (!nzchar(line)) next
    m <- regmatches(line, regexpr("=", line), invert = TRUE)[[1]]
    if (length(m) >= 2) out[m[1]] <- paste(m[-1], collapse = "=")
  }
  out
}

# Fields that are committed to params.R and must match run_record.txt.
# refit_correction is intentionally out: it is an operational toggle for the
# DEBIAS-M fit, not a scientific setting that should invalidate results.
.RECORD_KEYS <- c("subcohort", "outcome", "outcome_label", "correction",
                  "adjust_depth", "min_prevalence", "min_studies",
                  "fixed", "random", "small_random_effects", "seed")

# Returns character() when params match, else a vector of "key: ..." strings
# describing each disagreement. Used both as a gate (is.null-ish check) and
# as a message payload.
compare_params_to_record <- function(params, record_map) {
  diffs <- character()
  for (k in .RECORD_KEYS) {
    p_val <- params[[k]]
    p_str <- if (is.null(p_val) || length(p_val) == 0L) ""
             else paste(as.character(p_val), collapse = ",")
    r_str <- if (k %in% names(record_map)) as.character(record_map[[k]]) else ""
    if (!identical(p_str, r_str)) {
      diffs <- c(diffs, sprintf("  %-20s params='%s'   record='%s'",
                                k, p_str, r_str))
    }
  }
  diffs
}
