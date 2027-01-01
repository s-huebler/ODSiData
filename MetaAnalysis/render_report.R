#!/usr/bin/env Rscript
# render_report.R
# -----------------------------------------------------------------------------
# Rscript MetaAnalysis/render_report.R <run_dir>
#
# Reads only <run_dir>/params.R and <run_dir>/results/. Verifies that params.R
# still matches results/run_record.txt, copies the template to a temporary
# folder (so several reports can render at once), renders it to a
# self-contained HTML, and places it at <run_dir>/report.html.
# No model is ever refit here.
# -----------------------------------------------------------------------------

args <- commandArgs(trailingOnly = TRUE)
if (!length(args)) {
  stop("Usage: render_report.R <run_dir>", call. = FALSE)
}
run_dir <- normalizePath(args[1], mustWork = TRUE)

root <- Sys.getenv("ODSI_ROOT",
                   unset = path.expand("~/Documents/ODSi/ODSiData"))
source(file.path(root, "MetaAnalysis", "R", "check_record.R"))

params_file  <- file.path(run_dir, "params.R")
record_file  <- file.path(run_dir, "results", "run_record.txt")
results_file <- file.path(run_dir, "results", "model_results.rds")
input_file   <- file.path(run_dir, "results", "model_input.rds")
for (f in c(params_file, record_file, results_file, input_file)) {
  if (!file.exists(f)) stop("Missing required file: ", f, call. = FALSE)
}

# ---- Load params.R -------------------------------------------------------
env <- new.env()
source(params_file, local = env)
if (!"params" %in% ls(env)) {
  stop("params.R in ", run_dir, " did not define 'params'.", call. = FALSE)
}
params <- env$params

# ---- Compare params.R vs run_record.txt ----------------------------------
rec_map <- parse_key_value(record_file)
diffs   <- compare_params_to_record(params, rec_map)
if (length(diffs)) {
  stop("params.R no longer matches results/run_record.txt:\n",
       paste(diffs, collapse = "\n"),
       "\nRerun MetaAnalysis/run_fit.R before rendering.", call. = FALSE)
}

# ---- Copy template to a temp dir and render ------------------------------
template <- file.path(root, "MetaAnalysis", "template", "report.qmd")
if (!file.exists(template)) {
  stop("No template at ", template, call. = FALSE)
}

tmp_dir <- tempfile("report_render_")
dir.create(tmp_dir)
on.exit(unlink(tmp_dir, recursive = TRUE), add = TRUE)

tmp_qmd <- file.path(tmp_dir, "report.qmd")
file.copy(template, tmp_qmd, overwrite = TRUE)

cat("Rendering ", basename(run_dir), "\n", sep = "")
status <- system2("quarto",
                  c("render", shQuote(tmp_qmd),
                    "-P", paste0("run_dir:", run_dir)),
                  stdout = "", stderr = "")
if (status != 0L) {
  stop("quarto render failed with exit status ", status, call. = FALSE)
}

tmp_html   <- file.path(tmp_dir, "report.html")
final_html <- file.path(run_dir, "report.html")
if (!file.exists(tmp_html)) {
  stop("Rendering did not produce ", tmp_html, call. = FALSE)
}
file.copy(tmp_html, final_html, overwrite = TRUE)
cat("Wrote ", final_html, "\n", sep = "")
