# MetaAnalysis/ — parameterized MaAsLin3 pipeline

One MaAsLin3 run per `runs/<run>/` folder, each isolated by its own `params.R`.
`run_fit.R` fits the model; `render_report.R` produces a self-contained HTML
report. The notebook `MaAsLin3.qmd` is the interactive reference; the code in
`R/` extracts that work into a reusable, parameterized pipeline.

## Layout

```
MetaAnalysis/
  R/
    prepare_data.R        validate_params() + prepare_data()
    corrections.R         batch-correction registry
    check_record.R        params vs run_record.txt comparator (shared)
    fit_maaslin.R         make_formula(), fit_maaslin(), add_outcome_qvals()
    test_prepare_data.R   run against the baseline sub-cohort
    test_persistence_tree.R   toy covers combine_models() + tree directions
    test_qvals.R          unit test of the outcome q-value columns
  template/
    report.qmd            report template (takes params$run_dir)
  runs/
    <run>/
      params.R            run-specific parameters (committed)
      results/            fit artifacts (gitignored)
      results_test/       --ranks test fit artifacts (gitignored)
      report.html         rendered report (gitignored)
      *.log               run logs (gitignored)
  run_fit.R               CLI: fit a run
  render_report.R         CLI: render the report for a run
  MaAsLin3.qmd            reference notebook
```

## Running a new model

1. **Create the run folder**. Names encode everything that makes the run
   distinct, separated by `__`, e.g.
   `runs/baseline__any_agvhd_ever__debiasm__nodepth/`.

2. **Write `params.R`** defining a list called `params`. The fields are:

   | field | type | what it controls |
   |---|---|---|
   | `subcohort` | `"baseline" / "full_fu" / "early_fu" / "trans_to_engraftment"` | which analytic sub-cohort to load from `AnalyticCohort/<subcohort>_ps.RData` |
   | `outcome` | character | binary 0/1/NA column in `sample_data()` used as the MaAsLin3 outcome |
   | `outcome_label` | character | human-readable label (appears in figures and legends) |
   | `correction` | `"none" / "debiasm"` | batch-correction method; see `R/corrections.R` |
   | `adjust_depth` | logical | if TRUE, add `log_depth` (log10 raw reads) as a fixed covariate |
   | `min_prevalence` | numeric or NULL | minimum fraction of samples a taxon must be present in (applied per rank); NULL disables |
   | `min_studies` | integer | minimum number of studies a taxon must be in; DEBIAS-M fixes this at 2 |
   | `fixed` | character vector | additional fixed-effect covariates |
   | `random` | character vector | random-intercept grouping variables |
   | `small_random_effects` | logical | MaAsLin3's small-random-effects adjustment |
   | `refit_correction` | logical | TRUE refits and overwrites a saved DEBIAS-M fit |
   | `seed` | integer | seed for stochastic steps |

3. **Fit the model**:

   ```
   Rscript MetaAnalysis/run_fit.R MetaAnalysis/runs/<run>
   ```

   Options:
   - `--force` overwrite existing results.
   - `--if-needed` exit 0 without fitting when all four marker files
     (`model_results.rds`, `model_input.rds`, `run_record.txt`,
     `session_info.txt`) exist, `params.R` still matches `run_record.txt`,
     and the recorded md5s of the sub-cohort file and (for DEBIAS-M) the
     correction file still match what is on disk. Otherwise refit and
     overwrite — so this is the safe option for pipeline scripts that want
     "rebuild the stale runs only".
   - `--ranks Phylum,Class` fit only those ranks and write to `results_test/`
     instead of `results/`.
   - `--force` and `--if-needed` cannot be combined.

   Writes `model_results.rds`, `model_input.rds`, `run_record.txt`, and
   `session_info.txt` atomically: every file goes to `<name>.tmp` first and is
   renamed at the end, so a crashed run never leaves a "complete"-looking
   folder.

4. **Render the report**:

   ```
   Rscript MetaAnalysis/render_report.R MetaAnalysis/runs/<run>
   ```

   Reads only `params.R` and `results/`. Stops if `params.R` no longer matches
   `run_record.txt`. Renders the template in a temporary folder (so several
   reports can render at once) and writes `report.html` beside `params.R`.
   Never refits a model.

## Filtering order

`prepare_data()` in `R/prepare_data.R` applies filters in this exact order.
The before/after `nsamples()` and `ntaxa()` that result are returned under
`sample_losses` and `samples_dropped_at_filter`.

1. **Load the sub-cohort** and record each sample's raw read depth.
2. **Correction**. For `"none"`: drop taxa present in fewer than `min_studies`
   studies, then drop zero-count samples. For `"debiasm"`: pass the
   *untouched* sub-cohort to DEBIAS-M, which applies its own >=2-study taxon
   filter and returns a relative-abundance table. Both arms end up with the
   same taxa and samples when `min_studies == 2`, which lets the before/after
   panels in the report be compared fairly.
3. **Drop samples with a missing outcome or missing fixed term**, and count
   losses by (study, reason).
4. **Agglomerate to higher ranks** (Species, Genus, Family, Order, Class,
   Phylum) *before* any prevalence filter, so a rare child does not hide a
   more-prevalent parent.
5. **Per-rank filter**: `min_prevalence`, then `min_studies`.
6. **Pin the sample set to the ASV-level survivors** across every rank, so the
   model is fit on the same samples at every rank.

The outcome column is then coerced to `factor(levels = c("0", "1"))` and
numeric-looking fixed-effect covariates are coerced to numeric.

## Q-values

Three q-value columns travel with every row of `fit_maaslin()`'s output.

| column | computed by | scope |
|---|---|---|
| `q_maaslin` | `maaslin3:::add_qvals()` | BH across every row of both streams — every fixed-effect term, not just the outcome |
| `q_outcome` | `add_outcome_qvals()` | BH on the outcome's p-values only, within each `(rank, model)` |
| `q_outcome_combined` | `add_outcome_qvals()` | BH on the outcome's p-values only, within each `rank`, pooling the abundance and prevalence streams |

Rows whose fit `error` is non-NA are masked to NA before the outcome BH steps,
so a failed fit never contributes to the discovery rate.

`q_maaslin` is the cleanest comparison to published MaAsLin3 numbers but
includes nuisance-term tests. `q_outcome` is the number to use when reporting
significance for the outcome. `q_outcome_combined` treats a taxon as one test
that can win in either stream, which is usually the right null when drawing
combined trees.

## Adding a correction method

`R/corrections.R` is a registry. Each entry declares its own `apply()`
function and its MaAsLin3 / beta-diversity settings:

```r
CORRECTIONS$newmethod <- list(
  label         = "newmethod",
  normalization = "TSS",        # MaAsLin3 normalization arg
  transform     = "LOG",        # MaAsLin3 transform arg
  beta_distance = "bray",       # distance used in the report's beta plot
  apply = function(ps_sub, params) {
    # Must return list(corrected = <phyloseq>, uncorrected = <phyloseq>)
    # with the same samples and taxa in both; the report relies on them
    # being comparable.
  }
)
```

Everything downstream is driven by those three strings plus the
`apply()` return value, so a new correction is a single entry. The registry
already ships `"none"`, `"debiasm"`, and `"debiasm_log"` (stops — CLR values
can be negative, and MaAsLin3 treats values at or below 0 as absent).

## Tests

```
Rscript MetaAnalysis/R/test_prepare_data.R      # real data, both runs
Rscript MetaAnalysis/R/test_persistence_tree.R  # toy directions + edges
Rscript MetaAnalysis/R/test_qvals.R             # q_outcome and q_outcome_combined
```
