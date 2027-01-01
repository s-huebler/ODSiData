#!/usr/bin/env Rscript
# build_index.R
# -----------------------------------------------------------------------------
# Writes a self-contained MetaAnalysis/index.html: one row per run under
# MetaAnalysis/runs/, with status, parameters, sample/person counts,
# significant-taxon counts at p<0.05 and q<0.1 for the three streams, fit
# errors, run time, and a relative link to the run's report.html. A broken
# run becomes an error row instead of stopping the script.
#
# Uses only packages already in chpc/r_env_versions.tsv. The table is sorted
# by clicking a column header, via a tiny inline JS snippet.
# -----------------------------------------------------------------------------

suppressPackageStartupMessages({
  library(phyloseq)
  library(dplyr)
  library(tibble)
  library(knitr)
})

root <- Sys.getenv("ODSI_ROOT",
                   unset = path.expand("~/Documents/ODSi/ODSiData"))
source(file.path(root, "MetaAnalysis", "R", "check_record.R"))
source(file.path(root, "Functions", "persistence_tree.R"))  # combine_models()

runs_dir <- file.path(root, "MetaAnalysis", "runs")
out_html <- file.path(root, "MetaAnalysis", "index.html")

MARKERS <- c("model_results.rds", "model_input.rds",
             "run_record.txt", "session_info.txt")

candidate_dirs <- list.dirs(runs_dir, recursive = FALSE)
candidate_dirs <- candidate_dirs[file.exists(file.path(candidate_dirs, "params.R"))]

# --- Per-run summary; any error inside becomes a single error row -----------
summarise_run <- function(run_dir) {
  row <- list(run          = basename(run_dir),
              status       = NA_character_,
              subcohort    = "",
              outcome      = "",
              correction   = "",
              adjust_depth = "",
              min_prev     = "",
              fixed        = "",
              random       = "",
              samples      = NA_integer_,
              people       = NA_integer_,
              abund_p05    = NA_integer_,
              abund_q10    = NA_integer_,
              prev_p05     = NA_integer_,
              prev_q10     = NA_integer_,
              comb_p05     = NA_integer_,
              comb_q10     = NA_integer_,
              fit_errors   = NA_integer_,
              elapsed_min  = "",
              link         = "")

  # 1) params.R
  params_env <- new.env()
  params_ok <- tryCatch({ source(file.path(run_dir, "params.R"), local = params_env); TRUE },
                       error = function(e) FALSE)
  if (!params_ok || !"params" %in% ls(params_env)) {
    row$status <- "broken params.R"
    return(row)
  }
  p <- params_env$params
  row$subcohort    <- as.character(p$subcohort   %||% "")
  row$outcome      <- as.character(p$outcome     %||% "")
  row$correction   <- as.character(p$correction  %||% "")
  row$adjust_depth <- as.character(isTRUE(p$adjust_depth))
  row$min_prev     <- if (is.null(p$min_prevalence)) "" else as.character(p$min_prevalence)
  row$fixed        <- if (length(p$fixed))  paste(p$fixed,  collapse = ",") else ""
  row$random       <- if (length(p$random)) paste(p$random, collapse = ",") else ""

  # 2) result files + status
  res_dir <- file.path(run_dir, "results")
  res_ok <- all(file.exists(file.path(res_dir, MARKERS)))
  rep_ok <- file.exists(file.path(run_dir, "report.html"))

  if (rep_ok) row$link <- paste0("runs/", basename(run_dir), "/report.html")

  if (!res_ok) {
    row$status <- "no results"
    return(row)
  }

  rec <- tryCatch(parse_key_value(file.path(res_dir, "run_record.txt")),
                  error = function(e) character())
  diffs <- tryCatch(compare_params_to_record(p, rec),
                    error = function(e) character())
  if (length(diffs)) {
    row$status <- "out of date"
  } else if (!rep_ok) {
    row$status <- "no report"
  } else {
    row$status <- "complete"
  }

  # 3) content from the fit (keep going even if a file is corrupt)
  mr <- tryCatch(readRDS(file.path(res_dir, "model_results.rds")),
                 error = function(e) NULL)
  if (is.null(mr)) {
    row$status <- paste(row$status, "/ broken results.rds")
    return(row)
  }

  mi <- tryCatch(readRDS(file.path(res_dir, "model_input.rds")),
                 error = function(e) NULL)
  if (!is.null(mi) && !is.null(mi$prepared$ps_by_rank$ASV)) {
    sd <- as(sample_data(mi$prepared$ps_by_rank$ASV), "data.frame")
    row$samples <- nsamples(mi$prepared$ps_by_rank$ASV)
    row$people  <- dplyr::n_distinct(sd$person)
  }

  # Significance counts
  n_sig <- function(df, col, cut) {
    x <- df[is.na(df$error), , drop = FALSE]
    sum(!is.na(x[[col]]) & x[[col]] < cut, na.rm = TRUE)
  }
  abund <- mr[mr$model == "linear",   , drop = FALSE]
  prev  <- mr[mr$model == "logistic", , drop = FALSE]
  row$abund_p05 <- n_sig(abund, "pval",      0.05)
  row$abund_q10 <- n_sig(abund, "q_outcome", 0.10)
  row$prev_p05  <- n_sig(prev,  "pval",      0.05)
  row$prev_q10  <- n_sig(prev,  "q_outcome", 0.10)

  cm_p <- tryCatch(combine_models(mr, 0.05, "p"), error = function(e) NULL)
  cm_q <- tryCatch(combine_models(mr, 0.10, "q"), error = function(e) NULL)
  row$comb_p05 <- if (is.null(cm_p)) NA_integer_ else sum(cm_p$sig, na.rm = TRUE)
  row$comb_q10 <- if (is.null(cm_q)) NA_integer_ else sum(cm_q$sig, na.rm = TRUE)

  row$fit_errors <- sum(!is.na(mr$error))

  t_s <- suppressWarnings(as.numeric(rec[["elapsed_sec"]]))
  row$elapsed_min <- if (is.na(t_s)) "" else sprintf("%.1f", t_s / 60)

  row
}

`%||%` <- function(a, b) if (is.null(a)) b else a

rows <- lapply(candidate_dirs, function(d) {
  tryCatch(summarise_run(d),
           error = function(e) list(run = basename(d),
                                    status = paste("error:", conditionMessage(e))))
})

# Assemble into a data.frame with a fixed column order.
all_cols <- c("run", "status", "subcohort", "outcome", "correction",
              "adjust_depth", "min_prev", "fixed", "random",
              "samples", "people",
              "abund_p05", "abund_q10", "prev_p05", "prev_q10",
              "comb_p05", "comb_q10",
              "fit_errors", "elapsed_min", "link")

df <- do.call(rbind, lapply(rows, function(r) {
  vals <- lapply(all_cols, function(c) if (is.null(r[[c]])) "" else r[[c]])
  names(vals) <- all_cols
  as.data.frame(vals, stringsAsFactors = FALSE)
}))

# Friendlier headers.
headers <- c(
  run = "run", status = "status", subcohort = "sub-cohort",
  outcome = "outcome", correction = "correction",
  adjust_depth = "depth", min_prev = "prev",
  fixed = "fixed", random = "random",
  samples = "samples", people = "people",
  abund_p05 = "abund p<.05", abund_q10 = "abund q<.10",
  prev_p05  = "prev p<.05",  prev_q10  = "prev q<.10",
  comb_p05  = "comb p<.05",  comb_q10  = "comb q<.10",
  fit_errors = "fit errors", elapsed_min = "time (min)",
  link = "report"
)

esc <- function(x) {
  x <- as.character(x)
  x <- gsub("&", "&amp;", x, fixed = TRUE)
  x <- gsub("<", "&lt;",  x, fixed = TRUE)
  x <- gsub(">", "&gt;",  x, fixed = TRUE)
  x[is.na(x)] <- ""
  x
}

# Clickable link cell (unescaped); everything else is HTML-escaped.
df$link <- ifelse(df$link == "" | is.na(df$link), "",
                  sprintf('<a href="%s">report</a>', df$link))

td_cells <- function(r) {
  parts <- character(length(all_cols))
  for (i in seq_along(all_cols)) {
    col <- all_cols[i]
    v   <- r[[col]]
    if (col == "link") {
      parts[i] <- sprintf('<td>%s</td>', ifelse(is.na(v), "", v))
    } else {
      parts[i] <- sprintf('<td>%s</td>', esc(v))
    }
  }
  paste(parts, collapse = "")
}

status_class <- function(s) {
  if (is.na(s) || s == "") return("")
  if (s == "complete")      return(' class="status-complete"')
  if (s == "out of date")   return(' class="status-ood"')
  if (s == "no results")    return(' class="status-missing"')
  if (s == "no report")     return(' class="status-missing"')
  return(' class="status-error"')
}

tr_rows <- vapply(seq_len(nrow(df)), function(i) {
  sprintf('<tr%s>%s</tr>',
          status_class(df$status[i]),
          td_cells(as.list(df[i, , drop = FALSE])))
}, character(1))

th_row <- paste(sprintf('<th>%s</th>', headers[all_cols]), collapse = "")

# Minimal self-contained page: inline CSS, inline JS for column sorting.
css <- '
body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; margin: 2em auto;
       max-width: 1600px; padding: 0 1em; color: #222; }
h1 { font-size: 1.4em; }
p.small { color: #666; font-size: 0.9em; }
table { border-collapse: collapse; width: 100%; font-size: 13px; }
th, td { padding: 6px 8px; border: 1px solid #ddd; text-align: left; vertical-align: top; }
th { background: #f4f4f4; cursor: pointer; user-select: none; position: sticky; top: 0; }
th:hover { background: #e9e9e9; }
th.asc::after  { content: " \25B2"; }
th.desc::after { content: " \25BC"; }
tr.status-complete { background: #f4fbf4; }
tr.status-ood      { background: #fff5e0; }
tr.status-missing  { background: #fff0f0; }
tr.status-error    { background: #ffe6e6; }
td a { color: #0366d6; text-decoration: none; }
td a:hover { text-decoration: underline; }
'

js <- "
document.addEventListener('DOMContentLoaded', function() {
  var table = document.querySelector('table');
  if (!table) return;
  var ths = table.tHead.querySelectorAll('th');
  ths.forEach(function(th, idx) {
    th.addEventListener('click', function() {
      var tbody = table.tBodies[0];
      var rows  = Array.prototype.slice.call(tbody.rows);
      var asc   = !th.classList.contains('asc');
      ths.forEach(function(h) { h.classList.remove('asc', 'desc'); });
      th.classList.add(asc ? 'asc' : 'desc');
      rows.sort(function(a, b) {
        var aT = (a.cells[idx] || {}).textContent || '';
        var bT = (b.cells[idx] || {}).textContent || '';
        aT = aT.trim(); bT = bT.trim();
        var an = parseFloat(aT), bn = parseFloat(bT);
        if (!isNaN(an) && !isNaN(bn) && aT !== '' && bT !== '')
          return asc ? an - bn : bn - an;
        return asc ? aT.localeCompare(bT) : bT.localeCompare(aT);
      });
      rows.forEach(function(r) { tbody.appendChild(r); });
    });
  });
});
"

html <- paste0(
  '<!DOCTYPE html>\n<html lang="en"><head><meta charset="utf-8">',
  '<title>MetaAnalysis runs</title><style>', css, '</style></head><body>',
  '<h1>MetaAnalysis runs</h1>',
  sprintf('<p class="small">%d runs. Click any column header to sort. ',
          nrow(df)),
  'Significance columns count taxa with no fit error and the stated threshold ',
  '(<code>q_outcome</code> for abund/prev columns, <code>q_outcome_combined</code> ',
  'for comb columns).</p>',
  '<table><thead><tr>', th_row, '</tr></thead><tbody>',
  paste(tr_rows, collapse = "\n"),
  '</tbody></table>',
  '<script>', js, '</script></body></html>'
)

writeLines(html, out_html)
cat("Wrote", out_html, "(", nrow(df), "runs)\n")
