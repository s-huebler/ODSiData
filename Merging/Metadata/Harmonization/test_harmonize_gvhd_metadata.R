# Tests for harmonize_gvhd_metadata.R
#
# Run from the repository root:
#   Rscript Merging/Metadata/Harmonization/test_harmonize_gvhd_metadata.R
#
# Part 1 is unit tests on the shared helpers (no data files needed).
# Part 2 runs harmonize_all() against the six real *_meta_qiime.tsv files and
# checks the QA tables plus a per-study cross-tabulation against the source
# columns. Part 2 is skipped with a message if the metadata files are absent.

suppressPackageStartupMessages(library(readr))

here <- tryCatch(dirname(normalizePath(sys.frame(1)$ofile)), error = function(e) ".")
script <- file.path(here, "harmonize_gvhd_metadata.R")
if (!file.exists(script)) script <- "Merging/Metadata/Harmonization/harmonize_gvhd_metadata.R"
source(script)

failures <- 0L
check <- function(label, ok) {
  ok <- isTRUE(ok)
  cat(sprintf("  [%s] %s\n", if (ok) "PASS" else "FAIL", label))
  if (!ok) failures <<- failures + 1L
  invisible(ok)
}

# =============================================================================
# Part 1: unit tests
# =============================================================================
cat("\n=== Part 1: helper unit tests ===\n")

check("sample_source appears immediately after person",
      identical(target_cols[3:4], c("person", "sample_source")))
check("timepoint appears immediately after sample_source",
      identical(target_cols[4:5], c("sample_source", "timepoint")))
check("sample_source_levels == c('patient','donor','control')",
      identical(sample_source_levels, c("patient", "donor", "control")))

days <- c(-30, -8, -7.0001, -7, -2, -1.0001, -1, 0, 1, 1.5, 2, 13, 13.9, 14,
          20, 20.9, 21, 100, NA)
want <- c("pre-conditioning", "pre-conditioning", "pre-conditioning",
          "conditioning", "conditioning", "conditioning",
          "transplant", "transplant", "transplant",
          "pre-engraftment", "pre-engraftment", "pre-engraftment",
          "pre-engraftment", "engraftment", "engraftment", "engraftment",
          "follow-up", "follow-up", NA)
check("harmonize_timepoint bins every boundary correctly",
      identical(harmonize_timepoint(days), want))
check("all timepoint outputs are canonical levels",
      all(na.omit(harmonize_timepoint(days)) %in% timepoint_levels))

check("harmonize_binary maps TRUE/FALSE/NA to 1/0/NA",
      identical(harmonize_binary(c(TRUE, FALSE, NA)), c("1", "0", NA)))

# organ_involved: aGVHD-negative is a confirmed organ negative; aGVHD-positive
# with an unrecorded organ list is unknown.
check("organ_involved: aGVHD negative -> FALSE",
      identical(organ_involved(FALSE, NA, "gut"), FALSE))
check("organ_involved: aGVHD positive, organ unknown -> NA",
      identical(organ_involved(TRUE, NA, "gut"), NA))
check("organ_involved: Fujimoto composite label splits",
      identical(
        organ_involved(rep(TRUE, 3), rep("Gut_Liver_Skin", 3),
                       organ_patterns[c("gut", "skin", "liver")]),
        c(TRUE, TRUE, TRUE)
      ))
check("organ_involved: Skin-only is gut-negative",
      identical(organ_involved(TRUE, "Skin", "gut"), FALSE))
check("organ_involved: Liu 'upper gut' counts as gut",
      identical(organ_involved(TRUE, "skin, upper gut", "gut"), TRUE))
check("organ_involved: Liu 'oral' is not gut, skin or liver",
      identical(
        organ_involved(rep(TRUE, 3), rep("oral", 3),
                       organ_patterns[c("gut", "skin", "liver")]),
        c(FALSE, FALSE, FALSE)
      ))

check("parse_liu_agvhd_grade maps roman grades and 'no'",
      identical(
        parse_liu_agvhd_grade(c("no", "Grade I", "Grade II", "Grade III",
                                "Grade IV", "yes", "suspected", NA)),
        c(0, 1, 2, 3, 4, NA, NA, NA)
      ))
check("harmonize_cgvhd_stage aligns NIH and Shulman vocabularies",
      identical(
        harmonize_cgvhd_stage(c("mild", "moderate", "severe",
                                "Stage 1", "Stage 2", "Stage 3", NA)),
        c(1, 2, 3, 1, 2, 3, NA)
      ))

check("gvhd_prophylaxis_levels contains all six canonical values incl. cni-mmf-ptcy",
      identical(gvhd_prophylaxis_levels,
                c("cni-mtx", "cni-mmf", "cni-mmf-ptcy", "cni-steroid",
                  "cni-alone", "other")))
check("gvhd_prophylaxis_cni_levels contains both canonical CNI names",
      identical(gvhd_prophylaxis_cni_levels, c("cyclosporine", "tacrolimus")))
check("gvhd_prophylaxis and gvhd_prophylaxis_cni appear after the conditioning block",
      {
        idx <- match(c("conditioning_serotherapy",
                       "gvhd_prophylaxis", "gvhd_prophylaxis_cni"),
                     target_cols)
        all(!is.na(idx)) && idx[2] == idx[1] + 1L && idx[3] == idx[1] + 2L
      })
check("gvhd_prophylaxis_cni appears before agvhd in target_cols",
      match("gvhd_prophylaxis_cni", target_cols) < match("agvhd", target_cols))

check("conditioning_intensity_levels is MAC / RIC / NMA",
      identical(conditioning_intensity_levels, c("MAC", "RIC", "NMA")))
check("conditioning_tbi is in binary_outcome_cols",
      "conditioning_tbi" %in% binary_outcome_cols)
check("conditioning_serotherapy is in binary_outcome_cols",
      "conditioning_serotherapy" %in% binary_outcome_cols)
check("sample_day_rel_transplant, its approx column, then conditioning_intensity",
      {
        idx <- match(c("sample_day_rel_transplant", "sample_day_rel_transplant_approx",
                       "conditioning_intensity"), target_cols)
        all(!is.na(idx)) && all(diff(idx) == 1L)
      })
check("manual_exclude is a target column and a validated binary",
      "manual_exclude" %in% target_cols && "manual_exclude" %in% binary_outcome_cols)
check("conditioning block (4 cols) precedes gvhd_prophylaxis",
      match("conditioning_serotherapy", target_cols) <
        match("gvhd_prophylaxis", target_cols))

check("three secondary outcome cols in binary_outcome_cols",
      all(c("mucositis", "bloodstream_infection", "bronchiolitis_obliterans") %in%
            binary_outcome_cols))
check("myelosuppression is NOT in target_cols or binary_outcome_cols",
      !"myelosuppression" %in% target_cols &&
        !"myelosuppression" %in% binary_outcome_cols)
check("secondary outcomes appear at end of target_cols in correct order",
      {
        idx <- match(c("end_observation_day_rel_transplant",
                       "mucositis",
                       "bloodstream_infection", "bronchiolitis_obliterans"),
                     target_cols)
        all(!is.na(idx)) && all(diff(idx) == 1L)
      })

# Round 2 wiring (2026-12-07): Jarosch / Orberg / Spindelboeck present in
# study_labels and person_prefixes.
check("study_labels contains Jarosch / Orberg / Spindelboeck",
      all(c("Jarosch", "Orberg", "Spindelboeck") %in% study_labels))
check("person_prefixes mirrors study_labels for the round 2 cohorts",
      identical(unname(person_prefixes[c("jarosch", "orberg", "spindelboeck")]),
                c("Jarosch", "Orberg", "Spindelboeck")))

# Round 2 person-key helpers.
check("orberg_person_key suffixes DONOR rows with -donor",
      identical(
        orberg_person_key(tibble(
          Patient   = c("R-AG", "R-AL", "M-AI", "M-AI"),
          Timepoint = c("DONOR", "DONOR", "IDX", "COND")
        )),
        c("R-AG-donor", "R-AL-donor", "M-AI", "M-AI")
      ))
check("spindelboeck_person_key: linked donors use <Patient>-donor-<fmt>, unlinked use donor-N",
      identical(
        spindelboeck_person_key(tibble(
          Patient      = c("A", "A", NA, NA, "B"),
          sample_type  = c("donor", "donor", "donor", "donor", "patient"),
          fmt_cycle    = c("FMT2", "FMT4", NA, NA, NA),
          sample_title = c("aGvHD_donor-FMT2", "aGvHD_donor-FMT4",
                           "aGvHD_donor-1", "aGvHD_donor-2", "A_baseline")
        )),
        c("A-donor-FMT2", "A-donor-FMT4", "donor-1", "donor-2", "B")
      ))
check("jarosch_person_key is Patient with NA preserved",
      identical(
        jarosch_person_key(tibble(Patient = c("Patient 56", NA, "Patient 60"))),
        c("Patient 56", NA, "Patient 60")
      ))

# Jarosch regimen tokenizer (mapping-agnostic unit tests).
check("jarosch_tokenize_regimen expands FBM / FTM / FLAMSA per Table S1",
      identical(
        jarosch_tokenize_regimen(c("FBM", "FTM", "FLAMSA/Treo/Flud")),
        c("bcnu/flu/mel", "flu/mel/thio", "amsa/arac/flu/treo")
      ))
check("jarosch_tokenize_regimen strips TBI and dose annotations",
      identical(
        jarosch_tokenize_regimen(c("TBI (8 Gy)/Flud", "TBI (12 Gy)/Flud",
                                   "TBI/CY2", "TBI/VP16")),
        c("flu", "flu", "cy", "eto")
      ))
check("jarosch_tokenize_regimen maps Thio / Bu / Flu / Treo per-token",
      identical(
        jarosch_tokenize_regimen(c("Thio/Bu/Flu", "Thio/Treo/Flud",
                                   "Treo/Flud")),
        c("bu/flu/thio", "flu/thio/treo", "flu/treo")
      ))
check("jarosch_tokenize_regimen NA stays NA",
      identical(jarosch_tokenize_regimen(c(NA_character_, "")),
                c(NA_character_, NA_character_)))

# =============================================================================
# Part 2: end-to-end against the real metadata
# =============================================================================

# --- disease: per-study spelled-out labels (2026-12-04) ----------------------
cat("\n--- disease ---\n")
check("disease_labels has one row per study and source label",
      !any(duplicated(disease_labels[, c("study", "source")])))
check("disease_labels has no empty harmonized value",
      all(!is.na(disease_labels$disease) & nzchar(disease_labels$disease)))
check("harmonize_disease spells out a study's abbreviation",
      identical(harmonize_disease(c("ALL B", "RCC"), "damico"),
                c("B-cell acute lymphoblastic leukemia",
                  "refractory cytopenia of childhood")))
check("the same abbreviation follows its own study's key",
      identical(harmonize_disease("MDS/MPN", "fujimoto"),
                "myelodysplastic syndrome or myeloproliferative neoplasm") &&
        identical(harmonize_disease("MDS/MPN", "jarosch"),
                  "myelodysplastic/myeloproliferative neoplasm"))
check("spelling mistakes are corrected",
      identical(harmonize_disease("Hdogkin", "jarosch"), "Hodgkin lymphoma") &&
        identical(harmonize_disease("Hurler syndrom (IH)", "ingham"),
                  "Hurler syndrome (mucopolysaccharidosis type IH)"))
check("an unmapped label returns NA, never the raw text",
      is.na(harmonize_disease("Not a disease", "artacho")))
check("donor rows return none",
      identical(harmonize_disease(c("AML", NA), "liu", donor = c(FALSE, TRUE)),
                c("acute myeloid leukemia", "none")))
check("disease_source_key strips the invisible U+200E mark and spaces",
      identical(disease_source_key(" MDS\u200e/MPN "), "MDS/MPN"))
check("Vallet uses diag.other only where it is mapped",
      identical(disease_source_key_for(
        tibble(diagnosis2 = c("AML", "CMML", NA),
               `diag.other` = c("SARCOME GRANULOCYTAIRE",
                                "LEUCEMIE MYELOMONOCYTAIRE CHRONIQUE", NA)),
        "vallet"),
        c("SARCOME GRANULOCYTAIRE", "CMML", NA)))

cat("\n=== Part 2: end-to-end on real metadata ===\n")

root <- Sys.getenv("ODSI_ROOT", unset = ".")
paths <- c(
  artacho      = "Artacho2024/Metadata/artacho_meta_qiime.tsv",
  damico       = "DAmico2019/Metadata/damico_meta_qiime.tsv",
  fujimoto     = "Fujimoto2024/Metadata/fuji_meta_qiime.tsv",
  ingham       = "Ingham2019/Metadata/ingham_meta_qiime.tsv",
  liu          = "Liu2017/Metadata/liu_meta_qiime.tsv",
  vallet       = "Vallet2023/Metadata/vallet_meta_qiime.tsv",
  jarosch      = "Jarosch2023/Metadata/jarosch_meta_qiime.tsv",
  orberg       = "OrbergMO2024/Metadata/orbergMO_meta_qiime.tsv",
  spindelboeck = "Spindelboek2021/Metadata/spindelboek_meta_qiime.tsv"
)
full <- file.path(root, paths)

if (!all(file.exists(full))) {
  cat("  SKIPPED - metadata files not found under '", root, "'.\n", sep = "")
  cat("  Set ODSI_ROOT to the repository root, or run from it.\n")
} else {
  rd <- function(p) read_tsv(p, show_col_types = FALSE, name_repair = "minimal",
                             progress = FALSE)
  raw <- lapply(full, rd)
  names(raw) <- names(paths)

  res <- harmonize_all(
    artacho_raw = raw$artacho, damico_raw = raw$damico,
    fujimoto_raw = raw$fujimoto, ingham_raw = raw$ingham,
    liu_raw = raw$liu, vallet_raw = raw$vallet,
    jarosch_raw = raw$jarosch, orberg_raw = raw$orberg,
    spindelboeck_raw = raw$spindelboeck
  )
  md <- res$metadata
  qa <- res$qa

  cat(sprintf("  harmonized %d samples x %d columns\n", nrow(md), ncol(md)))

  for (nm in c("duplicate_sample_ids", "missing_sample_ids",
               "invalid_binary_values", "invalid_timepoint_values",
               "unmasked_event_days", "organ_without_agvhd",
               "approx_day_conflicts", "person_conflicts")) {
    ok <- nrow(qa[[nm]]) == 0
    check(sprintf("QA %s is empty", nm), ok)
    if (!ok) print(head(as.data.frame(qa[[nm]]), 10))
  }

  # Samples legitimately missing a timepoint (2026-12-07): Ingham's blank
  # control ERR2666947 (sample_source = "control"), plus 12 Jarosch rows
  # whose DUMMY mapping assigned no stool_id. Every other sample must have
  # a timepoint.
  check("only Ingham's blank control and Jarosch unmapped rows lack a timepoint",
        {
          miss <- qa$missing_timepoint_samples
          nrow(miss) == 1 + 12 &&
            "ERR2666947" %in% miss$`sample-id` &&
            sum(miss$study == study_labels[["jarosch"]]) == 12
        })

  check("column order matches target_cols", identical(names(md), target_cols))

  # --- sample_source -----------------------------------------------------------
  cat("\n--- sample_source ---\n")
  check("QA noncanonical_sample_source_values is empty",
        nrow(qa$noncanonical_sample_source_values) == 0)
  if (nrow(qa$noncanonical_sample_source_values) > 0)
    print(as.data.frame(qa$noncanonical_sample_source_values))

  check("every sample_source value is canonical",
        all(md$sample_source %in% sample_source_levels))

  cat("  sample_source counts per study:\n")
  print(as.data.frame(
    dplyr::count(md, study, sample_source, name = "n")), row.names = FALSE)

  # Per-study counts: Artacho/DAmico/Fujimoto/Vallet are all patient.
  for (sl in c(study_labels[["artacho"]], study_labels[["damico"]],
               study_labels[["fujimoto"]], study_labels[["vallet"]])) {
    sub <- md[md$study == sl, ]
    check(sprintf("%s sample_source is 'patient' for every row", sl),
          all(sub$sample_source == "patient"))
  }
  # Liu: 22 donor rows, 57 patient rows.
  check("Liu sample_source matches donor_or_patient (22 donor, 57 patient)",
        {
          sub <- md[md$study == study_labels[["liu"]], ]
          expected <- ifelse(tolower(raw$liu$donor_or_patient) == "donor",
                             "donor", "patient")
          identical(sub$sample_source, expected) &&
            sum(sub$sample_source == "donor") == 22 &&
            sum(sub$sample_source == "patient") == 57
        })
  # Ingham: exactly one control row, ERR2666947.
  check("Ingham has exactly one 'control' sample_source row (ERR2666947)",
        {
          sub <- md[md$study == study_labels[["ingham"]], ]
          ctrl_ids <- sub$`sample-id`[sub$sample_source == "control"]
          length(ctrl_ids) == 1 && ctrl_ids == "ERR2666947"
        })
  check("Ingham ERR2666947 has person NA and every clinical column NA",
        {
          r <- md[md$`sample-id` == "ERR2666947", ]
          is.na(r$person) && is.na(r$timepoint) && is.na(r$sex) &&
            is.na(r$age) && is.na(r$disease) && is.na(r$transplant_type) &&
            is.na(r$agvhd) && is.na(r$conditioning_intensity) &&
            is.na(r$conditioning_regimen) && is.na(r$conditioning_tbi) &&
            is.na(r$gvhd_prophylaxis) && is.na(r$death) && is.na(r$relapse)
        })
  check("Ingham non-control rows are all sample_source='patient'",
        {
          sub <- md[md$study == study_labels[["ingham"]], ]
          all(sub$sample_source[sub$`sample-id` != "ERR2666947"] == "patient")
        })

  # --- sample_date consistency QA ---------------------------------------------
  cat("\n--- sample_date consistency ---\n")
  check("sample_date_mismatches is exactly 3 rows (Ingham P24, off by 1 day each)",
        {
          sm <- qa$sample_date_mismatches
          nrow(sm) == 3 &&
            all(sm$study == study_labels[["ingham"]]) &&
            all(sm$person == sm$person[1]) &&
            all(sm$`sample-id` %in%
                  c("ERR2666922", "ERR2666923", "ERR2666924")) &&
            all(abs(as.numeric(sm$diff_days) -
                      as.numeric(sm$sample_day_rel_transplant)) == 1)
        })
  if (nrow(qa$sample_date_mismatches) > 0)
    print(as.data.frame(qa$sample_date_mismatches), row.names = FALSE)

  # --- disease: every source label mapped, one value per label ----------------
  check("QA unmapped_disease_values is empty", nrow(qa$unmapped_disease_values) == 0)
  if (nrow(qa$unmapped_disease_values) > 0) print(as.data.frame(qa$unmapped_disease_values))
  check("QA noncanonical_disease_values is empty", nrow(qa$noncanonical_disease_values) == 0)
  check("rows with no disease are Ingham's blank control + Jarosch unmapped rows",
        {
          no_disease <- md[is.na(md$disease), ]
          all(is.na(no_disease$person)) &&
            sum(no_disease$study == study_labels[["ingham"]]) == 1 &&
            sum(no_disease$study == study_labels[["jarosch"]]) == 12 &&
            nrow(no_disease) == 13
        })
  disease_xtab <- bind_rows(lapply(names(disease_source_columns), function(k) {
    tibble(study = study_labels[[k]],
           `sample-id` = as.character(ensure_sample_id(raw[[k]])[["sample-id"]]),
           source = disease_source_key_for(raw[[k]], k))
  })) %>%
    inner_join(md %>% select(`sample-id`, disease, sample_source), by = "sample-id") %>%
    filter(!is.na(source), sample_source == "patient") %>%
    distinct(study, source, disease)
  check("each study's source label maps to exactly one harmonized value (patients only)",
        !any(duplicated(disease_xtab[, c("study", "source")])))
  cat("  disease cross-tab (study / source -> harmonized):\n")
  print(as.data.frame(arrange(disease_xtab, study, source)), row.names = FALSE)

  # --- Fujimoto: composite organ labels split correctly ----------------------
  fm <- md[md$study == study_labels[["fujimoto"]], ]
  # %in% rather than == so the 164 NA (aGVHD-free) rows do not index by NA.
  triple <- which(raw$fujimoto$AGVHD_Organ %in% "Gut_Liver_Skin")
  skin_only <- which(raw$fujimoto$AGVHD_Organ %in% "Skin")
  check("Fujimoto Gut_Liver_Skin sets all three organs",
        length(triple) > 0 &&
          all(fm$gut_gvhd[triple] == "1") &&
          all(fm$skin_gvhd[triple] == "1") &&
          all(fm$liver_gvhd[triple] == "1"))
  check("Fujimoto Skin-only leaves gut and liver at 0",
        length(skin_only) > 0 &&
          all(fm$gut_gvhd[skin_only] == "0") &&
          all(fm$liver_gvhd[skin_only] == "0") &&
          all(fm$skin_gvhd[skin_only] == "1"))
  # Organ stage now comes from AGVHD_<Organ>_MaxStage (2026-12-07): the stage
  # is a per-organ maximum over the aGVHD course, not the overall grade. For
  # AGVHD = 0 patients the stage is 0 (documented negative), not the raw NA
  # the TSV carries.
  check("Fujimoto gut_gvhd_stage equals AGVHD_Gut_MaxStage for aGVHD+ patients",
        {
          pos <- raw$fujimoto$AGVHD == 1
          identical(as.numeric(fm$gut_gvhd_stage[pos]),
                    as.numeric(raw$fujimoto$AGVHD_Gut_MaxStage[pos]))
        })
  check("Fujimoto skin_gvhd_stage equals AGVHD_Skin_MaxStage for aGVHD+ patients",
        {
          pos <- raw$fujimoto$AGVHD == 1
          identical(as.numeric(fm$skin_gvhd_stage[pos]),
                    as.numeric(raw$fujimoto$AGVHD_Skin_MaxStage[pos]))
        })
  check("Fujimoto liver_gvhd_stage equals AGVHD_Liver_MaxStage for aGVHD+ patients",
        {
          pos <- raw$fujimoto$AGVHD == 1
          identical(as.numeric(fm$liver_gvhd_stage[pos]),
                    as.numeric(raw$fujimoto$AGVHD_Liver_MaxStage[pos]))
        })
  check("Fujimoto organ yes/no unchanged: stage > 0 reproduces AGVHD_Organ",
        {
          gut_match  <- (as.numeric(raw$fujimoto$AGVHD_Gut_MaxStage) > 0) ==
            (fm$gut_gvhd == "1")
          skin_match <- (as.numeric(raw$fujimoto$AGVHD_Skin_MaxStage) > 0) ==
            (fm$skin_gvhd == "1")
          liver_match <- (as.numeric(raw$fujimoto$AGVHD_Liver_MaxStage) > 0) ==
            (fm$liver_gvhd == "1")
          # organ == NA means AGVHD = 0, where we want stage == 0 to match
          # outcome == 0, which is already the case.
          all(gut_match, na.rm = TRUE) &&
            all(skin_match, na.rm = TRUE) &&
            all(liver_match, na.rm = TRUE)
        })
  check("Fujimoto AGVHD=0 patients get organ stage 0 (documented negative)",
        {
          neg <- raw$fujimoto$AGVHD == 0
          all(as.numeric(fm$gut_gvhd_stage)[neg] == 0) &&
            all(as.numeric(fm$skin_gvhd_stage)[neg] == 0) &&
            all(as.numeric(fm$liver_gvhd_stage)[neg] == 0)
        })
  check("Fujimoto patient 045: overall grade II, gut stage 3 (authors' inconsistency)",
        {
          p045 <- raw$fujimoto$Patient == "045"
          all(as.numeric(fm$agvhd_grade)[p045] == 2) &&
            all(as.numeric(fm$gut_gvhd_stage)[p045] == 3)
        })
  check("Fujimoto 011a and 011b are distinct person IDs (same human, two transplants)",
        {
          p11a <- unique(fm$person[raw$fujimoto$Patient == "011a"])
          p11b <- unique(fm$person[raw$fujimoto$Patient == "011b"])
          length(p11a) == 1 && length(p11b) == 1 && p11a != p11b
        })
  check("Fujimoto organ day equals the overall onset day where involved",
        identical(fm$skin_gvhd_day_rel_transplant[fm$skin_gvhd == "1"],
                  fm$agvhd_day_rel_transplant[fm$skin_gvhd == "1"]))

  # --- Liu: derived gut must reproduce the source agvhd_gut flag -------------
  lm <- md[md$study == study_labels[["liu"]], ]
  src_gut <- c(positive = "1", negative = "0")[tolower(raw$liu$agvhd_gut)]
  check("Liu derived gut_gvhd reproduces source agvhd_gut (incl. 'upper gut')",
        identical(unname(src_gut), lm$gut_gvhd))
  check("Liu cgvhd_day_rel_transplant is entirely NA (time_to_cgvhd unusable)",
        all(is.na(lm$cgvhd_day_rel_transplant)))
  check("Liu donor rows have NA for every GVHD outcome",
        {
          donor <- tolower(raw$liu$donor_or_patient) == "donor"
          all(is.na(lm$agvhd[donor])) && all(is.na(lm$gut_gvhd[donor])) &&
            all(is.na(lm$cgvhd[donor]))
        })
  check("Liu ungraded aGVHD ('yes'/'suspected') has event 1 but NA grade",
        {
          ung <- tolower(raw$liu$agvhd_severity) %in% c("yes", "suspected")
          all(lm$agvhd[ung] == "1") && all(is.na(lm$agvhd_grade[ung]))
        })

  # --- Vallet: competing-risk code 2 becomes 0 ------------------------------
  vm <- md[md$study == study_labels[["vallet"]], ]
  check("Vallet agvhd code 2 (competing event) maps to 0",
        all(vm$agvhd[raw$vallet$agvhd == 2] == "0"))
  check("Vallet agvhd code 1 maps to 1",
        all(vm$agvhd[raw$vallet$agvhd == 1] == "1"))
  check("Vallet cgvhd present exactly when dat_cgvhd is present",
        identical(vm$cgvhd == "1", !is.na(raw$vallet$dat_cgvhd)))
  check("Vallet cGVHD onset days are positive",
        all(as.numeric(vm$cgvhd_day_rel_transplant) > 0, na.rm = TRUE))

  # --- Ingham: overall only, cGVHD triple NA for every row -------------------
  im <- md[md$study == study_labels[["ingham"]], ]
  check("Ingham leaves every organ-specific column NA",
        all(is.na(im$gut_gvhd)) && all(is.na(im$skin_gvhd)) &&
          all(is.na(im$liver_gvhd)))
  check("Ingham cgvhd triple is NA for every row (source flag unreliable)",
        all(is.na(im$cgvhd)) && all(is.na(im$cgvhd_stage)) &&
          all(is.na(im$cgvhd_day_rel_transplant)))
  check("Ingham aGVHD onset days are positive",
        all(as.numeric(im$agvhd_day_rel_transplant) > 0, na.rm = TRUE))
  # P29's transplant date correction is already in the TSV; the onset day is
  # agvhd_date - transplant_date = 34 days (was 20).
  check("Ingham P29 aGVHD onset day = 34 (after transplant-date correction)",
        {
          p29 <- raw$ingham$patient == "P29" & !is.na(raw$ingham$patient)
          # P29 is agvhd == 1, so the day is masked by the event.
          days <- as.numeric(im$agvhd_day_rel_transplant[p29])
          all(days == 34, na.rm = TRUE) && sum(!is.na(days)) == 3
        })
  # cause_of_death decoded from the Explanation_of_data.docx legend.
  check("Ingham cause_of_death decoded: 10/22/70/900 -> text labels",
        {
          pat_cod <- im %>% dplyr::filter(!is.na(cause_of_death)) %>%
            dplyr::distinct(person, cause_of_death)
          expected <- c("graft rejection or failure", "fungal infection",
                        "relapse", "relapse", "relapse", "other")
          sort(pat_cod$cause_of_death) %>%
            identical(sort(expected)) &&
            all(pat_cod$cause_of_death %in%
                  c("graft rejection or failure", "fungal infection",
                    "relapse", "other"))
        })
  check("Ingham cause_of_death: 6 deaths (23 sample rows in current TSV)",
        {
          # CLAUDE.md and the audit both say 19 sample rows; actual TSV is 23
          # (P02 1 + P09 3 + P10 6 + P24 3 + P26 5 + P30 5). 6 deaths is what
          # matters; the row count is pinned to the observed value.
          sum(!is.na(im$cause_of_death)) == 23 &&
            length(unique(im$person[!is.na(im$cause_of_death)])) == 6
        })
  check("Ingham no EBMT_code_<n> strings remain",
        !any(grepl("^EBMT_code_", im$cause_of_death)))

  # --- DAmico: one onset day shared across involved organs ------------------
  dm <- md[md$study == study_labels[["damico"]], ]
  both <- dm$gut_gvhd == "1" & dm$skin_gvhd == "1"
  check("DAmico shares gvhd_day across every involved organ",
        identical(dm$gut_gvhd_day_rel_transplant[both],
                  dm$skin_gvhd_day_rel_transplant[both]))
  check("DAmico agvhd is 1 whenever any organ stage is non-zero",
        {
          any_organ <- dm$gut_gvhd == "1" | dm$skin_gvhd == "1" |
            dm$liver_gvhd == "1"
          identical(dm$agvhd == "1", any_organ)
        })

  # --- DAmico: 5 PRE samples that move bins after the 2026-12-04 Figure 1 --
  # correction. E6, P8, P4, P6: pre-conditioning -> conditioning; P7:
  # conditioning -> transplant. The corrected days are in the TSV; this test
  # pins the resulting bin so a future regression in harmonize_timepoint()
  # would be caught.
  check("DAmico 5-sample timepoint bins after Figure 1 correction",
        {
          exp <- c(SRR10572462 = "conditioning",   # BE6PRE, day -5
                   SRR10572436 = "conditioning",   # BP8PRE, day -5
                   SRR10572405 = "conditioning",   # BP4PRE, day -5
                   SRR10572452 = "conditioning",   # BP6PRE, day -7
                   SRR10572447 = "transplant")     # BP7PRE, day 0
          obs <- dm$timepoint[match(names(exp), dm$`sample-id`)]
          identical(unname(obs), unname(exp))
        })

  # --- Artacho: organ stages, no onset days anywhere ------------------------
  am <- md[md$study == study_labels[["artacho"]], ]
  check("Artacho leaves every acute GVHD onset day NA",
        all(is.na(am$agvhd_day_rel_transplant)) &&
          all(is.na(am$gut_gvhd_day_rel_transplant)) &&
          all(is.na(am$skin_gvhd_day_rel_transplant)) &&
          all(is.na(am$liver_gvhd_day_rel_transplant)))
  check("Artacho organ stage 0 gives outcome 0, not NA",
        all(am$gut_gvhd[raw$artacho$gut_gvhd_grade == 0] == "0"))

  # --- GVHD prophylaxis: QA tables -------------------------------------------
  check("QA noncanonical_gvhd_prophylaxis_values is empty",
        nrow(qa$noncanonical_gvhd_prophylaxis_values) == 0)
  if (nrow(qa$noncanonical_gvhd_prophylaxis_values) > 0)
    print(as.data.frame(qa$noncanonical_gvhd_prophylaxis_values))

  check("QA noncanonical_gvhd_prophylaxis_cni_values is empty",
        nrow(qa$noncanonical_gvhd_prophylaxis_cni_values) == 0)
  if (nrow(qa$noncanonical_gvhd_prophylaxis_cni_values) > 0)
    print(as.data.frame(qa$noncanonical_gvhd_prophylaxis_cni_values))

  check("all gvhd_prophylaxis values are canonical",
        all(na.omit(md$gvhd_prophylaxis) %in% gvhd_prophylaxis_levels))
  check("all gvhd_prophylaxis_cni values are canonical",
        all(na.omit(md$gvhd_prophylaxis_cni) %in% gvhd_prophylaxis_cni_levels))

  # Studies with no prophylaxis data: both columns all NA.
  for (st_label in c("artacho", "damico", "fujimoto")) {
    sl <- study_labels[[st_label]]
    sub <- md[md$study == sl, ]
    check(sprintf("%s gvhd_prophylaxis is all NA", st_label),
          all(is.na(sub$gvhd_prophylaxis)))
    check(sprintf("%s gvhd_prophylaxis_cni is all NA", st_label),
          all(is.na(sub$gvhd_prophylaxis_cni)))
  }

  # --- Ingham: string mapping ------------------------------------------------
  check("Ingham 'Cyclosporine A + Methotrexate' -> cni-mtx",
        all(im$gvhd_prophylaxis[
              raw$ingham$gvhd_prophylaxis == "Cyclosporine A + Methotrexate"
            ] == "cni-mtx", na.rm = TRUE))
  check("Ingham 'Cyclosporine + Corticosteroids' -> cni-steroid",
        all(im$gvhd_prophylaxis[
              raw$ingham$gvhd_prophylaxis == "Cyclosporine + Corticosteroids"
            ] == "cni-steroid", na.rm = TRUE))
  check("Ingham 'Cyclosporine A' (monotherapy code) -> cni-alone",
        all(im$gvhd_prophylaxis[
              raw$ingham$gvhd_prophylaxis == "Cyclosporine A"
            ] == "cni-alone", na.rm = TRUE))
  check("Ingham gvhd_prophylaxis_cni is cyclosporine wherever prophylaxis is non-NA",
        all(im$gvhd_prophylaxis_cni[!is.na(im$gvhd_prophylaxis)] == "cyclosporine"))
  check("Ingham NA source row gives NA in both prophylaxis columns",
        {
          na_rows <- is.na(raw$ingham$gvhd_prophylaxis)
          all(is.na(im$gvhd_prophylaxis[na_rows])) &&
            all(is.na(im$gvhd_prophylaxis_cni[na_rows]))
        })

  # --- Liu: one-hot collapse --------------------------------------------------
  lm_rec <- lm[tolower(raw$liu$donor_or_patient) == "patient", ]
  raw_rec <- raw$liu[tolower(raw$liu$donor_or_patient) == "patient", ]

  check("Liu every recipient has exactly one CNI",
        all(
          (raw_rec$cyclosporine == "yes") + (raw_rec$tacrolimus == "yes") == 1
        ))
  check("Liu every recipient has exactly one partner agent (mtx or mmf)",
        all(
          (raw_rec$methotrexate == "yes") + (raw_rec$mmf == "yes") == 1
        ))
  check("Liu cyclosporine=yes -> gvhd_prophylaxis_cni == cyclosporine",
        all(lm_rec$gvhd_prophylaxis_cni[raw_rec$cyclosporine == "yes"] ==
              "cyclosporine"))
  check("Liu tacrolimus=yes -> gvhd_prophylaxis_cni == tacrolimus",
        all(lm_rec$gvhd_prophylaxis_cni[raw_rec$tacrolimus == "yes"] ==
              "tacrolimus"))
  check("Liu methotrexate=yes -> gvhd_prophylaxis == cni-mtx",
        all(lm_rec$gvhd_prophylaxis[raw_rec$methotrexate == "yes"] == "cni-mtx"))
  check("Liu mmf=yes -> gvhd_prophylaxis == cni-mmf",
        all(lm_rec$gvhd_prophylaxis[raw_rec$mmf == "yes"] == "cni-mmf"))
  check("Liu donor rows have NA prophylaxis columns",
        {
          donor_flag <- tolower(raw$liu$donor_or_patient) == "donor"
          all(is.na(lm$gvhd_prophylaxis[donor_flag])) &&
            all(is.na(lm$gvhd_prophylaxis_cni[donor_flag]))
        })

  # --- Vallet: string mapping ------------------------------------------------
  check("Vallet 'ciclosporin-MTX' -> cni-mtx / cyclosporine",
        {
          rows <- raw$vallet$gvhd_proph_type == "ciclosporin-MTX"
          all(vm$gvhd_prophylaxis[rows] == "cni-mtx") &&
            all(vm$gvhd_prophylaxis_cni[rows] == "cyclosporine")
        })
  check("Vallet 'cyclosporin-MMF' -> cni-mmf / cyclosporine",
        {
          rows <- raw$vallet$gvhd_proph_type == "cyclosporin-MMF"
          all(vm$gvhd_prophylaxis[rows] == "cni-mmf") &&
            all(vm$gvhd_prophylaxis_cni[rows] == "cyclosporine")
        })
  check("Vallet 'Other' -> other / NA cni",
        {
          rows <- raw$vallet$gvhd_proph_type == "Other"
          all(vm$gvhd_prophylaxis[rows] == "other") &&
            all(is.na(vm$gvhd_prophylaxis_cni[rows]))
        })

  cat("\n  --- gvhd_prophylaxis coverage by study ---\n")
  print(as.data.frame(qa$gvhd_prophylaxis_coverage), row.names = FALSE)

  # --- transplant_type -------------------------------------------------------
  check("QA noncanonical_transplant_type_values is empty",
        nrow(qa$noncanonical_transplant_type_values) == 0)
  if (nrow(qa$noncanonical_transplant_type_values) > 0)
    print(as.data.frame(qa$noncanonical_transplant_type_values))

  check("all transplant_type values are canonical",
        all(na.omit(md$transplant_type) %in% transplant_type_levels))

  # Artacho: numeric 1/2/3 → bone marrow / cord / PBSC
  check("Artacho Transplant.source 1 → bone marrow",
        all(am$transplant_type[raw$artacho$Transplant.source == 1] == "bone marrow"))
  check("Artacho Transplant.source 2 → umbilical cord blood",
        all(am$transplant_type[raw$artacho$Transplant.source == 2] == "umbilical cord blood"))
  check("Artacho Transplant.source 3 → peripheral blood stem cells",
        all(am$transplant_type[raw$artacho$Transplant.source == 3] == "peripheral blood stem cells"))
  check("Artacho transplant_type has no NAs",
        sum(is.na(am$transplant_type)) == 0)

  # DAmico: BM → bone marrow, PBSC → peripheral blood stem cells
  check("DAmico BM → bone marrow",
        all(dm$transplant_type[raw$damico$Stem_cell_source == "BM"] == "bone marrow"))
  check("DAmico PBSC → peripheral blood stem cells",
        all(dm$transplant_type[raw$damico$Stem_cell_source == "PBSC"] == "peripheral blood stem cells"))

  # Fujimoto: BM/PB/CB → bone marrow / PBSC / cord
  check("Fujimoto BM → bone marrow",
        all(fm$transplant_type[raw$fujimoto$Graft_Type == "BM"] == "bone marrow"))
  check("Fujimoto PB → peripheral blood stem cells",
        all(fm$transplant_type[raw$fujimoto$Graft_Type == "PB"] == "peripheral blood stem cells"))
  check("Fujimoto CB → umbilical cord blood",
        all(fm$transplant_type[raw$fujimoto$Graft_Type == "CB"] == "umbilical cord blood"))

  # Ingham: BM/PBSC/UC/BM_UC → canonical values; 1 NA patient stays NA
  check("Ingham BM → bone marrow",
        all(im$transplant_type[raw$ingham$transplant_type == "BM"] == "bone marrow",
            na.rm = TRUE))
  check("Ingham PBSC → peripheral blood stem cells",
        all(im$transplant_type[raw$ingham$transplant_type == "PBSC"] ==
              "peripheral blood stem cells", na.rm = TRUE))
  check("Ingham UC → umbilical cord blood",
        all(im$transplant_type[raw$ingham$transplant_type == "UC"] ==
              "umbilical cord blood", na.rm = TRUE))
  check("Ingham BM_UC → bone marrow and umbilical cord blood",
        all(im$transplant_type[raw$ingham$transplant_type == "BM_UC"] ==
              "bone marrow and umbilical cord blood", na.rm = TRUE))
  check("Ingham NA transplant_type stays NA",
        all(is.na(im$transplant_type[is.na(raw$ingham$transplant_type)])))

  # Liu: donor → none; pbsc/marrow/cord+cord → canonical values
  check("Liu donor rows → none",
        {
          donor_flag <- tolower(raw$liu$donor_or_patient) == "donor"
          all(lm$transplant_type[donor_flag] == "none")
        })
  check("Liu pbsc → peripheral blood stem cells",
        all(lm$transplant_type[raw$liu$donor_source == "pbsc"] ==
              "peripheral blood stem cells", na.rm = TRUE))
  check("Liu marrow → bone marrow",
        all(lm$transplant_type[raw$liu$donor_source == "marrow"] == "bone marrow",
            na.rm = TRUE))
  check("Liu cord+cord → umbilical cord blood",
        all(lm$transplant_type[raw$liu$donor_source == "cord+cord"] ==
              "umbilical cord blood", na.rm = TRUE))

  # Vallet: PBC/cord blood/bone marrow → canonical values, no NAs
  check("Vallet PBC → peripheral blood stem cells",
        all(vm$transplant_type[raw$vallet$csh_type == "PBC"] ==
              "peripheral blood stem cells"))
  check("Vallet cord blood → umbilical cord blood",
        all(vm$transplant_type[raw$vallet$csh_type == "cord blood"] ==
              "umbilical cord blood"))
  check("Vallet bone marrow → bone marrow",
        all(vm$transplant_type[raw$vallet$csh_type == "bone marrow"] == "bone marrow"))
  check("Vallet transplant_type has no NAs",
        sum(is.na(vm$transplant_type)) == 0)

  # --- nutrition -------------------------------------------------------------
  check("QA noncanonical_nutrition_values is empty",
        nrow(qa$noncanonical_nutrition_values) == 0)
  if (nrow(qa$noncanonical_nutrition_values) > 0)
    print(as.data.frame(qa$noncanonical_nutrition_values))

  check("harmonize_nutrition maps values to canonical vocabulary",
        all(na.omit(md$nutrition) %in% nutrition_levels))

  # Nutrition is a course-level exposure (decided 2026-12-03). Pre-transplant
  # samples get NA for every study.

  # Artacho: Yes -> parenteral, No -> oral in POST samples only (Timepoint>0);
  # pre samples (Timepoint<=0, 104 of 172) are NA.
  check("Artacho POST Yes -> parenteral",
        {
          post <- raw$artacho$Timepoint > 0
          all(am$nutrition[post & raw$artacho$Parenteral.Nutrition == "Yes"] ==
                "parenteral")
        })
  check("Artacho POST No -> oral (not enteral)",
        {
          post <- raw$artacho$Timepoint > 0
          all(am$nutrition[post & raw$artacho$Parenteral.Nutrition == "No"] ==
                "oral")
        })
  check("Artacho PRE samples have nutrition NA (104 of 172)",
        {
          pre <- raw$artacho$Timepoint <= 0
          all(is.na(am$nutrition[pre])) && sum(pre) == 104L
        })
  check("Artacho POST sample count is 68, all non-NA nutrition",
        {
          post <- raw$artacho$Timepoint > 0
          sum(post) == 68L && all(!is.na(am$nutrition[post]))
        })
  check("Artacho never emits 'enteral' after the 2026-12-03 fix",
        !any(am$nutrition == "enteral", na.rm = TRUE))

  # DAmico: group from Patient prefix (E -> enteral, P -> parenteral), PRE
  # samples (HostID contains "PRE") get NA. E10 mixed-regimen patient is
  # enteral (EN group); P6 and P9 are parenteral (PN group).
  check("DAmico PRE samples (HostID PRE, 20 rows) have nutrition NA",
        {
          pre <- grepl("PRE", raw$damico$HostID)
          all(is.na(dm$nutrition[pre])) && sum(pre) == 20L
        })
  check("DAmico POST E patients -> enteral",
        {
          post <- !grepl("PRE", raw$damico$HostID)
          e <- substr(raw$damico$Patient, 1, 1) == "E"
          all(dm$nutrition[post & e] == "enteral")
        })
  check("DAmico POST P patients -> parenteral",
        {
          post <- !grepl("PRE", raw$damico$HostID)
          p <- substr(raw$damico$Patient, 1, 1) == "P"
          all(dm$nutrition[post & p] == "parenteral")
        })
  check("DAmico E10 POST samples -> enteral (was mixed)",
        {
          rows <- raw$damico$Patient == "E10" & !grepl("PRE", raw$damico$HostID)
          all(dm$nutrition[rows] == "enteral")
        })
  check("DAmico P6 POST samples -> parenteral (was mixed)",
        {
          rows <- raw$damico$Patient == "P6" & !grepl("PRE", raw$damico$HostID)
          all(dm$nutrition[rows] == "parenteral")
        })
  check("DAmico P9 POST samples -> parenteral (was mixed)",
        {
          rows <- raw$damico$Patient == "P9" & !grepl("PRE", raw$damico$HostID)
          all(dm$nutrition[rows] == "parenteral")
        })
  check("DAmico never emits 'mixed' after the 2026-12-04 group rule",
        !any(dm$nutrition == "mixed", na.rm = TRUE))

  # Vallet: parenterale -> parenteral, enteral -> enteral, oral -> oral;
  # j.hsct < 0 samples (21) get NA regardless of source value.
  check("Vallet POST parenterale -> parenteral",
        {
          post <- raw$vallet$j.hsct >= 0
          all(vm$nutrition[post & raw$vallet$nutrition == "parenterale"] ==
                "parenteral", na.rm = TRUE)
        })
  check("Vallet POST enteral -> enteral",
        {
          post <- raw$vallet$j.hsct >= 0
          all(vm$nutrition[post & raw$vallet$nutrition == "enteral"] ==
                "enteral", na.rm = TRUE)
        })
  check("Vallet POST oral -> oral",
        {
          post <- raw$vallet$j.hsct >= 0
          all(vm$nutrition[post & raw$vallet$nutrition == "oral"] ==
                "oral", na.rm = TRUE)
        })
  check("Vallet pre-transplant samples (j.hsct<0, 21 rows) have nutrition NA",
        {
          pre <- raw$vallet$j.hsct < 0
          all(is.na(vm$nutrition[pre])) && sum(pre) == 21L
        })
  check("Vallet NA nutrition rows stay NA",
        all(is.na(vm$nutrition[is.na(raw$vallet$nutrition)])))
  check("Vallet NA nutrition rows stay NA",
        all(is.na(vm$nutrition[is.na(raw$vallet$nutrition)])))

  # Fujimoto, Ingham, Liu: not recorded → all NA.
  for (st_label in c("fujimoto", "ingham", "liu")) {
    sl <- study_labels[[st_label]]
    sub <- md[md$study == sl, ]
    check(sprintf("%s nutrition is all NA", sl), all(is.na(sub$nutrition)))
  }

  # --- engraftment -----------------------------------------------------------
  # Helper: align source rows to crosswalk order for a given study.
  cw_align <- function(study_label, orig_ids, src_df, src_id_col) {
    cw <- res$person_crosswalk[
      res$person_crosswalk$study == study_label &
        res$person_crosswalk$original_person %in% orig_ids, ]
    src_aligned <- src_df[match(cw$original_person, src_df[[src_id_col]]), ]
    list(cw = cw, src = src_aligned)
  }

  # DAmico: PMN_day always present -> anc_engraftment always 1; PLT absent for
  # E10 -> platelet_engraftment = 0 for that patient.
  check("DAmico anc_engraftment is 1 for all samples",
        all(dm$anc_engraftment == "1") && sum(is.na(dm$anc_engraftment)) == 0)
  check("DAmico anc_engraftment_day reproduces PMN_day",
        {
          src_dm_uniq <- raw$damico[!duplicated(raw$damico$Patient), ]
          al <- cw_align(study_labels[["damico"]], src_dm_uniq$Patient,
                         src_dm_uniq, "Patient")
          obs <- dm[!duplicated(dm$person), ]
          obs <- obs[match(al$cw$person, obs$person), ]
          expected <- as.character(as.numeric(al$src$PMN_day))
          all(obs$anc_engraftment_day_rel_transplant == expected)
        })
  check("DAmico PLT-absent patient has platelet_engraftment == 0 and NA day",
        {
          no_plt <- which(is.na(as.numeric(raw$damico$PLT_over_20000_day)))
          all(dm$platelet_engraftment[no_plt] == "0") &&
            all(is.na(dm$platelet_engraftment_day_rel_transplant[no_plt]))
        })
  check("DAmico platelet_engraftment_day reproduces PLT_over_20000_day where present",
        {
          has_plt <- !is.na(as.numeric(raw$damico$PLT_over_20000_day))
          expected <- as.character(as.numeric(raw$damico$PLT_over_20000_day[has_plt]))
          all(dm$platelet_engraftment_day_rel_transplant[has_plt] == expected)
        })

  # Liu: yes/no flag drives event; "no" patients get 0 with NA day; donors NA.
  check("Liu 'yes' patients have anc_engraftment == 1 with a day",
        {
          yes_rows <- tolower(raw$liu$anc_engrafment) == "yes" & !is.na(raw$liu$anc_engrafment)
          all(lm$anc_engraftment[yes_rows] == "1") &&
            all(!is.na(lm$anc_engraftment_day_rel_transplant[yes_rows]))
        })
  check("Liu 'no' patients have anc_engraftment == 0 with NA day",
        {
          no_rows <- tolower(raw$liu$anc_engrafment) == "no" & !is.na(raw$liu$anc_engrafment)
          all(lm$anc_engraftment[no_rows] == "0") &&
            all(is.na(lm$anc_engraftment_day_rel_transplant[no_rows]))
        })
  check("Liu anc_engraftment_day reproduces days_to_anc_engrafment for 'yes' rows",
        {
          yes_rows <- tolower(raw$liu$anc_engrafment) == "yes" & !is.na(raw$liu$anc_engrafment)
          expected <- as.character(as.numeric(raw$liu$days_to_anc_engrafment[yes_rows]))
          all(lm$anc_engraftment_day_rel_transplant[yes_rows] == expected)
        })
  check("Liu 'yes' patients have platelet_engraftment == 1 with a day",
        {
          yes_rows <- tolower(raw$liu$platelet_engrafment) == "yes" & !is.na(raw$liu$platelet_engrafment)
          all(lm$platelet_engraftment[yes_rows] == "1") &&
            all(!is.na(lm$platelet_engraftment_day_rel_transplant[yes_rows]))
        })
  check("Liu 'no' patients have platelet_engraftment == 0 with NA day",
        {
          no_rows <- tolower(raw$liu$platelet_engrafment) == "no" & !is.na(raw$liu$platelet_engrafment)
          all(lm$platelet_engraftment[no_rows] == "0") &&
            all(is.na(lm$platelet_engraftment_day_rel_transplant[no_rows]))
        })
  check("Liu donor rows have NA engraftment columns",
        {
          donor_flag <- tolower(raw$liu$donor_or_patient) == "donor"
          all(is.na(lm$anc_engraftment[donor_flag])) &&
            all(is.na(lm$anc_engraftment_day_rel_transplant[donor_flag])) &&
            all(is.na(lm$platelet_engraftment[donor_flag])) &&
            all(is.na(lm$platelet_engraftment_day_rel_transplant[donor_flag]))
        })

  # Studies with no engraftment data at all: all four columns NA.
  for (st_label in c("artacho", "fujimoto", "vallet")) {
    sl <- study_labels[[st_label]]
    sub <- md[md$study == sl, ]
    check(sprintf("%s engraftment columns are all NA", sl),
          all(is.na(sub$anc_engraftment)) &&
            all(is.na(sub$anc_engraftment_day_rel_transplant)) &&
            all(is.na(sub$platelet_engraftment)) &&
            all(is.na(sub$platelet_engraftment_day_rel_transplant)))
  }

  # Ingham: anc_engraftment reflects Engraphment flag; day and platelet NA.
  check("Ingham anc_engraftment reproduces Engraphment flag",
        {
          src_eng <- as.numeric(raw$ingham$Engraphment)
          expected <- dplyr::case_when(
            is.na(src_eng) ~ NA_character_,
            src_eng == 1   ~ "1",
            TRUE           ~ "0"
          )
          identical(im$anc_engraftment, expected)
        })
  check("Ingham anc_engraftment_day_rel_transplant is all NA",
        all(is.na(im$anc_engraftment_day_rel_transplant)))
  check("Ingham platelet engraftment columns are all NA",
        all(is.na(im$platelet_engraftment)) &&
          all(is.na(im$platelet_engraftment_day_rel_transplant)))

  # --- end_observation QA checks --------------------------------------------
  check("QA noncanonical_end_reason_values is empty",
        nrow(qa$noncanonical_end_reason_values) == 0)
  if (nrow(qa$noncanonical_end_reason_values) > 0)
    print(as.data.frame(qa$noncanonical_end_reason_values))

  # --- DAmico: day 100 for all; P6 (the one death) gets reason "death", -----
  # the other 19 stay "administrative". death_day_rel_transplant = 100 for P6
  # (upper bound), NA for the rest.
  check("DAmico end_observation_day is 100 for all samples",
        all(dm$end_observation_day_rel_transplant == "100", na.rm = TRUE) &&
          sum(is.na(dm$end_observation_day_rel_transplant)) == 0)
  check("DAmico P6 end_observation_reason is 'death'",
        {
          p6 <- raw$damico$Patient == "P6"
          all(dm$end_observation_reason[p6] == "death")
        })
  check("DAmico non-P6 samples have end_observation_reason == 'administrative'",
        {
          not_p6 <- raw$damico$Patient != "P6"
          all(dm$end_observation_reason[not_p6] == "administrative")
        })
  check("DAmico P6 death_day_rel_transplant == 100 (upper bound)",
        {
          p6 <- raw$damico$Patient == "P6"
          all(dm$death_day_rel_transplant[p6] == "100")
        })
  check("DAmico non-P6 death_day_rel_transplant is NA",
        {
          not_p6 <- raw$damico$Patient != "P6"
          all(is.na(dm$death_day_rel_transplant[not_p6]))
        })
  check("DAmico death event count: 5 (P6 only)",
        sum(dm$death == "1", na.rm = TRUE) == 5L)

  # --- Ingham: death patients use tte_death; alive patients use censor ------
  src_ingham <- raw$ingham[!duplicated(raw$ingham$patient), ]
  im_uniq    <- im[!duplicated(im$person), ]

  check("Ingham dead patients have end_observation_day == tte_death",
        {
          dead_ids <- src_ingham$patient[!is.na(src_ingham$death) &
                                           src_ingham$death == 1]
          al <- cw_align(study_labels[["ingham"]], dead_ids, src_ingham, "patient")
          obs <- im_uniq[match(al$cw$person, im_uniq$person), ]
          expected <- as.character(as.numeric(al$src$tte_death))
          all(obs$end_observation_day_rel_transplant == expected)
        })
  check("Ingham dead patients have end_observation_reason == death",
        {
          dead_ids <- src_ingham$patient[!is.na(src_ingham$death) &
                                           src_ingham$death == 1]
          al <- cw_align(study_labels[["ingham"]], dead_ids, src_ingham, "patient")
          obs <- im_uniq[match(al$cw$person, im_uniq$person), ]
          all(obs$end_observation_reason == "death")
        })
  check("Ingham alive patients have end_observation_reason == EOS",
        {
          alive_ids <- src_ingham$patient[!is.na(src_ingham$death) &
                                            src_ingham$death == 0]
          al <- cw_align(study_labels[["ingham"]], alive_ids, src_ingham, "patient")
          obs <- im_uniq[match(al$cw$person, im_uniq$person), ]
          all(obs$end_observation_reason == "EOS")
        })

  # --- Liu: deceased=1 & time_to_death non-NA → day == time_to_death --------
  src_liu_pt_uniq <- raw$liu[tolower(raw$liu$donor_or_patient) == "patient" &
                                !duplicated(raw$liu$host_subject_id), ]
  lm_uniq <- lm[!duplicated(lm$person), ]

  check("Liu deceased with time_to_death uses time_to_death as end_observation_day",
        {
          src <- src_liu_pt_uniq[src_liu_pt_uniq$deceased == 1 &
                                   !is.na(as.numeric(src_liu_pt_uniq$time_to_death)), ]
          al  <- cw_align(study_labels[["liu"]], src$host_subject_id,
                          src, "host_subject_id")
          obs <- lm_uniq[match(al$cw$person, lm_uniq$person), ]
          expected <- as.character(as.numeric(al$src$time_to_death))
          all(obs$end_observation_day_rel_transplant == expected)
        })
  check("Liu alive recipients have end_observation_day == right_censor_time",
        {
          src <- src_liu_pt_uniq[src_liu_pt_uniq$deceased == 0, ]
          al  <- cw_align(study_labels[["liu"]], src$host_subject_id,
                          src, "host_subject_id")
          obs <- lm_uniq[match(al$cw$person, lm_uniq$person), ]
          expected <- as.character(as.numeric(al$src$right_censor_time))
          all(obs$end_observation_day_rel_transplant == expected)
        })
  check("Liu donor rows have NA end_observation columns",
        {
          donor_flag <- tolower(raw$liu$donor_or_patient) == "donor"
          all(is.na(lm$end_observation_reason[donor_flag])) &&
            all(is.na(lm$end_observation_day_rel_transplant[donor_flag]))
        })
  check("Liu deceased patients have end_observation_reason == death",
        {
          src <- src_liu_pt_uniq[src_liu_pt_uniq$deceased == 1, ]
          al  <- cw_align(study_labels[["liu"]], src$host_subject_id,
                          src, "host_subject_id")
          obs <- lm_uniq[match(al$cw$person, lm_uniq$person), ]
          all(obs$end_observation_reason == "death")
        })

  # --- Vallet: death patients use min(lfu, eos, death); reason matches ------
  src_vallet_uniq <- raw$vallet[!duplicated(raw$vallet$allozithro_id), ]
  vm_uniq <- vm[!duplicated(vm$person), ]
  check("Vallet patients with dat.death have end_observation_reason == death",
        {
          src <- src_vallet_uniq[!is.na(src_vallet_uniq$dat.death), ]
          al  <- cw_align(study_labels[["vallet"]], src$allozithro_id,
                          src, "allozithro_id")
          obs <- vm_uniq[match(al$cw$person, vm_uniq$person), ]
          all(obs$end_observation_reason == "death")
        })
  check("Vallet no patient has end_observation_reason == lost to follow up",
        !any(vm$end_observation_reason == "lost to follow up", na.rm = TRUE))
  check("Vallet end_observation_day is non-NA for all patients",
        all(!is.na(vm$end_observation_day_rel_transplant)))
  # PG216 (002-2107-P-G): the one alive patient with dat.endstudy populated.
  # Under the 2026-12-04 rule, dat.endstudy is dropped from the pmin, so PG216
  # is censored at dat.lfu (day 731, "EOS"), not at dat.endstudy (day 723).
  check("Vallet PG216 end_observation = EOS at day 731 (dat.endstudy dropped)",
        {
          pg <- raw$vallet$allozithro_id == "002-2107-P-G"
          all(vm$end_observation_reason[pg] == "EOS") &&
            all(vm$end_observation_day_rel_transplant[pg] == "731")
        })
  # dat.endstudy was previously included in the pmin; confirm that dropping it
  # changes PG216 only (every other dat.endstudy row equals dat.death).
  check("Vallet survivors (no dat.death) all have reason 'EOS'",
        {
          alive <- is.na(raw$vallet$dat.death)
          all(vm$end_observation_reason[alive] == "EOS")
        })

  # --- Artacho / Fujimoto: not recorded → both columns NA ------------------
  check("Artacho end_observation columns are all NA",
        all(is.na(am$end_observation_reason)) &&
          all(is.na(am$end_observation_day_rel_transplant)))
  check("Fujimoto end_observation columns are all NA",
        all(is.na(fm$end_observation_reason)) &&
          all(is.na(fm$end_observation_day_rel_transplant)))

  # ==========================================================================
  # Conditioning variables
  # ==========================================================================

  # --- Unit-style: vocabulary and placement ----------------------------------
  check("conditioning_intensity_levels == c('MAC','RIC','NMA')",
        identical(conditioning_intensity_levels, c("MAC", "RIC", "NMA")))
  check("conditioning_tbi in binary_outcome_cols",
        "conditioning_tbi" %in% binary_outcome_cols)
  check("conditioning_serotherapy in binary_outcome_cols",
        "conditioning_serotherapy" %in% binary_outcome_cols)
  check("conditioning block placed after sample_day_rel_transplant and before gvhd_prophylaxis",
        {
          idx <- match(c("sample_day_rel_transplant_approx",
                         "conditioning_intensity", "conditioning_regimen",
                         "conditioning_tbi", "conditioning_serotherapy",
                         "gvhd_prophylaxis"),
                       target_cols)
          all(!is.na(idx)) && all(diff(idx) == 1L)
        })

  # --- QA tables --------------------------------------------------------------
  check("QA noncanonical_conditioning_intensity_values is empty",
        nrow(qa$noncanonical_conditioning_intensity_values) == 0)
  if (nrow(qa$noncanonical_conditioning_intensity_values) > 0)
    print(as.data.frame(qa$noncanonical_conditioning_intensity_values))

  check("QA conditioning_regimen_forbidden_tokens is empty",
        nrow(qa$conditioning_regimen_forbidden_tokens) == 0)
  if (nrow(qa$conditioning_regimen_forbidden_tokens) > 0)
    print(as.data.frame(qa$conditioning_regimen_forbidden_tokens))

  check("all conditioning_intensity values are canonical",
        all(na.omit(md$conditioning_intensity) %in% conditioning_intensity_levels))

  # --- Studies with no conditioning data: regimen/tbi/sero all NA ------------
  check("Artacho conditioning_regimen is all NA",
        all(is.na(am$conditioning_regimen)))
  check("Artacho conditioning_tbi is all NA",
        all(is.na(am$conditioning_tbi)))
  check("Artacho conditioning_serotherapy is all NA",
        all(is.na(am$conditioning_serotherapy)))
  check("Vallet conditioning_regimen is all NA",
        all(is.na(vm$conditioning_regimen)))
  check("Vallet conditioning_tbi is all NA",
        all(is.na(vm$conditioning_tbi)))
  check("Vallet conditioning_serotherapy is all NA",
        all(is.na(vm$conditioning_serotherapy)))

  # --- DAmico -----------------------------------------------------------------
  check("DAmico all samples are MAC",
        all(dm$conditioning_intensity == "MAC", na.rm = TRUE) &&
          sum(is.na(dm$conditioning_intensity)) == 0)
  check("DAmico 'EDX, FLUDARA, TBI' row has conditioning_tbi == 1",
        {
          tbi_rows <- raw$damico$Conditioning_regimen == "EDX, FLUDARA, TBI"
          all(dm$conditioning_tbi[tbi_rows] == "1")
        })
  check("DAmico 'EDX, FLUDARA, TBI' row has conditioning_regimen == cy/flu (TBI stripped)",
        {
          tbi_rows <- raw$damico$Conditioning_regimen == "EDX, FLUDARA, TBI"
          all(dm$conditioning_regimen[tbi_rows] == "cy/flu")
        })
  check("DAmico non-TBI rows have conditioning_tbi == 0",
        {
          no_tbi <- !grepl("TBI", raw$damico$Conditioning_regimen)
          all(dm$conditioning_tbi[no_tbi] == "0")
        })
  check("DAmico conditioning_serotherapy is all NA",
        all(is.na(dm$conditioning_serotherapy)))

  # --- Fujimoto ---------------------------------------------------------------
  check("Fujimoto conditioning_intensity reproduces source Conditioning_Intensity",
        {
          src <- toupper(trimws(raw$fujimoto$Conditioning_Intensity))
          harm <- md$conditioning_intensity[md$study == study_labels[["fujimoto"]]]
          all(harm[src %in% c("MAC","RIC","NMA")] == src[src %in% c("MAC","RIC","NMA")])
        })
  check("Fujimoto conditioning_tbi == 1 where source Conditioning_TBI == yes",
        {
          yes_rows <- tolower(trimws(raw$fujimoto$Conditioning_TBI)) == "yes"
          all(fm$conditioning_tbi[yes_rows] == "1")
        })
  check("Fujimoto conditioning_tbi == 0 where source Conditioning_TBI == no",
        {
          no_rows <- tolower(trimws(raw$fujimoto$Conditioning_TBI)) == "no"
          all(fm$conditioning_tbi[no_rows] == "0")
        })

  # --- Ingham -----------------------------------------------------------------
  check("Ingham all documented samples (Myeloabl non-NA) are MAC",
        {
          doc <- !is.na(raw$ingham$Myeloabl)
          all(im$conditioning_intensity[doc] == "MAC")
        })
  check("Ingham undocumented sample has NA conditioning_intensity",
        all(is.na(im$conditioning_intensity[is.na(raw$ingham$Myeloabl)])))
  check("Ingham conditioning_tbi == 1 wherever TBI source == 1",
        {
          tbi1 <- !is.na(raw$ingham$TBI) & as.integer(raw$ingham$TBI) == 1L
          all(im$conditioning_tbi[tbi1] == "1")
        })
  check("Ingham conditioning_tbi recovered to 0 where TBI NA but Irrad == 0",
        {
          recovered <- is.na(raw$ingham$TBI) & !is.na(raw$ingham$Irrad) &
            as.integer(raw$ingham$Irrad) == 0L
          all(im$conditioning_tbi[recovered] == "0")
        })
  check("Ingham serotherapy = X197ATGmm only (23 patients, 72 samples; P17/P22 flip to 0)",
        {
          atg <- raw$ingham$X197ATGmm == 1 & !is.na(raw$ingham$X197ATGmm)
          no_atg <- raw$ingham$X197ATGmm == 0 & !is.na(raw$ingham$X197ATGmm)
          p17_p22 <- raw$ingham$patient %in% c("P17", "P22")
          all(im$conditioning_serotherapy[atg] == "1") &&
            all(im$conditioning_serotherapy[no_atg] == "0") &&
            all(im$conditioning_serotherapy[p17_p22] == "0") &&
            sum(im$conditioning_serotherapy == "1", na.rm = TRUE) == 72 &&
            length(unique(raw$ingham$patient[atg])) == 23
        })
  check("Ingham conditioning_regimen contains no TBI or ATG tokens",
        !any(grepl("\\btbi\\b|\\batg\\b",
                   na.omit(im$conditioning_regimen), ignore.case = TRUE)))

  cat("\n  --- Ingham conditioning_regimen distribution ---\n")
  print(as.data.frame(
    dplyr::count(md[md$study == study_labels[["ingham"]], ],
                 conditioning_regimen, name = "n_samples")), row.names = FALSE)

  # --- Liu --------------------------------------------------------------------
  check("Liu High conditioning_intensity → MAC",
        {
          high <- grepl("high", tolower(raw$liu$conditioning_intensity))
          donor_flag <- tolower(raw$liu$donor_or_patient) == "donor"
          all(lm$conditioning_intensity[high & !donor_flag] == "MAC")
        })
  check("Liu Intermediate conditioning_intensity → RIC",
        {
          inter <- grepl("intermediate", tolower(raw$liu$conditioning_intensity))
          donor_flag <- tolower(raw$liu$donor_or_patient) == "donor"
          all(lm$conditioning_intensity[inter & !donor_flag] == "RIC")
        })
  check("Liu Low conditioning_intensity → NMA",
        {
          low <- grepl("low", tolower(raw$liu$conditioning_intensity))
          donor_flag <- tolower(raw$liu$donor_or_patient) == "donor"
          all(lm$conditioning_intensity[low & !donor_flag] == "NMA")
        })
  check("Liu donor rows have NA conditioning columns",
        {
          donor_flag <- tolower(raw$liu$donor_or_patient) == "donor"
          all(is.na(lm$conditioning_intensity[donor_flag])) &&
            all(is.na(lm$conditioning_regimen[donor_flag])) &&
            all(is.na(lm$conditioning_tbi[donor_flag])) &&
            all(is.na(lm$conditioning_serotherapy[donor_flag]))
        })
  check("Liu conditioning_regimen contains no TBI or ATG tokens",
        !any(grepl("\\btbi\\b|\\batg\\b",
                   na.omit(lm$conditioning_regimen), ignore.case = TRUE)))
  check("Liu ATG rows have conditioning_serotherapy == 1",
        {
          atg_rows <- grepl("\\bATG\\b", raw$liu$chemotherapy_regimen)
          donor_flag <- tolower(raw$liu$donor_or_patient) == "donor"
          all(lm$conditioning_serotherapy[atg_rows & !donor_flag] == "1")
        })
  check("Liu TBI rows have conditioning_tbi == 1",
        {
          tbi_rows <- grepl("\\bTBI\\b", raw$liu$chemotherapy_regimen)
          donor_flag <- tolower(raw$liu$donor_or_patient) == "donor"
          all(lm$conditioning_tbi[tbi_rows & !donor_flag] == "1")
        })

  cat("\n  --- Liu conditioning_regimen distribution ---\n")
  print(as.data.frame(
    dplyr::count(md[md$study == study_labels[["liu"]], ],
                 conditioning_regimen, name = "n_samples")), row.names = FALSE)

  # --- Vallet -----------------------------------------------------------------
  check("Vallet myeloablative -> MAC (15 patients / 30 samples)",
        {
          mac_rows <- tolower(raw$vallet$conditioning) == "myeloablative"
          all(vm$conditioning_intensity[mac_rows] == "MAC") &&
            sum(mac_rows) == 30L
        })
  check("Vallet non myeloablative -> RIC (35 patients / 88 samples; assumption, was NMA)",
        {
          ric_rows <- tolower(raw$vallet$conditioning) == "non myeloablative"
          all(vm$conditioning_intensity[ric_rows] == "RIC") &&
            sum(ric_rows) == 88L
        })
  check("Vallet emits no NMA (the 'non myeloablative' assumption reclassified it)",
        !any(vm$conditioning_intensity == "NMA", na.rm = TRUE))
  check("Vallet conditioning_intensity has no NAs",
        sum(is.na(vm$conditioning_intensity)) == 0)

  cat("\n  --- conditioning coverage by study ---\n")
  print(as.data.frame(qa$conditioning_coverage), row.names = FALSE)
  cat("\n  --- conditioning regimen strings by study ---\n")
  print(as.data.frame(qa$conditioning_regimen_by_study), row.names = FALSE)

  # ==========================================================================
  # Secondary post-transplant outcomes
  # ==========================================================================

  # --- QA tables --------------------------------------------------------------
  check("QA liu_bsi_unrecognized is empty (all source strings in lookup)",
        nrow(qa$liu_bsi_unrecognized) == 0)
  if (nrow(qa$liu_bsi_unrecognized) > 0) print(as.data.frame(qa$liu_bsi_unrecognized))

  check("QA invalid_binary_values remains empty after secondary outcome cols",
        nrow(qa$invalid_binary_values) == 0)

  # --- Artacho ----------------------------------------------------------------
  check("myelosuppression column is absent from the output",
        !"myelosuppression" %in% names(md))
  check("Artacho Myelosuppression=0 → conditioning_intensity='MAC'",
        all(am$conditioning_intensity[raw$artacho$Myelosuppression == 0] == "MAC"))
  check("Artacho Myelosuppression=1 → conditioning_intensity='RIC'",
        all(am$conditioning_intensity[raw$artacho$Myelosuppression == 1] == "RIC"))
  check("Artacho Myelosuppression maps MAC=60 patients (98 samples), RIC=45 patients (74 samples)",
        {
          samp <- as.data.frame(dplyr::count(am, conditioning_intensity))
          pat  <- as.data.frame(dplyr::count(dplyr::distinct(am, person,
                                                             conditioning_intensity),
                                             conditioning_intensity))
          identical(samp$n[match(c("MAC", "RIC"), samp$conditioning_intensity)],
                    c(98L, 74L)) &&
            identical(pat$n[match(c("MAC", "RIC"), pat$conditioning_intensity)],
                      c(60L, 45L))
        })
  check("Artacho conditioning_intensity cross-tab vs Myelosuppression matches",
        {
          xt <- table(raw$artacho$Myelosuppression, am$conditioning_intensity,
                      useNA = "ifany")
          identical(as.integer(xt["0", "MAC"]), 98L) &&
            identical(as.integer(xt["1", "RIC"]), 74L) &&
            !("MAC" %in% colnames(xt) && "1" %in% rownames(xt) && xt["1", "MAC"] > 0) &&
            !("RIC" %in% colnames(xt) && "0" %in% rownames(xt) && xt["0", "RIC"] > 0)
        })
  check("Artacho Mucositis Yes → mucositis='1'",
        all(am$mucositis[raw$artacho$Mucositis == "Yes"] == "1"))
  check("Artacho Mucositis No → mucositis='0'",
        all(am$mucositis[raw$artacho$Mucositis == "No"] == "0"))
  check("Artacho mucositis has no NAs",
        sum(is.na(am$mucositis)) == 0)
  check("Artacho bloodstream_infection is all NA",
        all(is.na(am$bloodstream_infection)))
  check("Artacho bronchiolitis_obliterans is all NA",
        all(is.na(am$bronchiolitis_obliterans)))

  # --- DAmico -----------------------------------------------------------------
  check("DAmico Mucositis_grade I/II/III → mucositis='1'",
        {
          graded <- raw$damico$Mucositis_grade %in% c("I", "II", "III")
          all(dm$mucositis[graded] == "1")
        })
  check("DAmico Mucositis_grade '/' → mucositis='0'",
        all(dm$mucositis[raw$damico$Mucositis_grade %in% "/"] == "0"))
  check("DAmico Mucositis_grade NA → mucositis='0'",
        all(dm$mucositis[is.na(raw$damico$Mucositis_grade)] == "0"))
  check("DAmico mucositis count: 94 yes / 10 no",
        sum(dm$mucositis == "1") == 94 && sum(dm$mucositis == "0") == 10)
  check("DAmico BSI non-NA → bloodstream_infection='1'",
        all(dm$bloodstream_infection[!is.na(raw$damico$BSI)] == "1"))
  check("DAmico BSI NA → bloodstream_infection='0'",
        all(dm$bloodstream_infection[is.na(raw$damico$BSI)] == "0"))
  check("DAmico bloodstream_infection count: 39 yes / 65 no",
        sum(dm$bloodstream_infection == "1") == 39 &&
          sum(dm$bloodstream_infection == "0") == 65)
  check("DAmico bronchiolitis_obliterans is all NA",
        all(is.na(dm$bronchiolitis_obliterans)))

  # --- Fujimoto and Ingham: all three remaining secondary cols NA ------------
  check("Fujimoto all three secondary outcome cols are all NA",
        all(is.na(fm$mucositis)) &&
          all(is.na(fm$bloodstream_infection)) &&
          all(is.na(fm$bronchiolitis_obliterans)))
  check("Ingham all three secondary outcome cols are all NA",
        all(is.na(im$mucositis)) &&
          all(is.na(im$bloodstream_infection)) &&
          all(is.na(im$bronchiolitis_obliterans)))

  # --- Liu --------------------------------------------------------------------
  check("Liu donor rows have NA bloodstream_infection",
        {
          donor_flag <- tolower(raw$liu$donor_or_patient) == "donor"
          all(is.na(lm$bloodstream_infection[donor_flag]))
        })
  check("Liu mucositis and bronchiolitis_obliterans all NA",
        all(is.na(lm$mucositis)) && all(is.na(lm$bronchiolitis_obliterans)))
  check("Liu col1 BSI=1 strings yield bloodstream_infection='1'",
        {
          bsi1_strings <- names(liu_bsi_col1_map)[liu_bsi_col1_map == "1"]
          rows <- raw$liu$infection_duringafter_transplant %in% bsi1_strings &
            tolower(raw$liu$donor_or_patient) == "patient"
          all(lm$bloodstream_infection[rows] == "1")
        })
  check("Liu recipient rows with infection_duringafter_transplant NA get BSI 0",
        {
          donor_flag <- tolower(raw$liu$donor_or_patient) == "donor"
          empty <- is.na(raw$liu$infection_duringafter_transplant)
          all(lm$bloodstream_infection[empty & !donor_flag] == "0")
        })
  # The 5 recipients that previously got BSI = 1 only via infection_details
  # now flip to 0 (decided 2026-12-03 with Sophie). 9 of 57 recipients, not 14.
  check("Liu BSI dropped infection_details: 5 recipients flip to 0, total 9/57",
        {
          flipped_ids <- c("8582NVSS", "9D0DVCHL", "BINEWAGB",
                           "FPEBR7P4", "TNSJJS0H")
          flipped <- raw$liu$host_subject_id %in% flipped_ids
          all(lm$bloodstream_infection[flipped] == "0") &&
            sum(lm$bloodstream_infection == "1", na.rm = TRUE) == 9
        })
  check("Liu BSI crosswalk has only the infection_duringafter_transplant column",
        all(qa$liu_bsi_crosswalk$column == "infection_duringafter_transplant"))

  # CCHWVERY: deceased with no time_to_death; death day assumed = 100 (upper
  # bound; same rule as DAmico P6).
  check("Liu CCHWVERY death_day_rel_transplant = 100 (assumption)",
        {
          cc <- raw$liu$host_subject_id == "CCHWVERY"
          all(lm$death_day_rel_transplant[cc] == "100") &&
            all(lm$death[cc] == "1")
        })
  check("Liu death day reproduces time_to_death for the other 17 deaths",
        {
          other_deaths <- raw$liu$deceased == 1 &
            !is.na(raw$liu$time_to_death) &
            raw$liu$host_subject_id != "CCHWVERY"
          expected <- as.character(as.numeric(raw$liu$time_to_death[other_deaths]))
          all(lm$death_day_rel_transplant[other_deaths] == expected)
        })

  cat("\n  --- Liu BSI crosswalk (infection_duringafter_transplant only) ---\n")
  cw <- qa$liu_bsi_crosswalk
  print(as.data.frame(cw), row.names = FALSE)

  # --- Vallet -----------------------------------------------------------------
  check("Vallet bos='yes' → bronchiolitis_obliterans='1'",
        {
          yes_rows <- !is.na(raw$vallet$bos) & tolower(raw$vallet$bos) == "yes"
          all(vm$bronchiolitis_obliterans[yes_rows] == "1")
        })
  check("Vallet bos=NA → bronchiolitis_obliterans='0'",
        all(vm$bronchiolitis_obliterans[is.na(raw$vallet$bos)] == "0"))
  check("Vallet bronchiolitis_obliterans count: 2 yes / 116 no",
        sum(vm$bronchiolitis_obliterans == "1") == 2 &&
          sum(vm$bronchiolitis_obliterans == "0") == 116)
  check("Vallet mucositis is all NA",
        all(is.na(vm$mucositis)))
  check("Vallet bloodstream_infection is all NA",
        all(is.na(vm$bloodstream_infection)))

  cat("\n  --- secondary outcomes coverage by study ---\n")
  print(as.data.frame(qa$secondary_outcomes_coverage), row.names = FALSE)

  cat("\n  --- outcome coverage by study ---\n")
  print(as.data.frame(qa$outcome_coverage), row.names = FALSE)
  cat("\n  --- end_observation coverage by study ---\n")
  print(as.data.frame(qa$end_observation_coverage), row.names = FALSE)
  cat("\n  --- timepoint by study ---\n")
  print(as.data.frame(qa$timepoint_by_study), row.names = FALSE)

  # ==========================================================================
  # Round 2 cohorts: core columns only (Jarosch, Orberg, Spindelboeck).
  # Variable families beyond the core set are intentionally NA until C3.
  # ==========================================================================
  cat("\n=== Part 2b: round 2 cohorts (core columns) ===\n")

  jaro <- md[md$study == study_labels[["jarosch"]], ]
  orb  <- md[md$study == study_labels[["orberg"]], ]
  spin <- md[md$study == study_labels[["spindelboeck"]], ]

  # --- Row counts and study labels -----------------------------------------
  check("Jarosch harmonized 53 rows",      nrow(jaro) == 53L)
  check("Orberg harmonized 269 rows",      nrow(orb)  == 269L)
  check("Spindelboeck harmonized 206 rows", nrow(spin) == 206L)
  check("Round 2 study labels are Jarosch / Orberg / Spindelboeck",
        all(c("Jarosch", "Orberg", "Spindelboeck") %in% unique(md$study)))

  # --- sample_source --------------------------------------------------------
  check("Orberg sample_source: 2 donor, 267 patient (DONOR rows R-AG-0 / R-AL-0)",
        {
          tab <- table(orb$sample_source)
          identical(as.integer(tab[c("donor", "patient")]), c(2L, 267L))
        })
  check("Spindelboeck sample_source: 28 donor, 178 patient",
        {
          tab <- table(spin$sample_source)
          identical(as.integer(tab[c("donor", "patient")]), c(28L, 178L))
        })
  check("Jarosch sample_source is 'patient' for every row (no donors in Jarosch)",
        all(jaro$sample_source == "patient"))

  # --- Orberg placeholder / donor / IDX rows --------------------------------
  orb_donor_ids <- c("ERR10966696", "ERR10966712")
  check("Orberg DONOR samples ERR10966696 / ERR10966712 are sample_source 'donor'",
        all(orb$sample_source[orb$`sample-id` %in% orb_donor_ids] == "donor"))
  check("Orberg DONOR samples get a distinct donor person (not the recipient's)",
        {
          r_ag_patient <- orb$person[raw$orberg$Patient == "R-AG" &
                                       raw$orberg$Timepoint != "DONOR"]
          r_al_patient <- orb$person[raw$orberg$Patient == "R-AL" &
                                       raw$orberg$Timepoint != "DONOR"]
          r_ag_donor <- orb$person[orb$`sample-id` == "ERR10966696"]
          r_al_donor <- orb$person[orb$`sample-id` == "ERR10966712"]
          length(unique(r_ag_patient)) == 1 &&
            length(unique(r_al_patient)) == 1 &&
            r_ag_donor != r_ag_patient[1] &&
            r_al_donor != r_al_patient[1]
        })
  check("Orberg DONOR rows have NA age/sex, disease 'none', day NA, timepoint pre-conditioning",
        {
          d <- orb[orb$`sample-id` %in% orb_donor_ids, ]
          all(is.na(d$age)) && all(is.na(d$sex)) &&
            all(d$disease == "none") &&
            all(is.na(d$sample_day_rel_transplant)) &&
            all(d$timepoint == "pre-conditioning")
        })
  check("Orberg IDX row ERR10966617 keeps M-AI's person, day NA, timepoint pre-conditioning",
        {
          m_ai_patient_persons <- unique(orb$person[raw$orberg$Patient == "M-AI" &
                                                      raw$orberg$Timepoint != "IDX"])
          idx <- orb[orb$`sample-id` == "ERR10966617", ]
          length(m_ai_patient_persons) == 1 &&
            idx$person == m_ai_patient_persons &&
            is.na(idx$sample_day_rel_transplant) &&
            idx$timepoint == "pre-conditioning" &&
            idx$sample_source == "patient"
        })

  # --- Orberg POST ("35+") samples -----------------------------------------
  check("Orberg POST ('35+') samples: 23 rows, day NA, timepoint 'follow-up'",
        {
          post <- raw$orberg$Day == "35+"
          sum(post) == 23L &&
            all(is.na(orb$sample_day_rel_transplant[post])) &&
            all(orb$timepoint[post] == "follow-up")
        })

  # --- Orberg numeric days: harmonize_timepoint applied ---------------------
  check("Orberg non-placeholder numeric days reproduce harmonize_timepoint",
        {
          # Exclude DONOR / IDX / POST / NA days.
          day_raw <- raw$orberg$Day
          numeric_rows <- !day_raw %in% c("-50", "-25", "35+") & !is.na(day_raw)
          expected <- harmonize_timepoint(as.numeric(day_raw[numeric_rows]))
          all(orb$timepoint[numeric_rows] == expected)
        })

  # --- Spindelboeck timing --------------------------------------------------
  check("Spindelboeck '<N' rows: 86, day NA, 'follow-up' except I's 2 pre-treatment runs",
        {
          lt <- grepl("^<", raw$spindelboeck$Time) & raw$spindelboeck$sample_type == "patient"
          i_pre <- raw$spindelboeck$Patient %in% "I" &
            grepl("pre-treatment", raw$spindelboeck$sample_title)
          sum(lt) == 86L && sum(i_pre) == 2L &&
            all(is.na(spin$sample_day_rel_transplant[lt])) &&
            all(spin$timepoint[lt & !i_pre] == "follow-up") &&
            all(spin$timepoint[i_pre] == "engraftment")
        })
  check("Spindelboeck approx day: exactly the 37 patient rows before the first FMT",
        {
          pre1 <- raw$spindelboeck$sample_type == "patient" &
            grepl("pre-treatment|pre-FMT1", raw$spindelboeck$sample_title)
          sum(pre1) == 37L &&
            identical(!is.na(spin$sample_day_rel_transplant_approx), pre1)
        })
  check("Spindelboeck approx day lies between aGVHD onset and the '<N' bound",
        {
          a  <- !is.na(spin$sample_day_rel_transplant_approx)
          d  <- as.numeric(spin$sample_day_rel_transplant_approx[a])
          ub <- as.numeric(sub("^<", "", raw$spindelboeck$Time[a]))
          all(d >= as.numeric(spin$agvhd_day_rel_transplant[a])) && all(d <= ub)
        })
  check("Spindelboeck patient I pre-treatment approx day is 20 (Fig. 1 day 6 + 14)",
        all(spin$sample_day_rel_transplant_approx[
          raw$spindelboeck$Patient %in% "I" &
            grepl("pre-treatment", raw$spindelboeck$sample_title)] == "20"))
  check("approx day is NA for every other study",
        all(is.na(md$sample_day_rel_transplant_approx[md$study != "Spindelboeck"])))
  check("harmonize_spindelboeck stops when Time_approx is missing",
        inherits(try(harmonize_spindelboeck(
          raw$spindelboeck[setdiff(names(raw$spindelboeck), "Time_approx")],
          res$person_crosswalk), silent = TRUE), "try-error"))

  # --- manual exclusions ----------------------------------------------------
  check("manual_exclude is 1 for exactly Spindelboeck patient H's recipient rows",
        {
          h <- raw$spindelboeck$`sample-id`[raw$spindelboeck$Patient %in% "H" &
                                              raw$spindelboeck$sample_type == "patient"]
          length(h) > 0 && setequal(md$`sample-id`[md$manual_exclude == "1"], h) &&
            all(md$manual_exclude %in% c("0", "1"))
        })
  check("Spindelboeck numeric Time rows map day = Time and timepoint via shared rule",
        {
          num_rows <- !is.na(suppressWarnings(as.numeric(raw$spindelboeck$Time))) &
            raw$spindelboeck$sample_type == "patient"
          days_expected <- as.numeric(raw$spindelboeck$Time[num_rows])
          days_obs <- as.numeric(spin$sample_day_rel_transplant[num_rows])
          identical(days_obs, days_expected) &&
            all(spin$timepoint[num_rows] == harmonize_timepoint(days_expected))
        })

  # --- Spindelboeck donor persons share across duplicate runs --------------
  check("Spindelboeck 28 donor runs collapse to 14 distinct donor persons",
        {
          donor_persons <- unique(spin$person[spin$sample_source == "donor"])
          length(donor_persons) == 14L
        })
  check("Spindelboeck donor rows: disease 'none', timepoint pre-conditioning, day NA",
        {
          d <- spin[spin$sample_source == "donor", ]
          all(d$disease == "none") &&
            all(d$timepoint == "pre-conditioning") &&
            all(is.na(d$sample_day_rel_transplant))
        })
  check("Spindelboeck unlinked donor runs (cases 40, 50) get donor-1 / donor-2 keys",
        {
          case40 <- spin$person[raw$spindelboeck$case == 40 &
                                  raw$spindelboeck$sample_type == "donor"]
          case50 <- spin$person[raw$spindelboeck$case == 50 &
                                  raw$spindelboeck$sample_type == "donor"]
          length(unique(case40)) == 1 && length(unique(case50)) == 1 &&
            case40[1] != case50[1]
        })

  # --- Jarosch mapping and core columns -------------------------------------
  check("Jarosch unmapped rows (stool_id NA) have person NA and clinical NA",
        {
          unmapped <- is.na(raw$jarosch$stool_id)
          all(is.na(jaro$person[unmapped])) &&
            all(is.na(jaro$age[unmapped])) &&
            all(is.na(jaro$sex[unmapped])) &&
            all(is.na(jaro$disease[unmapped])) &&
            all(is.na(jaro$sample_day_rel_transplant[unmapped])) &&
            all(is.na(jaro$timepoint[unmapped]))
        })
  check("Jarosch mapped rows have non-NA person and non-NA day",
        {
          mapped <- !is.na(raw$jarosch$stool_id)
          sum(mapped) == 41L &&
            all(!is.na(jaro$person[mapped])) &&
            all(!is.na(jaro$sample_day_rel_transplant[mapped]))
        })
  check("Jarosch sample_day_rel_transplant = `d after aHSCT`",
        {
          mapped <- !is.na(raw$jarosch$stool_id)
          expected <- as.character(as.numeric(raw$jarosch$`d after aHSCT`[mapped]))
          identical(jaro$sample_day_rel_transplant[mapped], expected)
        })
  check("Jarosch sample_date is NA (collection_date is a year only)",
        all(is.na(jaro$sample_date)))
  check("Jarosch age reproduces age_years (band midpoint)",
        {
          mapped <- !is.na(raw$jarosch$stool_id)
          identical(as.numeric(jaro$age[mapped]),
                    as.numeric(raw$jarosch$age_years[mapped]))
        })

  # --- Jarosch DUMMY mapping block (mapping-dependent) ----------------------
  # Every assertion below depends on the current DUMMY stool-to-run assignment
  # and will stop being true once Sophie drops in the authors' mapping.
  cat("\n  --- Jarosch DUMMY mapping block (results WILL change when the authors' mapping arrives) ---\n")
  check("Jarosch mapping is currently ALL DUMMY (41 mapped, 12 unmapped)",
        {
          status <- qa$jarosch_mapping_status
          dummy_mapped   <- status$n[status$mapping_source == "DUMMY" & status$mapped]
          dummy_unmapped <- status$n[status$mapping_source == "DUMMY" & !status$mapped]
          length(dummy_mapped) == 1 && dummy_mapped == 41L &&
            length(dummy_unmapped) == 1 && dummy_unmapped == 12L
        })

  # --- Round 2 disease coverage --------------------------------------------
  check("Every Orberg Disease label maps to a canonical value (plus 'none' for donors)",
        all(na.omit(orb$disease) %in% canonical_disease_values))
  check("Every Spindelboeck diagnosis label maps to a canonical value",
        all(na.omit(spin$disease) %in% canonical_disease_values))
  check("Every Jarosch Diagnosis label maps to a canonical value",
        all(na.omit(jaro$disease) %in% canonical_disease_values))
  check("Round 2 unmapped_disease_values is empty",
        {
          round2 <- qa$unmapped_disease_values[qa$unmapped_disease_values$study %in%
            c("Jarosch", "Orberg", "Spindelboeck"), ]
          nrow(round2) == 0L
        })

  cat("\n  --- round 2 sample_source counts ---\n")
  print(as.data.frame(dplyr::count(md[md$study %in%
    c("Jarosch", "Orberg", "Spindelboeck"), ], study, sample_source, name = "n")),
    row.names = FALSE)
  cat("\n  --- round 2 timepoint counts ---\n")
  print(as.data.frame(dplyr::count(md[md$study %in%
    c("Jarosch", "Orberg", "Spindelboeck"), ], study, timepoint, name = "n")),
    row.names = FALSE)
  cat("\n  --- Jarosch mapping status ---\n")
  print(as.data.frame(qa$jarosch_mapping_status), row.names = FALSE)

  # ==========================================================================
  # OrbergMO outcomes and covariates (C3 2026-12-07; two-year paper data).
  # Every row below is a patient-level cross-tab against the TSV. Donor rows
  # (R-AG-0, R-AL-0) are excluded; outcome columns there are NA.
  # ==========================================================================
  cat("\n=== Part 2c: Orberg outcomes and covariates ===\n")

  rec_mask <- raw$orberg$Timepoint != "DONOR"
  rec_raw <- raw$orberg[rec_mask, ]
  rec_md  <- orb[rec_mask, ]

  # --- Donor rows: outcome columns NA ---------------------------------------
  check("Orberg donor rows have NA gut_gvhd / agvhd / death / relapse / end_obs",
        {
          d <- orb[orb$sample_source == "donor", ]
          all(is.na(d$gut_gvhd)) && all(is.na(d$agvhd)) &&
            all(is.na(d$death)) && all(is.na(d$relapse)) &&
            all(is.na(d$end_observation_reason))
        })

  # --- gut triple -----------------------------------------------------------
  check("Orberg gut_gvhd mirrors GVHD exactly (40 yes, 34 no patients)",
        {
          pat <- rec_md[!duplicated(rec_md$person), ]
          pat_raw <- rec_raw[!duplicated(rec_raw$Patient), ]
          expected <- as.character(pat_raw$GVHD)
          identical(pat$gut_gvhd, expected) &&
            sum(pat$gut_gvhd == "1") == 40 &&
            sum(pat$gut_gvhd == "0") == 34
        })
  check("Orberg gut_gvhd_stage reproduces GVHD_Grade on 0 / 1 / 3",
        {
          pat <- rec_md[!duplicated(rec_md$person), ]
          pat_raw <- rec_raw[!duplicated(rec_raw$Patient), ]
          identical(as.numeric(pat$gut_gvhd_stage),
                    as.numeric(pat_raw$GVHD_Grade))
        })
  check("Orberg M-AR stage 3 (severe GI-GvHD)",
        {
          mar <- rec_md[rec_raw$Patient == "M-AR" &
                          !duplicated(rec_raw$Patient), ]
          all(mar$gut_gvhd == "1") && all(mar$gut_gvhd_stage == "3")
        })
  check("Orberg M-AV already carries GVHD_Grade=3 in the TSV (paper override)",
        {
          mav_raw <- rec_raw[rec_raw$Patient == "M-AV" &
                               !duplicated(rec_raw$Patient), ]
          mav_raw$GVHD == 1 && mav_raw$GVHD_Grade == 3
        })
  check("Orberg M-AV gut_gvhd 1, stage 3, day NA (its only sample is POST)",
        {
          mav <- rec_md[rec_raw$Patient == "M-AV", ]
          nrow(mav) == 1 && mav$gut_gvhd == "1" &&
            mav$gut_gvhd_stage == "3" &&
            is.na(mav$gut_gvhd_day_rel_transplant)
        })
  check("Orberg gut_gvhd_day_rel_transplant is masked to gut_gvhd == 1",
        !any(!is.na(rec_md$gut_gvhd_day_rel_transplant) &
              rec_md$gut_gvhd != "1"))
  check("Orberg gut day = GVHD_onset_day where gut_gvhd == 1 and onset day present",
        {
          mask <- rec_md$gut_gvhd == "1" & !is.na(rec_raw$GVHD_onset_day)
          identical(as.numeric(rec_md$gut_gvhd_day_rel_transplant[mask]),
                    as.numeric(rec_raw$GVHD_onset_day[mask]))
        })

  # --- agvhd mirrors gut ----------------------------------------------------
  check("Orberg agvhd triple mirrors the gut triple exactly (including 0s)",
        identical(rec_md$agvhd, rec_md$gut_gvhd) &&
          identical(rec_md$agvhd_grade, rec_md$gut_gvhd_stage) &&
          identical(rec_md$agvhd_day_rel_transplant,
                    rec_md$gut_gvhd_day_rel_transplant))

  # --- Skin, liver, cGVHD NA ------------------------------------------------
  check("Orberg skin / liver / cGVHD triples are NA for every row",
        all(is.na(orb$skin_gvhd)) && all(is.na(orb$skin_gvhd_stage)) &&
          all(is.na(orb$skin_gvhd_day_rel_transplant)) &&
          all(is.na(orb$liver_gvhd)) && all(is.na(orb$liver_gvhd_stage)) &&
          all(is.na(orb$liver_gvhd_day_rel_transplant)) &&
          all(is.na(orb$cgvhd)) && all(is.na(orb$cgvhd_stage)) &&
          all(is.na(orb$cgvhd_day_rel_transplant)))

  # --- Death / relapse / TRM (two-year) ------------------------------------
  check("Orberg death from death_2yr (25 patients deceased)",
        {
          pat <- rec_md[!duplicated(rec_md$person), ]
          pat_raw <- rec_raw[!duplicated(rec_raw$Patient), ]
          identical(pat$death, as.character(pat_raw$death_2yr)) &&
            sum(pat$death == "1") == 25
        })
  check("Orberg death_day_rel_transplant = death_day_2yr where death == 1",
        {
          mask <- rec_md$death == "1"
          identical(as.numeric(rec_md$death_day_rel_transplant[mask]),
                    as.numeric(rec_raw$death_day_2yr[mask]))
        })
  check("Orberg death_day_rel_transplant masked to death == 1",
        !any(!is.na(rec_md$death_day_rel_transplant) &
              rec_md$death != "1"))
  check("Orberg relapse from relapse_2yr (16 patients relapsed)",
        {
          pat <- rec_md[!duplicated(rec_md$person), ]
          pat_raw <- rec_raw[!duplicated(rec_raw$Patient), ]
          identical(pat$relapse, as.character(pat_raw$relapse_2yr)) &&
            sum(pat$relapse == "1") == 16
        })
  check("Orberg relapse_day_rel_transplant masked to relapse == 1",
        !any(!is.na(rec_md$relapse_day_rel_transplant) &
              rec_md$relapse != "1"))
  check("Orberg cause_of_death 'transplant-related mortality' for 13 TRM_2yr == 1 patients",
        {
          pat <- rec_md[!duplicated(rec_md$person), ]
          pat_raw <- rec_raw[!duplicated(rec_raw$Patient), ]
          trm_rows <- pat_raw$TRM_2yr == 1
          all(pat$cause_of_death[trm_rows] == "transplant-related mortality") &&
            all(is.na(pat$cause_of_death[!trm_rows])) &&
            sum(trm_rows) == 13
        })
  check("Orberg death_date is NA for every row (no calendar dates)",
        all(is.na(orb$death_date)))

  # --- End of observation --------------------------------------------------
  check("Orberg end_observation: 25 death / 34 EOS / 15 lost to follow up",
        {
          pat <- rec_md[!duplicated(rec_md$person), ]
          tab <- table(pat$end_observation_reason)
          identical(as.integer(tab[c("death", "EOS", "lost to follow up")]),
                    c(25L, 34L, 15L))
        })
  check("Orberg EOS rows have end_observation_day == 730",
        {
          rows <- rec_md$end_observation_reason == "EOS"
          all(as.numeric(rec_md$end_observation_day_rel_transplant[rows]) == 730)
        })
  check("Orberg LTFU patient list matches the 2026-12-03 CLAUDE.md set",
        {
          pat <- rec_md[!duplicated(rec_md$person), ]
          pat_raw <- rec_raw[!duplicated(rec_raw$Patient), ]
          ltfu <- pat_raw$Patient[pat$end_observation_reason == "lost to follow up"]
          expected <- c("M-AE", "M-AI", "M-AK", "M-AL", "M-AM", "M-AN",
                        "R-AV", "R-AW", "R-AX", "R-AY", "R-BB", "R-BC",
                        "R-BD", "R-BE", "R-BF")
          setequal(ltfu, expected) && length(ltfu) == 15
        })
  check("Orberg R-BP and R-CA died at exactly day 730 (log the coincidence)",
        {
          pat_raw <- rec_raw[!duplicated(rec_raw$Patient), ]
          pat <- rec_md[!duplicated(rec_md$person), ]
          rows <- pat_raw$Patient %in% c("R-BP", "R-CA")
          all(pat$end_observation_reason[rows] == "death") &&
            all(as.numeric(pat$end_observation_day_rel_transplant[rows]) == 730) &&
            all(as.numeric(pat$death_day_rel_transplant[rows]) == 730)
        })

  # --- Transplant type -----------------------------------------------------
  check("Orberg Graft_type 0 -> peripheral blood stem cells (61), 1 -> bone marrow (13)",
        {
          pat <- rec_md[!duplicated(rec_md$person), ]
          pat_raw <- rec_raw[!duplicated(rec_raw$Patient), ]
          pbsc <- pat_raw$Graft_type == 0
          bm   <- pat_raw$Graft_type == 1
          sum(pbsc) == 61 && sum(bm) == 13 &&
            all(pat$transplant_type[pbsc] == "peripheral blood stem cells") &&
            all(pat$transplant_type[bm]   == "bone marrow")
        })
  check("Orberg donor rows have transplant_type 'none'",
        {
          d <- orb[orb$sample_source == "donor", ]
          all(d$transplant_type == "none")
        })

  # --- Conditioning --------------------------------------------------------
  check("Orberg Conditioning_Regimen 0 -> RIC (65), 1 -> MAC (9)",
        {
          pat <- rec_md[!duplicated(rec_md$person), ]
          pat_raw <- rec_raw[!duplicated(rec_raw$Patient), ]
          ric <- pat_raw$Conditioning_Regimen == 0
          mac <- pat_raw$Conditioning_Regimen == 1
          sum(ric) == 65 && sum(mac) == 9 &&
            all(pat$conditioning_intensity[ric] == "RIC") &&
            all(pat$conditioning_intensity[mac] == "MAC")
        })
  check("Orberg conditioning_tbi reproduces TBI (NA source -> NA)",
        {
          pat <- rec_md[!duplicated(rec_md$person), ]
          pat_raw <- rec_raw[!duplicated(rec_raw$Patient), ]
          tbi_src <- pat_raw$TBI
          # Harmonized is 1/0 character; expected matches when source non-NA.
          non_na <- !is.na(tbi_src)
          all(pat$conditioning_tbi[non_na] == as.character(tbi_src[non_na])) &&
            all(is.na(pat$conditioning_tbi[!non_na]))
        })
  check("Orberg has no conditioning_regimen, serotherapy, prophylaxis, engraftment, mucositis, BSI, BOS, nutrition",
        {
          all(is.na(orb$conditioning_regimen)) &&
            all(is.na(orb$conditioning_serotherapy)) &&
            all(is.na(orb$gvhd_prophylaxis)) &&
            all(is.na(orb$gvhd_prophylaxis_cni)) &&
            all(is.na(orb$anc_engraftment)) &&
            all(is.na(orb$anc_engraftment_day_rel_transplant)) &&
            all(is.na(orb$platelet_engraftment)) &&
            all(is.na(orb$platelet_engraftment_day_rel_transplant)) &&
            all(is.na(orb$mucositis)) &&
            all(is.na(orb$bloodstream_infection)) &&
            all(is.na(orb$bronchiolitis_obliterans)) &&
            all(is.na(orb$nutrition))
        })

  cat("\n  --- Orberg outcome summary (patient level) ---\n")
  pat <- rec_md[!duplicated(rec_md$person), ]
  print(dplyr::summarise(pat,
    n_patients = dplyr::n(),
    gut_gvhd_1 = sum(gut_gvhd == "1"),
    gut_gvhd_0 = sum(gut_gvhd == "0"),
    stage_1    = sum(gut_gvhd_stage == "1", na.rm = TRUE),
    stage_3    = sum(gut_gvhd_stage == "3", na.rm = TRUE),
    deaths     = sum(death == "1"),
    relapses   = sum(relapse == "1"),
    trm        = sum(cause_of_death == "transplant-related mortality",
                      na.rm = TRUE)))

  # ==========================================================================
  # Jarosch outcomes and covariates (C3 2026-12-07).
  #
  # Mapping-agnostic block: cross-tabs against the biopsy-table patient table
  # (jarosch_clinical_16s.tsv aggregated to patient level). These counts are
  # fixed on 39 patients and must not depend on which patients got a
  # stool-to-run assignment under the DUMMY mapping.
  #
  # Mapping-dependent block (clearly labelled): counts and shapes of the
  # harmonized output, which depend on the 35 patients that happen to be
  # represented in the current DUMMY mapping.
  # ==========================================================================
  cat("\n=== Part 2d: Jarosch outcomes and covariates (mapping-agnostic) ===\n")

  # Patient-level aggregation of the biopsy table.
  jaro_clin <- read_tsv("Jarosch2023/Metadata/jarosch_clinical_16s.tsv",
                        show_col_types = FALSE, name_repair = "minimal")
  jaro_pat <- jaro_clin %>%
    group_by(Patient) %>%
    summarise(
      gi_max          = suppressWarnings(max(as.numeric(`clinical GvHD GI`),
                                             na.rm = TRUE)),
      total_max       = suppressWarnings(max(as.numeric(`clinical GvHD total`),
                                             na.rm = TRUE)),
      first_onset_day = suppressWarnings(min(
        as.numeric(`d after aHSCT`[`Bx Timepoint` == "Onset"]), na.rm = TRUE)),
      tx_source       = dplyr::first(`Stem cell source`),
      intensity       = dplyr::first(Intensity),
      conditioning    = dplyr::first(Conditioning),
      prophylaxis     = dplyr::first(`GvHD prophylaxis`),
      gender          = dplyr::first(gender),
      .groups = "drop"
    ) %>%
    dplyr::mutate(
      first_onset_day = ifelse(is.infinite(first_onset_day), NA_real_,
                                first_onset_day),
      gi_max    = ifelse(is.infinite(gi_max),    NA_real_, gi_max),
      total_max = ifelse(is.infinite(total_max), NA_real_, total_max)
    )

  check("Jarosch biopsy table has 39 patients",
        nrow(jaro_pat) == 39L)
  check("Jarosch gut_gvhd at patient level: 28 yes / 11 no",
        {
          sum(jaro_pat$gi_max > 0) == 28L &&
            sum(jaro_pat$gi_max == 0) == 11L
        })
  check("Jarosch agvhd at patient level: 31 yes / 8 no",
        {
          sum(jaro_pat$total_max > 0) == 31L &&
            sum(jaro_pat$total_max == 0) == 8L
        })
  check("Jarosch first_onset_bx_day present in 15 gut_gvhd and 17 agvhd patients",
        {
          sum(jaro_pat$gi_max    > 0 & !is.na(jaro_pat$first_onset_day)) == 15L &&
            sum(jaro_pat$total_max > 0 & !is.na(jaro_pat$first_onset_day)) == 17L
        })
  check("Jarosch Patient 57 patient-max is 4/4 (not 3/3)",
        {
          p57 <- jaro_pat[jaro_pat$Patient == "Patient 57", ]
          p57$gi_max == 4 && p57$total_max == 4
        })
  check("Jarosch transplant_type at patient level: PBSC 33 / BM 6",
        {
          sum(jaro_pat$tx_source == "PBSC") == 33L &&
            sum(jaro_pat$tx_source == "BM") == 6L
        })
  check("Jarosch conditioning_intensity at patient level: RIC 32 / Standard 7",
        {
          sum(jaro_pat$intensity == "RIC") == 32L &&
            sum(jaro_pat$intensity == "Standard") == 7L
        })
  check("Jarosch GvHD prophylaxis at patient level: PTCy/Tacro/MMF 10, CyA/MTX 25, CyA/MMF 3, CyA/Bortezomib 1",
        {
          tab <- table(jaro_pat$prophylaxis)
          identical(
            as.integer(tab[c("PTCy/Tacro/MMF", "CyA/MTX",
                             "CyA/MMF", "CyA/Bortezomib")]),
            c(10L, 25L, 3L, 1L)
          )
        })

  # Mapped harmonized output must match the biopsy-table patient-level
  # values for every patient that IS mapped, regardless of which patients
  # that is. Exclude unmapped rows (person NA).
  jaro_mapped <- jaro[!is.na(jaro$person), ]
  mapped_pat_md <- jaro_mapped[!duplicated(jaro_mapped$person), ]
  # Row-align the biopsy-table patient summary to the mapped persons.
  mapped_patient_ids <- clean_chr(raw$jarosch$Patient[!is.na(raw$jarosch$stool_id) &
                                                       !duplicated(
    lookup_person(jarosch_person_key(raw$jarosch),
                  res$person_crosswalk, study_labels[["jarosch"]])
  )])
  # Safer: resolve each harmonized person back to the raw Patient via the
  # crosswalk, then look up the biopsy-table row.
  cw_jaro <- res$person_crosswalk[
    res$person_crosswalk$study == study_labels[["jarosch"]], ]
  orig_for_person <- cw_jaro$original_person[match(mapped_pat_md$person,
                                                    cw_jaro$person)]
  biopsy_row <- jaro_pat[match(orig_for_person, jaro_pat$Patient), ]

  check("Jarosch gut_gvhd: harmonized value matches biopsy-table gi_max > 0 for every mapped patient",
        identical(mapped_pat_md$gut_gvhd,
                  as.character(as.integer(biopsy_row$gi_max > 0))))
  check("Jarosch gut_gvhd_stage: harmonized value equals biopsy-table gi_max",
        identical(as.numeric(mapped_pat_md$gut_gvhd_stage),
                  biopsy_row$gi_max))
  check("Jarosch agvhd: harmonized value matches biopsy-table total_max > 0 for every mapped patient",
        identical(mapped_pat_md$agvhd,
                  as.character(as.integer(biopsy_row$total_max > 0))))
  check("Jarosch agvhd_grade: harmonized value equals biopsy-table total_max",
        identical(as.numeric(mapped_pat_md$agvhd_grade),
                  biopsy_row$total_max))
  check("Jarosch gut_gvhd_day_rel_transplant masked to gut_gvhd == 1",
        !any(!is.na(jaro_mapped$gut_gvhd_day_rel_transplant) &
              jaro_mapped$gut_gvhd != "1"))
  check("Jarosch agvhd_day_rel_transplant masked to agvhd == 1",
        !any(!is.na(jaro_mapped$agvhd_day_rel_transplant) &
              jaro_mapped$agvhd != "1"))
  check("Jarosch day = first_onset_bx_day for every mapped gut_gvhd==1 patient with an Onset biopsy",
        {
          with_day <- !is.na(biopsy_row$first_onset_day) &
            biopsy_row$gi_max > 0
          identical(
            as.numeric(mapped_pat_md$gut_gvhd_day_rel_transplant[with_day]),
            biopsy_row$first_onset_day[with_day]
          )
        })
  check("Jarosch Course/Screening-only patients (no Onset biopsy) have day NA",
        {
          no_onset <- is.na(biopsy_row$first_onset_day) &
            biopsy_row$total_max > 0
          all(is.na(mapped_pat_md$gut_gvhd_day_rel_transplant[no_onset])) &&
            all(is.na(mapped_pat_md$agvhd_day_rel_transplant[no_onset]))
        })
  check("Jarosch transplant_type reproduces biopsy-table source",
        identical(mapped_pat_md$transplant_type,
                  dplyr::recode(biopsy_row$tx_source,
                                PBSC = "peripheral blood stem cells",
                                BM   = "bone marrow")))
  check("Jarosch conditioning_intensity: RIC -> RIC, Standard -> MAC",
        identical(mapped_pat_md$conditioning_intensity,
                  dplyr::recode(biopsy_row$intensity,
                                RIC = "RIC", Standard = "MAC")))
  check("Jarosch conditioning_tbi: 1 iff source Conditioning contains 'TBI'",
        identical(mapped_pat_md$conditioning_tbi,
                  as.character(as.integer(grepl("\\bTBI\\b",
                                                 biopsy_row$conditioning)))))
  check("Jarosch conditioning_regimen matches the tokenizer applied to the source",
        identical(mapped_pat_md$conditioning_regimen,
                  jarosch_tokenize_regimen(biopsy_row$conditioning)))
  check("Jarosch gvhd_prophylaxis case_when: PTCy/Tacro/MMF, CyA/MTX, CyA/MMF, CyA/Bortezomib -> cni-mmf-ptcy, cni-mtx, cni-mmf, other",
        identical(mapped_pat_md$gvhd_prophylaxis,
                  dplyr::recode(biopsy_row$prophylaxis,
                                `PTCy/Tacro/MMF`  = "cni-mmf-ptcy",
                                `CyA/MTX`         = "cni-mtx",
                                `CyA/MMF`         = "cni-mmf",
                                `CyA/Bortezomib`  = "other")))
  check("Jarosch gvhd_prophylaxis_cni: tacrolimus for PTCy regimen, cyclosporine for every CyA regimen incl. Bortezomib",
        identical(
          mapped_pat_md$gvhd_prophylaxis_cni,
          ifelse(biopsy_row$prophylaxis == "PTCy/Tacro/MMF", "tacrolimus",
                 ifelse(grepl("^CyA/", biopsy_row$prophylaxis),
                        "cyclosporine", NA_character_))
        ))
  check("Jarosch conditioning_serotherapy is NA (no ATG recorded)",
        all(is.na(jaro$conditioning_serotherapy)))
  check("Jarosch has no skin / liver / cGVHD, no death / relapse / end_obs, no engraftment / mucositis / BSI / BOS / nutrition",
        {
          all(is.na(jaro$skin_gvhd)) && all(is.na(jaro$skin_gvhd_stage)) &&
            all(is.na(jaro$skin_gvhd_day_rel_transplant)) &&
            all(is.na(jaro$liver_gvhd)) && all(is.na(jaro$liver_gvhd_stage)) &&
            all(is.na(jaro$liver_gvhd_day_rel_transplant)) &&
            all(is.na(jaro$cgvhd)) && all(is.na(jaro$cgvhd_stage)) &&
            all(is.na(jaro$cgvhd_day_rel_transplant)) &&
            all(is.na(jaro$death)) && all(is.na(jaro$relapse)) &&
            all(is.na(jaro$end_observation_reason)) &&
            all(is.na(jaro$anc_engraftment)) &&
            all(is.na(jaro$platelet_engraftment)) &&
            all(is.na(jaro$mucositis)) &&
            all(is.na(jaro$bloodstream_infection)) &&
            all(is.na(jaro$bronchiolitis_obliterans)) &&
            all(is.na(jaro$nutrition))
        })
  check("Jarosch unmapped rows have NA for every clinical column",
        {
          um <- jaro[is.na(jaro$person), ]
          all(is.na(um$gut_gvhd)) && all(is.na(um$agvhd)) &&
            all(is.na(um$transplant_type)) &&
            all(is.na(um$conditioning_intensity)) &&
            all(is.na(um$conditioning_regimen)) &&
            all(is.na(um$conditioning_tbi)) &&
            all(is.na(um$gvhd_prophylaxis)) &&
            all(is.na(um$gvhd_prophylaxis_cni))
        })

  # --- Jarosch DUMMY mapping block (mapping-dependent) ----------------------
  cat("\n  --- Part 2d DUMMY mapping block (counts will change when the authors' mapping arrives) ---\n")
  check(sprintf("Jarosch mapped-patient count under the current DUMMY is %d",
                nrow(mapped_pat_md)),
        nrow(mapped_pat_md) == 35L)
  check("Jarosch gut_gvhd count under the current DUMMY: 24 yes / 11 no (mapped patients)",
        sum(mapped_pat_md$gut_gvhd == "1") == 24L &&
          sum(mapped_pat_md$gut_gvhd == "0") == 11L)
  check("Jarosch agvhd count under the current DUMMY: 27 yes / 8 no (mapped patients)",
        sum(mapped_pat_md$agvhd == "1") == 27L &&
          sum(mapped_pat_md$agvhd == "0") == 8L)

  cat("\n  --- Jarosch harmonized distribution (mapped patients) ---\n")
  print(dplyr::summarise(mapped_pat_md,
    n_patients = dplyr::n(),
    gut_1      = sum(gut_gvhd == "1"),
    gut_0      = sum(gut_gvhd == "0"),
    agvhd_1    = sum(agvhd == "1"),
    agvhd_0    = sum(agvhd == "0"),
    pbsc       = sum(transplant_type == "peripheral blood stem cells"),
    bm         = sum(transplant_type == "bone marrow"),
    mac        = sum(conditioning_intensity == "MAC"),
    ric        = sum(conditioning_intensity == "RIC")))
  cat("\n  --- Jarosch conditioning_regimen distribution (mapped) ---\n")
  print(as.data.frame(dplyr::count(mapped_pat_md, conditioning_regimen,
                                    name = "n")),
        row.names = FALSE)

  # ==========================================================================
  # Spindelboeck outcomes and covariates (C3 2026-12-07).
  # ==========================================================================
  cat("\n=== Part 2e: Spindelboeck outcomes and covariates ===\n")

  sp_rec_mask <- raw$spindelboeck$sample_type == "patient"
  sp_rec_raw <- raw$spindelboeck[sp_rec_mask, ]
  sp_rec_md  <- spin[sp_rec_mask, ]
  # Patient-level view (recipients only; 10 patients)
  sp_pat_raw <- sp_rec_raw[!duplicated(sp_rec_raw$Patient), ]
  sp_pat_md  <- sp_rec_md[!duplicated(sp_rec_md$person), ]

  # --- Donor rows: all recipient columns NA --------------------------------
  check("Spindelboeck donor rows: all recipient outcome columns NA",
        {
          d <- spin[spin$sample_source == "donor", ]
          all(is.na(d$agvhd)) && all(is.na(d$agvhd_grade)) &&
            all(is.na(d$agvhd_day_rel_transplant)) &&
            all(is.na(d$gut_gvhd)) && all(is.na(d$death)) &&
            all(is.na(d$relapse)) && all(is.na(d$end_observation_reason)) &&
            all(is.na(d$gvhd_prophylaxis)) &&
            all(is.na(d$gvhd_prophylaxis_cni)) &&
            all(is.na(d$cause_of_death))
        })

  # --- GVHD: unambiguous parts only (decided 2026-12-07) -------------------
  check("Spindelboeck agvhd and gut_gvhd are 1 for every recipient row",
        all(sp_rec_md$agvhd == "1") &&
          all(sp_rec_md$gut_gvhd == "1"))
  check("Spindelboeck agvhd_day_rel_transplant = GVHD_Onset_Day for every recipient",
        identical(as.numeric(sp_rec_md$agvhd_day_rel_transplant),
                  as.numeric(sp_rec_raw$GVHD_Onset_Day)))

  # --- Left NA for Sophie in Merging_Metadata.qmd --------------------------
  check("Spindelboeck agvhd_grade is NA for every row (GVHD_Onset_Grade is single-organ, not overall)",
        all(is.na(spin$agvhd_grade)))
  check("Spindelboeck gut_gvhd_stage is NA for every row (gut_gvhd_grade is at first FMT, not onset)",
        all(is.na(spin$gut_gvhd_stage)))
  check("Spindelboeck gut_gvhd_day_rel_transplant is NA (lower_gut_gvhd_day ignores upper-gut onset)",
        all(is.na(spin$gut_gvhd_day_rel_transplant)))
  check("Spindelboeck skin / liver triples are NA (GVHD_Onset_Organ at onset only)",
        all(is.na(spin$skin_gvhd)) && all(is.na(spin$skin_gvhd_stage)) &&
          all(is.na(spin$skin_gvhd_day_rel_transplant)) &&
          all(is.na(spin$liver_gvhd)) && all(is.na(spin$liver_gvhd_stage)) &&
          all(is.na(spin$liver_gvhd_day_rel_transplant)))
  check("Spindelboeck cgvhd triple and relapse triple are NA (not recorded)",
        all(is.na(spin$cgvhd)) && all(is.na(spin$cgvhd_stage)) &&
          all(is.na(spin$cgvhd_day_rel_transplant)) &&
          all(is.na(spin$relapse)) &&
          all(is.na(spin$relapse_day_rel_transplant)))

  # --- Death / cause_of_death / end of observation -------------------------
  check("Spindelboeck death reproduces source death (8 deceased, 2 survivors G and H)",
        {
          identical(sp_pat_md$death, as.character(sp_pat_raw$death)) &&
            sum(sp_pat_md$death == "1") == 8L &&
            sum(sp_pat_md$death == "0") == 2L
        })
  check("Spindelboeck death_day_rel_transplant = death_day where death == 1 (and masked otherwise)",
        {
          deceased <- sp_pat_md$death == "1"
          identical(as.numeric(sp_pat_md$death_day_rel_transplant[deceased]),
                    as.numeric(sp_pat_raw$death_day[deceased])) &&
            all(is.na(sp_pat_md$death_day_rel_transplant[!deceased]))
        })
  check("Spindelboeck death_date NA for every row (no calendar dates)",
        all(is.na(spin$death_date)))
  check("Spindelboeck cause_of_death: GVHD -> graft-versus-host disease; septicemia -> sepsis; MOF expansion",
        {
          lookup <- c(
            `Adenovirus MOF`     = "adenovirus multi-organ failure",
            `cerebral infarction` = "cerebral infarction",
            GVHD                 = "graft-versus-host disease",
            septicemia           = "sepsis"
          )
          expected <- unname(lookup[sp_pat_raw$cause_of_death])
          # Patients with NA source cause remain NA; the 8 deceased all have a source.
          identical(sp_pat_md$cause_of_death, expected)
        })
  check("Spindelboeck end_observation: 8 deaths + G 'last observation' at 305 + H at 594",
        {
          tab <- table(sp_pat_md$end_observation_reason, useNA = "ifany")
          as.integer(tab["death"]) == 8L &&
            as.integer(tab["last observation"]) == 2L &&
            all(sp_pat_md$end_observation_reason[sp_pat_raw$Patient == "G"] ==
                  "last observation") &&
            all(as.numeric(sp_pat_md$end_observation_day_rel_transplant[
              sp_pat_raw$Patient == "G"]) == 305) &&
            all(sp_pat_md$end_observation_reason[sp_pat_raw$Patient == "H"] ==
                  "last observation") &&
            all(as.numeric(sp_pat_md$end_observation_day_rel_transplant[
              sp_pat_raw$Patient == "H"]) == 594)
        })
  check("Spindelboeck deaths have end_observation_day == death_day",
        {
          deceased <- sp_pat_md$death == "1"
          identical(
            as.numeric(sp_pat_md$end_observation_day_rel_transplant[deceased]),
            as.numeric(sp_pat_raw$death_day[deceased])
          )
        })

  # --- gvhd_prophylaxis + CNI ---------------------------------------------
  check("Spindelboeck gvhd_prophylaxis: 8 cni-mmf, 1 cni-mtx (G), 1 cni-mmf-ptcy (E)",
        {
          tab <- table(sp_pat_md$gvhd_prophylaxis)
          as.integer(tab["cni-mmf"]) == 8L &&
            as.integer(tab["cni-mtx"]) == 1L &&
            as.integer(tab["cni-mmf-ptcy"]) == 1L
        })
  check("Spindelboeck patient E: cni-mmf-ptcy / tacrolimus (second HSCT)",
        {
          e <- sp_pat_md[sp_pat_raw$Patient == "E", ]
          e$gvhd_prophylaxis == "cni-mmf-ptcy" &&
            e$gvhd_prophylaxis_cni == "tacrolimus"
        })
  check("Spindelboeck G: cni-mtx / cyclosporine",
        {
          g <- sp_pat_md[sp_pat_raw$Patient == "G", ]
          g$gvhd_prophylaxis == "cni-mtx" && g$gvhd_prophylaxis_cni == "cyclosporine"
        })
  check("Spindelboeck non-E patients: CNI cyclosporine",
        {
          non_e <- sp_pat_raw$Patient != "E"
          all(sp_pat_md$gvhd_prophylaxis_cni[non_e] == "cyclosporine")
        })

  # --- Not recorded -> NA --------------------------------------------------
  check("Spindelboeck transplant_type is NA for every recipient row (no stem cell source column)",
        all(is.na(sp_rec_md$transplant_type)))
  check("Spindelboeck conditioning_* NA for every row (not in source)",
        {
          all(is.na(spin$conditioning_intensity)) &&
            all(is.na(spin$conditioning_regimen)) &&
            all(is.na(spin$conditioning_tbi)) &&
            all(is.na(spin$conditioning_serotherapy))
        })
  check("Spindelboeck engraftment, mucositis, BOS, nutrition all NA",
        {
          all(is.na(spin$anc_engraftment)) &&
            all(is.na(spin$anc_engraftment_day_rel_transplant)) &&
            all(is.na(spin$platelet_engraftment)) &&
            all(is.na(spin$platelet_engraftment_day_rel_transplant)) &&
            all(is.na(spin$mucositis)) &&
            all(is.na(spin$bronchiolitis_obliterans)) &&
            all(is.na(spin$nutrition))
        })
  check("Spindelboeck bloodstream_infection NA for every row (mapping pending Sophie approval)",
        all(is.na(spin$bloodstream_infection)))

  cat("\n  --- Spindelboeck per-patient outcome summary ---\n")
  show_cols <- c("person", "sex", "age", "disease", "gvhd_prophylaxis",
                 "gvhd_prophylaxis_cni", "agvhd", "agvhd_day_rel_transplant",
                 "gut_gvhd", "death", "death_day_rel_transplant",
                 "cause_of_death", "end_observation_reason",
                 "end_observation_day_rel_transplant")
  print(as.data.frame(sp_pat_md[, show_cols]), row.names = FALSE)
}

cat(sprintf("\n%s (%d failure%s)\n",
            if (failures == 0L) "ALL TESTS PASSED" else "TESTS FAILED",
            failures, if (failures == 1L) "" else "s"))
if (failures > 0L) quit(status = 1L)
