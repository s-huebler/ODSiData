#!/usr/bin/env Rscript
#
# Merging/Metadata/Harmonization/write_outcomes_dictionary.R
#
# Source of truth for the 16 planned acute-GVHD outcome columns:
#   patient-level "ever":    any_agvhd_ever, any_severe_agvhd_ever,
#                            any_gut_agvhd_ever, severe_gut_agvhd_ever,
#                            any_skin_agvhd_ever, severe_skin_agvhd_ever,
#                            any_liver_agvhd_ever, severe_liver_agvhd_ever
#   sample-level "current":  the same eight with _current.
#
# Terminology
# -----------
# "transplant" and "pre-transplant" always refer to the allogeneic
# hematopoietic stem cell / bone marrow transplant (allo-HSCT); day 0 of
# sample_day_rel_transplant. They never refer to fecal microbiota
# transplantation. In Spindelboeck, FMT samples (pre-FMT1, post-FMTn) are
# post-transplant; the only Spindelboeck samples before day 0 are FMT donor
# stools, which are donor rows.
#
# _current definition (redefined by Sophie 2026-12-16)
# ----------------------------------------------------
# _current means "on or after onset", carried forward from the onset day
# (last observation carried forward). It does NOT mean the GVHD is still
# active. The baseline analysis dataset will drop the _current columns later.
#
# The _current rules are implemented in build_gvhd_outcomes.R. This script
# sources that module so the counts in the workbook and the counts the
# notebook prints agree by construction.
#
# The rules live as tibbles inside this file. The xlsx at
#   Merging/Metadata/Harmonization/outcomes_dictionary.xlsx
# is regenerated from them with writexl::write_xlsx(); nobody edits the xlsx
# by hand. openxlsx is never used (repo rule: it corrupts xlsx for openpyxl
# and emits dangling drawing refs).

suppressPackageStartupMessages({
  library(dplyr)
  library(tibble)
  library(tidyr)
  library(readr)
  library(readxl)
  library(writexl)
  library(stringr)
  library(purrr)
})

REPO <- "/Users/sophiehuebler/Documents/ODSi/ODSiData"
HARMONIZER <- file.path(REPO, "Merging/Metadata/Harmonization/harmonize_gvhd_metadata.R")
BUILDER    <- file.path(REPO, "Merging/Metadata/Harmonization/build_gvhd_outcomes.R")
OUT_XLSX   <- file.path(REPO, "Merging/Metadata/Harmonization/outcomes_dictionary.xlsx")
LOCK       <- file.path(REPO, "Merging/Metadata/Harmonization/~$outcomes_dictionary.xlsx")

if (file.exists(LOCK)) {
  stop("Excel lock file present: ", LOCK,
       "\nClose the workbook and retry.", call. = FALSE)
}

# -----------------------------------------------------------------------------
# 1. Load the harmonized metadata and build the outcomes the same way
#    Merging/Metadata/Merging_Metadata.qmd does.
# -----------------------------------------------------------------------------

source(HARMONIZER, chdir = FALSE)
source(BUILDER,    chdir = FALSE)

raw <- list(
  artacho      = read_tsv(file.path(REPO, "Artacho2024/Metadata/artacho_meta_qiime.tsv"),
                          show_col_types = FALSE, name_repair = "minimal"),
  damico       = read_tsv(file.path(REPO, "DAmico2019/Metadata/damico_meta_qiime.tsv"),
                          show_col_types = FALSE, name_repair = "minimal"),
  fujimoto     = read_tsv(file.path(REPO, "Fujimoto2024/Metadata/fuji_meta_qiime.tsv"),
                          show_col_types = FALSE, name_repair = "minimal"),
  ingham       = read_tsv(file.path(REPO, "Ingham2019/Metadata/ingham_meta_qiime.tsv"),
                          show_col_types = FALSE, name_repair = "minimal"),
  liu          = read_tsv(file.path(REPO, "Liu2017/Metadata/liu_meta_qiime.tsv"),
                          show_col_types = FALSE, name_repair = "minimal"),
  vallet       = read_tsv(file.path(REPO, "Vallet2023/Metadata/vallet_meta_qiime.tsv"),
                          show_col_types = FALSE, name_repair = "minimal"),
  jarosch      = read_tsv(file.path(REPO, "Jarosch2023/Metadata/jarosch_meta_qiime.tsv"),
                          show_col_types = FALSE, name_repair = "minimal"),
  orberg       = read_tsv(file.path(REPO, "OrbergMO2024/Metadata/orbergMO_meta_qiime.tsv"),
                          show_col_types = FALSE, name_repair = "minimal"),
  spindelboeck = read_tsv(file.path(REPO, "Spindelboek2021/Metadata/spindelboek_meta_qiime.tsv"),
                          show_col_types = FALSE, name_repair = "minimal")
)

result <- harmonize_all(
  artacho_raw      = raw$artacho,
  damico_raw       = raw$damico,
  fujimoto_raw     = raw$fujimoto,
  ingham_raw       = raw$ingham,
  liu_raw          = raw$liu,
  vallet_raw       = raw$vallet,
  jarosch_raw      = raw$jarosch,
  orberg_raw       = raw$orberg,
  spindelboeck_raw = raw$spindelboeck
)
h <- result$metadata
pc <- result$person_crosswalk

built <- build_gvhd_outcomes(h, raw, pc)
outcomes <- built$outcomes

# -----------------------------------------------------------------------------
# 2. Study order, outcome order.
# -----------------------------------------------------------------------------

STUDIES <- c("Artacho", "DAmico", "Fujimoto", "Ingham", "Jarosch",
             "Liu", "Orberg", "Spindelboeck", "Vallet")
OUTCOMES_EVER    <- gvhd_outcome_cols[1:8]
OUTCOMES_CURRENT <- gvhd_outcome_cols[9:16]
OUTCOMES         <- gvhd_outcome_cols

# -----------------------------------------------------------------------------
# 3. Patient-level view (for _ever counts) and sample-level view (for _current).
# -----------------------------------------------------------------------------

h_joined <- h %>% left_join(outcomes, by = "sample-id")

pat_rows <- h_joined %>%
  filter(sample_source == "patient", !is.na(person)) %>%
  distinct(study, person, .keep_all = TRUE)

count_ever <- function(outcome) {
  pat_rows %>%
    group_by(study) %>%
    summarise(
      n_1  = sum(!is.na(.data[[outcome]]) & .data[[outcome]] == "1"),
      n_0  = sum(!is.na(.data[[outcome]]) & .data[[outcome]] == "0"),
      n_NA = sum(is.na(.data[[outcome]])),
      .groups = "drop"
    )
}
count_current <- function(outcome) {
  h_joined %>%
    group_by(study) %>%
    summarise(
      n_1  = sum(!is.na(.data[[outcome]]) & .data[[outcome]] == "1"),
      n_0  = sum(!is.na(.data[[outcome]]) & .data[[outcome]] == "0"),
      n_NA = sum(is.na(.data[[outcome]])),
      .groups = "drop"
    )
}
counts <- list()
for (oc in OUTCOMES_EVER)    counts[[oc]] <- count_ever(oc)
for (oc in OUTCOMES_CURRENT) counts[[oc]] <- count_current(oc)

# -----------------------------------------------------------------------------
# 4. Rules table. One row per (outcome, study). Strings are the source of truth.
# -----------------------------------------------------------------------------

all_defs <- list(
  any_agvhd_ever         = "1 if the patient ever had acute GVHD by the study's ascertainment window; 0 if documented absent; NA if unknown. Patient-level; every sample of a patient carries the same value.",
  any_severe_agvhd_ever  = "1 if the overall aGVHD grade was ever II or higher OR any single organ stage was ever 2 or higher. 0 only when aGVHD is documented absent OR every recorded grade and organ stage is below 2 AND nothing missing could be >=2. Otherwise NA.",
  any_gut_agvhd_ever     = "1 if the patient ever had GI (upper or lower) aGVHD; 0 if documented absent; NA if unknown.",
  severe_gut_agvhd_ever  = "1 if the patient's gut stage was ever 2 or higher; 0 if gut aGVHD documented absent OR gut stage recorded <2 and complete; NA otherwise.",
  any_skin_agvhd_ever    = "1 if the patient ever had skin aGVHD; 0 if documented absent; NA if unknown.",
  severe_skin_agvhd_ever = "1 if the patient's skin stage was ever 2 or higher; 0 if skin aGVHD documented absent OR skin stage recorded <2 and complete; NA otherwise.",
  any_liver_agvhd_ever   = "1 if the patient ever had liver aGVHD; 0 if documented absent; NA if unknown.",
  severe_liver_agvhd_ever= "1 if the patient's liver stage was ever 2 or higher; 0 if liver aGVHD documented absent OR liver stage recorded <2 and complete; NA otherwise.",
  # Redefined by Sophie 2026-12-16: current = on/after onset (LOCF).
  any_agvhd_current      = "On-or-after-onset flag for aGVHD, carried forward from the onset day (last observation carried forward). NOT 'still active'. 1 when the sample day is on/after the patient's aGVHD onset day; 0 when before onset (including pre-transplant samples, which are before onset by definition); 0 when any_agvhd_ever is 0; NA for donor/control rows and when any_agvhd_ever is 1 but onset day or sample day is unknown.",
  any_severe_agvhd_current = "On-or-after-severe-onset flag, LOCF. The patient's severe-onset day is the earliest dated day on which the overall grade is 2 or higher if the source gives a dated grade, otherwise extrapolated to the aGVHD onset day when any_severe_agvhd_ever is 1. 1 on/after that day; 0 before; 0 when severe_ever is 0; NA when severe_ever is NA or either day is unknown; 0 when a dated grade below 2 is documented on that sample after onset but before severe-onset.",
  any_gut_agvhd_current  = "On-or-after-gut-onset flag, LOCF. Same rule structure as any_agvhd_current, keyed on the gut outcome and the gut onset day.",
  severe_gut_agvhd_current = "On-or-after-gut-severe-onset flag, LOCF. Same structure as any_severe_agvhd_current, keyed on the gut stage.",
  any_skin_agvhd_current = "On-or-after-skin-onset flag, LOCF. Parallel to any_agvhd_current.",
  severe_skin_agvhd_current = "On-or-after-skin-severe-onset flag, LOCF. Parallel to any_severe_agvhd_current.",
  any_liver_agvhd_current= "On-or-after-liver-onset flag, LOCF. Parallel to any_agvhd_current.",
  severe_liver_agvhd_current = "On-or-after-liver-severe-onset flag, LOCF. Parallel to any_severe_agvhd_current."
)

R <- function(study, availability, source_type, source_detail, rule,
              coding_of_0, caveats) {
  tibble(
    study         = study,
    availability  = availability,
    source_type   = source_type,
    source_detail = source_detail,
    rule          = rule,
    coding_of_0   = coding_of_0,
    caveats       = caveats
  )
}

rules <- list()

# -----------------------------------------------------------------------------
# 4a. _ever rules (unchanged).
# -----------------------------------------------------------------------------

rules$any_agvhd_ever <- bind_rows(
  R("ALL", "", "", "",
    all_defs$any_agvhd_ever,
    "aGVHD documented absent at study ascertainment",
    "Donor rows and Ingham's negative control row are NA."),
  R("Artacho",  "full", "harmonized column", "harmonized `agvhd` (from Rowlings/IBMTR GVHD_grade > 0)",
    "harmonized `agvhd == 1`", "no aGVHD at any grade (I-IV all zero)",
    "Ascertainment per Rowlings 1997 citation (Glucksberg-style). No onset day in source."),
  R("DAmico",   "full", "harmonized column", "harmonized `agvhd` (from Table S2 per-organ `+` marks)",
    "harmonized `agvhd == 1`", "no organ involvement",
    "Follow-up to day +100. Single shared onset day per patient."),
  R("Fujimoto", "full", "harmonized column", "harmonized `agvhd` (from Supp. Table 2 `AGVHD`)",
    "harmonized `agvhd == 1`", "Supp. Table 2 AGVHD = 0",
    "Patients 011a and 011b are one person's two transplants, kept as two IDs."),
  R("Ingham",   "full", "harmonized column", "harmonized `agvhd` (from registry overall grade)",
    "harmonized `agvhd == 1`", "no aGVHD at any grade",
    "Overall grade only. Includes 1 blank control row -> NA via sample_source != patient."),
  R("Jarosch",  "full", "harmonized column", "harmonized `agvhd` (from `clinical GvHD total` > 0; patient max)",
    "harmonized `agvhd == 1`", "clinical GvHD total = 0 for every biopsy of that patient",
    "Biopsy-based; clinical grade behaves patient-level. 8 Screening-only patients have GI stage 1-4, logged inconsistency."),
  R("Liu",      "full", "harmonized column", "harmonized `agvhd` (from source `agvhd` flag)",
    "harmonized `agvhd == 1`", "source `agvhd` = no",
    "9 recipients with `agvhd_severity` = yes/suspected and no grade are STILL agvhd=1 in the harmonized output."),
  R("Orberg",   "partial", "harmonized column", "harmonized `agvhd` (mirrors `gut_gvhd`; Orberg records GI only)",
    "harmonized `agvhd == 1`", "no GI-GvHD recorded (Orberg records GI only; skin/liver not measured)",
    "Any aGVHD = GI aGVHD only. Skin/liver GVHD cannot be ruled out but are not recorded."),
  R("Spindelboeck","full", "harmonized column", "harmonized `agvhd` = 1 by inclusion (steroid-refractory intestinal aGVHD case series)",
    "every patient", "never 0 (inclusion criterion)",
    "10 patients A-J; all required to have refractory intestinal aGVHD for enrollment."),
  R("Vallet",   "full", "harmonized column", "harmonized `agvhd` (from source `agvhd == 1`)",
    "harmonized `agvhd == 1`", "source `agvhd` = 0",
    "Source code 2 (died before aGVHD) collapses to 0 per audit; 20 patients are NA for severity but 0 for agvhd here.")
)

rules$any_severe_agvhd_ever <- bind_rows(
  R("ALL", "", "", "",
    all_defs$any_severe_agvhd_ever,
    "aGVHD documented absent, OR every recorded grade/stage < 2 and nothing missing could be >= 2.",
    "Severe = grade II+ or any single organ stage 2+. Orberg stage 3 means pooled grades 2-4 (treated as severe); Orberg stage 1 is nonsevere. Spindelboeck set to 1 for all 10 (every patient overall grade IV at first FMT per Supp. Table 1)."),
  R("Artacho",  "full", "harmonized columns",
    "`agvhd_grade` >= 2 OR any of `gut_gvhd_stage`, `skin_gvhd_stage`, `liver_gvhd_stage` >= 2",
    "severe_overall(agvhd, agvhd_grade, gut, skin, liver) with all four signals; studied in the TSV.",
    "overall grade I AND all organ stages < 2",
    "Artacho `gut_gvhd_stage` is LGI only; a patient with UGI-only involvement would be missed."),
  R("DAmico",   "full", "harmonized columns",
    "any of `gut_gvhd_stage`, `skin_gvhd_stage`, `liver_gvhd_stage` >= 2",
    "severe = max organ stage across gut/skin/liver (DAmico has no overall grade).",
    "all three organ stages < 2",
    "No overall grade recorded. All three organ stages are present for every patient, so no missing-data NA."),
  R("Fujimoto", "full", "harmonized columns",
    "`agvhd_grade` >= 2 OR any `*_gvhd_stage` >= 2 (Supp. Table 2 max stages)",
    "severe_overall(.) using Max grade and Max organ stages.",
    "Max grade I AND every Max organ stage < 2",
    "Patient 045 is Max grade II with gut stage 3 (authors' inconsistency, kept as published)."),
  R("Ingham",   "full", "harmonized column",
    "`agvhd_grade` >= 2 (registry overall grade only)",
    "severe = overall grade II+. No organ breakdown.",
    "agvhd=1 AND grade I",
    "Overall grade only. 2/30 patients at grade III+."),
  R("Jarosch",  "full", "harmonized columns",
    "`agvhd_grade` >= 2 (clinical GvHD total) OR `gut_gvhd_stage` >= 2",
    "severe_overall(.) with grade and gut only. Paper STAR Methods splits GI severity at stage 2.",
    "overall grade < 2 AND GI stage < 2 (both known)",
    "Skin/liver not biopsied in Jarosch. Clinical total captures the overall Glucksberg grade."),
  R("Liu",      "partial", "harmonized column",
    "`agvhd_grade` >= 2 (overall IBMTR grade)",
    "severe = overall grade II+.",
    "agvhd=1 AND grade I",
    "9 recipients are agvhd=1 but grade=NA (yes/suspected ungraded) -> severe is NA for them."),
  R("Orberg",   "partial", "harmonized column",
    "`gut_gvhd_stage == 3` (pooled grades 2-4; paper definition of severe GI-GvHD)",
    "severe = GI stage 3 (= paper's 'severe GI-GvHD, grade 2-4').",
    "no GI-GvHD, or GI grade 1",
    "True per-stage severity (exact grade 2 vs 3 vs 4) is not recoverable; the 19 severe patients are a pooled set."),
  R("Spindelboeck","full", "paper",
    "All 10 patients are overall grade IV at first FMT (Supp. Table 1, row 'aGvHD overall grade at FMT' = IV for every patient)",
    "every patient -> 1",
    "never 0 (every patient reaches grade IV at first FMT)",
    "`severe_ever` at onset would be 6/10 (B,E,J skin >=2; G,H,I,J gut/liver >=3); severe_ever at any time is 10/10."),
  R("Vallet",   "full", "harmonized column",
    "`agvhd_grade` >= 2 (overall grade; `grad.agvhd`)",
    "severe = overall grade II+.",
    "agvhd=1 AND grade I",
    "Max observed grade is III; grade IV is absent in the TSV. 1 aGVHD patient has grade=NA (severe NA)."),
)

rules$any_gut_agvhd_ever <- bind_rows(
  R("ALL", "", "", "",
    all_defs$any_gut_agvhd_ever,
    "no GI involvement recorded, upper or lower.",
    "`gut` = any GI involvement, upper or lower (Liu precedent)."),
  R("Artacho",  "partial", "harmonized column",
    "harmonized `gut_gvhd` (from `LGI_GVHD_grade` > 0)",
    "harmonized `gut_gvhd == 1`",
    "LGI stage 0 (no lower-GI involvement)",
    "LGI only; upper-GI involvement is NOT captured and patients with UGI-only involvement would be coded 0 here."),
  R("DAmico",   "full", "harmonized column",
    "harmonized `gut_gvhd` (Table S2 gut-column `+`)",
    "harmonized `gut_gvhd == 1`",
    "Table S2 gut column empty",
    "Single shared onset day across organs."),
  R("Fujimoto", "full", "harmonized column",
    "harmonized `gut_gvhd` (Supp. Table 2 `Gut Max stage` > 0)",
    "harmonized `gut_gvhd == 1`",
    "Gut Max stage 0 OR AGVHD = 0 (coerced to 0)",
    "Stage reflects maximum over course, not at onset."),
  R("Ingham",   "none", "none",
    "No gut-specific column in source",
    "always NA",
    "never a 0",
    "Ingham records only overall grade."),
  R("Jarosch",  "full", "harmonized column",
    "harmonized `gut_gvhd` (from `clinical GvHD GI` > 0; patient max)",
    "harmonized `gut_gvhd == 1`",
    "clinical GvHD GI = 0 for every biopsy of that patient",
    "Biopsy-based; all biopsies are GI, so this is effectively the only possible organ."),
  R("Liu",      "full", "harmonized column",
    "harmonized `gut_gvhd` from source `agvhd_organ` tokens gut/upper gut (combined per Liu decision)",
    "harmonized `gut_gvhd == 1`",
    "gut absent from `agvhd_organ`",
    "Primary outcome of the paper."),
  R("Orberg",   "full", "harmonized column",
    "harmonized `gut_gvhd` (from source `GVHD` flag; GI only)",
    "harmonized `gut_gvhd == 1`",
    "no GI-GvHD recorded",
    "Orberg records GI only."),
  R("Spindelboeck","full", "paper",
    "All 10 patients by inclusion (steroid-refractory intestinal aGVHD)",
    "every patient -> 1",
    "never 0 (inclusion)",
    "Every patient reached lower-GI stage 2-4 by first FMT; Supp. Table 1."),
  R("Vallet",   "none", "none",
    "No gut-specific column in source",
    "always NA",
    "never a 0",
    "Vallet records only overall grade.")
)

rules$severe_gut_agvhd_ever <- bind_rows(
  R("ALL", "", "", "",
    all_defs$severe_gut_agvhd_ever,
    "gut documented absent OR gut stage recorded <2 (complete).",
    "Uses only the gut stage, not overall grade."),
  R("Artacho",  "partial", "harmonized column",
    "harmonized `gut_gvhd_stage >= 2` (LGI only)",
    "severe_organ(gut_gvhd, gut_gvhd_stage).",
    "gut_gvhd = 0 OR gut_gvhd_stage in {0,1}",
    "LGI only; upper-GI involvement at any stage is not captured."),
  R("DAmico",   "full", "harmonized column",
    "harmonized `gut_gvhd_stage >= 2`",
    "severe_organ(.)",
    "gut_gvhd = 0 OR gut_gvhd_stage in {0,1}",
    "Per-organ stages present for every patient."),
  R("Fujimoto", "full", "harmonized column",
    "harmonized `gut_gvhd_stage >= 2` (Supp. Table 2 Max Gut stage)",
    "severe_organ(.)",
    "Gut Max stage in {0,1}",
    "Max over course, not at onset. Patient 045 is gut stage 3."),
  R("Ingham",   "none", "none",
    "No gut-specific stage",
    "always NA",
    "never a 0",
    "Ingham organ breakdown not recorded."),
  R("Jarosch",  "full", "harmonized column",
    "harmonized `gut_gvhd_stage >= 2` (clinical GvHD GI, patient max)",
    "severe_organ(.)",
    "clinical GvHD GI max in {0,1}",
    "Paper STAR Methods splits GI severity at stage 2."),
  R("Liu",      "none", "harmonized column (explicitly excluded)",
    "Liu's `gut_gvhd_stage` holds the OVERALL IBMTR grade copied in, NOT a gut organ stage (gvhd_stage_note)",
    "always NA (user rule: do not use Liu's _stage for organ severity)",
    "never a 0",
    "The organ stage was not recorded by Liu; the harmonized column is overall grade."),
  R("Orberg",   "partial", "harmonized column",
    "harmonized `gut_gvhd_stage == 3` (paper: severe GI = grade 2-4)",
    "`gut_gvhd_stage == 3` -> 1; `gut_gvhd_stage` in {0,1} -> 0; else NA.",
    "gut_gvhd = 0 (stage 0) OR GI grade 1 (stage 1)",
    "Pooled 2-4; exact stage within severe not recoverable."),
  R("Spindelboeck","full", "paper",
    "9/10 patients have lower GI stage 2-4 at first FMT (Supp. Table 1); the single patient with stage 2 (B) also counts as severe under stage >= 2. Every patient -> 1.",
    "every patient -> 1",
    "never 0",
    "At onset only, lower-GI involvement starts in C (stage 1), H/I (stage 3), J (stage 4); the 1-for-all decision uses 'at first FMT' per user rule."),
  R("Vallet",   "none", "none",
    "No gut-specific stage",
    "always NA",
    "never a 0",
    "Vallet organ breakdown not recorded.")
)

rules$any_skin_agvhd_ever <- bind_rows(
  R("ALL", "", "", "",
    all_defs$any_skin_agvhd_ever,
    "no skin involvement recorded.",
    "Spindelboeck: 1 where involvement is documented at onset, NA where not (not 0; patient could later develop skin involvement)."),
  R("Artacho",  "full", "harmonized column",
    "harmonized `skin_gvhd` (Table S1 `skin_gvhd_grade` > 0)",
    "harmonized `skin_gvhd == 1`",
    "skin stage 0",
    "Max skin stage in source is 3 (no 4)."),
  R("DAmico",   "full", "harmonized column",
    "harmonized `skin_gvhd` (Table S2 skin `+`)",
    "harmonized `skin_gvhd == 1`",
    "Table S2 skin column empty",
    "Single shared onset day."),
  R("Fujimoto", "full", "harmonized column",
    "harmonized `skin_gvhd` (Supp. Table 2 `Skin Max stage` > 0)",
    "harmonized `skin_gvhd == 1`",
    "Skin Max stage 0 OR AGVHD = 0",
    "Max over course."),
  R("Ingham",   "none", "none",
    "No skin-specific column",
    "always NA",
    "never a 0",
    "Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "No skin biopsy or skin finding recorded",
    "always NA",
    "never a 0",
    "Jarosch is GI-only."),
  R("Liu",      "full", "harmonized column",
    "harmonized `skin_gvhd` (`agvhd_organ` contains `skin`)",
    "harmonized `skin_gvhd == 1`",
    "skin absent from `agvhd_organ`",
    "Severity at the skin is not recoverable (Liu organ severity NA)."),
  R("Orberg",   "none", "none",
    "No skin GVHD recorded",
    "always NA",
    "never a 0",
    "Orberg records GI only."),
  R("Spindelboeck","partial", "raw TSV column + paper",
    "`GVHD_Onset_Organ` contains `skin` (A, B, D, E, F, J)",
    "skin-at-onset -> 1; otherwise NA (0 not valid because other organs' progression over time is not recorded).",
    "never a documented 0 (user rule: absence at onset is not a documented negative)",
    "6/10 patients are 1 at onset; the other 4 are NA. Could still have skin later."),
  R("Vallet",   "none", "none",
    "No skin-specific column",
    "always NA",
    "never a 0",
    "Vallet organ breakdown not recorded.")
)

rules$severe_skin_agvhd_ever <- bind_rows(
  R("ALL", "", "", "",
    all_defs$severe_skin_agvhd_ever,
    "skin documented absent OR skin stage recorded <2 (complete).",
    "Spindelboeck: 1 only where a documented stage is 2 or higher; otherwise NA."),
  R("Artacho",  "full", "harmonized column",
    "harmonized `skin_gvhd_stage >= 2`",
    "severe_organ(skin_gvhd, skin_gvhd_stage).",
    "skin_gvhd = 0 OR skin stage in {0,1}",
    "Skin stage capped at 3 in the source."),
  R("DAmico",   "full", "harmonized column",
    "harmonized `skin_gvhd_stage >= 2`",
    "severe_organ(.)",
    "skin_gvhd = 0 OR skin stage in {0,1}",
    "One patient (P5) at skin stage 3 per Table S2."),
  R("Fujimoto", "full", "harmonized column",
    "harmonized `skin_gvhd_stage >= 2` (Supp. Table 2 Max Skin stage)",
    "severe_organ(.)",
    "skin stage in {0,1}",
    "Max over course."),
  R("Ingham",   "none", "none",
    "No skin-specific stage",
    "always NA",
    "never a 0",
    "Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "No skin-specific stage",
    "always NA",
    "never a 0",
    "Jarosch is GI-only."),
  R("Liu",      "none", "harmonized column (explicitly excluded)",
    "Liu's `skin_gvhd_stage` holds overall grade copied in, NOT a skin stage",
    "always NA (user rule)",
    "never a 0",
    "True skin severity not recorded."),
  R("Orberg",   "none", "none",
    "No skin GVHD recorded",
    "always NA",
    "never a 0",
    "Orberg records GI only."),
  R("Spindelboeck","partial", "raw TSV column + paper",
    "`GVHD_Onset_Organ` contains `skin` AND `GVHD_Onset_Grade` >= 2 (B stage 2; E stage 2; J stage 4)",
    "documented skin stage >= 2 -> 1; otherwise NA.",
    "never a documented 0",
    "A, D, F have skin at onset but stage 1 only; later skin stage is not recorded -> NA."),
  R("Vallet",   "none", "none",
    "No skin-specific stage",
    "always NA",
    "never a 0",
    "Vallet organ breakdown not recorded.")
)

rules$any_liver_agvhd_ever <- bind_rows(
  R("ALL", "", "", "",
    all_defs$any_liver_agvhd_ever,
    "no liver involvement recorded.",
    "Spindelboeck: 1 at onset for G, H; NA for others (not 0, could develop later)."),
  R("Artacho",  "full", "harmonized column",
    "harmonized `liver_gvhd` (Table S1 `liver_GVHD_grade` > 0)",
    "harmonized `liver_gvhd == 1`",
    "liver stage 0",
    "Max observed liver stage 4."),
  R("DAmico",   "full", "harmonized column",
    "harmonized `liver_gvhd` (Table S2 liver `+`)",
    "harmonized `liver_gvhd == 1`",
    "Table S2 liver column empty",
    "3/20 patients."),
  R("Fujimoto", "full", "harmonized column",
    "harmonized `liver_gvhd` (Supp. Table 2 `Liver Max stage` > 0)",
    "harmonized `liver_gvhd == 1`",
    "Liver Max stage 0 OR AGVHD = 0",
    "Only 2/46: patients 034 (stage 3) and 048 (stage 4)."),
  R("Ingham",   "none", "none",
    "No liver-specific column",
    "always NA",
    "never a 0",
    "Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "No liver biopsy or liver finding recorded",
    "always NA",
    "never a 0",
    "Jarosch is GI-only."),
  R("Liu",      "full", "harmonized column",
    "harmonized `liver_gvhd` (`agvhd_organ` contains `liver`)",
    "harmonized `liver_gvhd == 1`",
    "liver absent from `agvhd_organ`",
    "3/57 patients; severity at liver not recoverable."),
  R("Orberg",   "none", "none",
    "No liver GVHD recorded",
    "always NA",
    "never a 0",
    "Orberg records GI only."),
  R("Spindelboeck","partial", "raw TSV column + paper",
    "`GVHD_Onset_Organ` contains `liver` (G and H)",
    "liver-at-onset -> 1; otherwise NA.",
    "never a documented 0",
    "2/10 patients at onset; others NA."),
  R("Vallet",   "none", "none",
    "No liver-specific column",
    "always NA",
    "never a 0",
    "Vallet organ breakdown not recorded.")
)

rules$severe_liver_agvhd_ever <- bind_rows(
  R("ALL", "", "", "",
    all_defs$severe_liver_agvhd_ever,
    "liver documented absent OR liver stage recorded <2 (complete).",
    "Spindelboeck: 1 only where documented stage >= 2; otherwise NA."),
  R("Artacho",  "full", "harmonized column",
    "harmonized `liver_gvhd_stage >= 2`",
    "severe_organ(.)",
    "liver_gvhd = 0 OR liver stage in {0,1}",
    "Up to stage 4 in source."),
  R("DAmico",   "full", "harmonized column",
    "harmonized `liver_gvhd_stage >= 2`",
    "severe_organ(.)",
    "liver stage in {0,1}",
    "One patient at stage 3 per Table S2."),
  R("Fujimoto", "full", "harmonized column",
    "harmonized `liver_gvhd_stage >= 2`",
    "severe_organ(.)",
    "liver stage in {0,1}",
    "Both liver-affected patients are severe (stages 3 and 4)."),
  R("Ingham",   "none", "none",
    "No liver-specific stage",
    "always NA",
    "never a 0",
    "Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "No liver-specific stage",
    "always NA",
    "never a 0",
    "Jarosch is GI-only."),
  R("Liu",      "none", "harmonized column (explicitly excluded)",
    "Liu's `liver_gvhd_stage` holds overall grade copied in, NOT a liver stage",
    "always NA (user rule)",
    "never a 0",
    "Liver severity not recorded."),
  R("Orberg",   "none", "none",
    "No liver GVHD recorded",
    "always NA",
    "never a 0",
    "Orberg records GI only."),
  R("Spindelboeck","partial", "raw TSV column + paper",
    "`GVHD_Onset_Organ` contains `liver` AND `GVHD_Onset_Grade` >= 2 (G stage 3; H stage 3)",
    "documented liver stage >= 2 -> 1; otherwise NA.",
    "never a documented 0",
    "Both liver-at-onset patients (G, H) are severe."),
  R("Vallet",   "none", "none",
    "No liver-specific stage",
    "always NA",
    "never a 0",
    "Vallet organ breakdown not recorded.")
)

# -----------------------------------------------------------------------------
# 4b. _current rules (rewritten per the 2026-12-16 redefinition).
# -----------------------------------------------------------------------------

STUDY_CURRENT_CAVEAT <- "Redefined by Sophie 2026-12-16: current = on/after onset (LOCF)."

# Per-organ helpers to keep the strings short. The dictionary note on
# DAmico/Fujimoto/Liu shared onset is applied per organ sheet where it
# actually affects the counts.
ALL_ANY_CURRENT <- paste(
  "Redefined by Sophie 2026-12-16: current = on/after onset (LOCF).",
  "Per sample, in order: (1) donor/control -> NA; (2) any_X_ever == 0 -> 0;",
  "(3) any_X_ever is NA -> NA; (4) sample before the onset day -> 0 (this",
  "includes pre-transplant samples, which are before onset by definition);",
  "(5) sample on or after the onset day -> 1; (6) any_X_ever == 1 but the",
  "onset day or the sample day is unknown with no bound -> NA. 'transplant'",
  "means allo-HSCT (day 0); FMT samples are post-transplant."
)
ALL_SEVERE_CURRENT <- paste(
  "Redefined by Sophie 2026-12-16: current = on/after severe-onset (LOCF).",
  "The patient's severe-onset day for X is the earliest dated day on which",
  "the overall grade (any_severe) or that organ's stage (severe_<organ>) is",
  "2 or higher where the source gives a dated grade; otherwise extrapolated",
  "to X's onset day when severe_X_ever is 1. 0 if severe_X_ever is 0, or the",
  "sample is before the severe-onset day; 1 if the sample is on or after it.",
  "A dated grade below 2 on a sample after onset but before severe-onset",
  "codes that sample 0. NA when severe_X_ever is NA, or severe-onset day or",
  "sample day is unknown with no bound. Donor/control rows are NA."
)

rules$any_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    ALL_ANY_CURRENT,
    "Pre-transplant samples (sample_day < 0) are before onset by definition and coded 0, not NA. Donor/control rows are NA.",
    "'transplant' means allo-HSCT; FMT samples are post-transplant."),
  R("Artacho",  "full", "paper statement",
    "Artacho Results (`All samples were collected before GVHD development`) and Discussion (`were always collected before GVHD development`).",
    "every Artacho patient sample -> 0 (pre- and post-transplant alike); no onset day available in the source.",
    "paper-stated pre-GVHD sampling",
    "Redefined by Sophie 2026-12-16: current = on/after onset (LOCF). Study override: paper asserts every sample is pre-GVHD; sample days run to day +17."),
  R("DAmico",   "partial", "harmonized column",
    "harmonized `agvhd_day_rel_transplant` (single overall onset day per patient).",
    "any_current_core: sample_day < onset -> 0; sample_day >= onset -> 1; ever == 0 -> 0.",
    "ever == 0 patient, pre-transplant sample, or sample before aGVHD onset day",
    "Redefined by Sophie 2026-12-16: current = on/after onset (LOCF). Caveat: overall onset day is shared across every involved organ."),
  R("Fujimoto", "partial", "harmonized column",
    "harmonized `agvhd_day_rel_transplant` (overall onset day).",
    "any_current_core using overall onset day.",
    "ever == 0 patient, pre-transplant sample, or sample before aGVHD onset",
    "Redefined by Sophie 2026-12-16: current = on/after onset (LOCF)."),
  R("Ingham",   "partial", "harmonized column",
    "harmonized `agvhd_day_rel_transplant` (overall onset day).",
    "any_current_core using overall onset day.",
    "ever == 0 patient or sample before overall onset day",
    "Redefined by Sophie 2026-12-16: current = on/after onset (LOCF)."),
  R("Jarosch",  "none", "none",
    "DUMMY stool-to-run mapping still in place; no sample-level signal is trustworthy.",
    "always NA (no provisional values computed from the DUMMY mapping).",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Study override: the authors' mapping must replace jarosch_stool_to_run_DUMMY.tsv before any Jarosch _current value is written."),
  R("Liu",      "full", "harmonized column",
    "Every Liu sample is pre-conditioning (study design); the harmonizer sets sample_day_rel_transplant NA / forces timepoint pre-conditioning.",
    "study override: recipient (patient) samples -> 0 by rule 4 (pre-transplant = before onset); donors stay NA by rule 1.",
    "every Liu recipient sample is pre-conditioning and thus before any potential onset",
    "Redefined by Sophie 2026-12-16: current = on/after onset (LOCF). Study override makes this a documented 0 even though the harmonized sample day is NA."),
  R("Orberg",   "partial", "harmonized column + raw TSV `Day` for the POST bound",
    "harmonized `agvhd_day_rel_transplant` (= `gut_gvhd_day_rel_transplant` since Orberg records GI only). Raw `Day` = \"35+\" marks POST samples taken on or after day 35 with sample_day NA.",
    "any_current_core; for POST samples (day NA, Day == \"35+\") code 1 when onset_day <= 35 and NA when later or unknown.",
    "ever == 0 patient, pre-transplant sample, or sample before onset day",
    "Redefined by Sophie 2026-12-16: current = on/after onset (LOCF). Munich onset days before day 21 were landmark-truncated to day 21 in the paper data; Munich samples with day < 21 in patients whose onset day is exactly 21 are coded 0 instead of 1 (the Munich truncation count is reported by build_gvhd_outcomes)."),
  R("Spindelboeck","full", "harmonized column + study-design assertion",
    "harmonized `agvhd_day_rel_transplant` = `GVHD_Onset_Day`. Every patient sample is on or after GVHD onset by study design (FMT was given for refractory GVHD); build_gvhd_outcomes asserts this and refuses to backfill otherwise.",
    "every Spindelboeck patient sample -> 1, including samples whose day is NA. Donor rows (FMT donor stools) -> NA.",
    "never 0 (every patient enrolled with active refractory intestinal aGVHD; every patient sample is on/after onset)",
    "Redefined by Sophie 2026-12-16: current = on/after onset (LOCF). FMT samples are post-transplant; the only Spindelboeck samples before allo-HSCT day 0 are FMT donor stools (donor rows)."),
  R("Vallet",   "partial", "harmonized column",
    "harmonized `agvhd_day_rel_transplant` (= `dat.agvhd - dat.hsct`).",
    "any_current_core using overall onset day.",
    "ever == 0 patient, pre-transplant sample, or sample before onset day",
    "Redefined by Sophie 2026-12-16: current = on/after onset (LOCF).")
)

rules$any_severe_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    ALL_SEVERE_CURRENT,
    "severe_X_ever == 0 -> 0; severe-onset day known and sample before it -> 0; sample on/after -> 1; severe_X_ever NA, or day missing, -> NA; dated grade < 2 on sample after onset but before severe-onset -> 0.",
    "'transplant' means allo-HSCT; FMT samples are post-transplant."),
  R("Artacho",  "full", "paper statement",
    "Artacho paper asserts every sample is pre-GVHD; severity cannot be post-severe-onset for any sample.",
    "study override: every Artacho patient sample -> 0 (pre- and post-transplant alike).",
    "paper-stated pre-GVHD sampling",
    "Redefined by Sophie 2026-12-16. Study override; all severity extrapolated (no dated grade)."),
  R("DAmico",   "partial", "harmonized column (extrapolated)",
    "harmonized `agvhd_day_rel_transplant`; no per-sample grade dated in the source.",
    "severe_current_core with severe-onset day = overall onset day (extrapolated when severe_agvhd_ever == 1).",
    "severe_agvhd_ever == 0 patient; sample before extrapolated severe-onset",
    "Redefined by Sophie 2026-12-16. All severity extrapolated (no dated grade)."),
  R("Fujimoto", "partial", "harmonized column (extrapolated)",
    "harmonized `agvhd_day_rel_transplant` and `agvhd_grade`; no per-sample grade dated.",
    "severe_current_core with severe-onset day extrapolated to overall onset day.",
    "severe_agvhd_ever == 0; sample before extrapolated severe-onset",
    "Redefined by Sophie 2026-12-16. All severity extrapolated."),
  R("Ingham",   "partial", "harmonized column (extrapolated)",
    "harmonized `agvhd_day_rel_transplant`, `agvhd_grade` (overall).",
    "severe_current_core with severe-onset day extrapolated to overall onset day.",
    "severe_agvhd_ever == 0; sample before extrapolated severe-onset",
    "Redefined by Sophie 2026-12-16. All severity extrapolated."),
  R("Jarosch",  "none", "none",
    "DUMMY stool-to-run mapping still in place.",
    "always NA (no provisional severity computed from the DUMMY mapping).",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Study override: once the real mapping replaces jarosch_stool_to_run_DUMMY.tsv, the biopsy `clinical GvHD total` becomes a dated grade on each biopsy's day."),
  R("Liu",      "full", "harmonized column",
    "Every Liu recipient sample is pre-conditioning.",
    "study override: recipient samples -> 0 (before any severe-onset); donors NA.",
    "every Liu recipient sample is pre-conditioning",
    "Redefined by Sophie 2026-12-16. Study override."),
  R("Orberg",   "partial", "harmonized column (extrapolated)",
    "harmonized `agvhd_day_rel_transplant` (= `gut_gvhd_day_rel_transplant`). Current_GVHD_Grade is NOT used as a dated grade: within each patient it is constant across active samples and carries the patient's overall grade, not severity on the sample day. Those samples are recorded in the conflicts tibble.",
    "severe_current_core with severe-onset day extrapolated to onset day; POST sample bound applies.",
    "severe_agvhd_ever == 0 patient; sample before extrapolated severe-onset",
    "Redefined by Sophie 2026-12-16. Current_GVHD_Grade does not qualify as a dated grade; conflicts tibble lists samples coded active before the patient's onset day. Munich truncation caveat applies as for any_agvhd_current."),
  R("Spindelboeck","full", "raw TSV + paper (dated)",
    "GVHD_Onset_Grade at GVHD_Onset_Day (dated) and the first-FMT overall grade IV at fmt_cycle_day==first FMT (dated). Backfilled to every pre-FMT1 patient sample as a dated grade on that sample's day; LOCF forward from first FMT to every post-FMT1 sample.",
    "severe_current_core with sample-level dated grade = overall grade IV (4) for every patient sample. Severe-onset day = onset day when onset_grade >= 2, else first-FMT day.",
    "never 0 (every patient reaches overall grade IV at first FMT and every patient sample is on/after onset)",
    "Redefined by Sophie 2026-12-16. Dated grades come from the onset stage (6/10 patients: B,E,G,H,I,J with onset_grade >= 2) and the first-FMT overall grade IV (all 10). Build reports per-patient severe-onset-source counts."),
  R("Vallet",   "partial", "harmonized column (extrapolated)",
    "harmonized `agvhd_day_rel_transplant`, `agvhd_grade` (overall).",
    "severe_current_core with severe-onset day extrapolated to overall onset day.",
    "severe_agvhd_ever == 0; sample before extrapolated severe-onset",
    "Redefined by Sophie 2026-12-16. All severity extrapolated.")
)

rules$any_gut_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    ALL_ANY_CURRENT,
    "Pre-transplant samples are before onset by definition and coded 0. Donor/control rows NA.",
    "Keyed on `gut_gvhd_day_rel_transplant`."),
  R("Artacho",  "full", "paper statement",
    "Artacho paper asserts every sample is pre-GVHD; no onset day available.",
    "study override: every Artacho patient sample -> 0.",
    "paper-stated pre-GVHD sampling",
    "Redefined by Sophie 2026-12-16. Study override. LGI-only caveat carries from _ever."),
  R("DAmico",   "partial", "harmonized column",
    "harmonized `gut_gvhd_day_rel_transplant` (= overall onset day; shared across organs).",
    "any_current_core using gut onset day.",
    "ever gut == 0 patient, pre-transplant sample, or sample before gut-onset day",
    "Redefined by Sophie 2026-12-16. Caveat: overall onset copied to every involved organ; a sample between overall onset and the gut's true onset is coded 1."),
  R("Fujimoto", "partial", "harmonized column",
    "harmonized `gut_gvhd_day_rel_transplant` (= overall onset day).",
    "any_current_core using gut onset day.",
    "ever gut == 0 patient, pre-transplant sample, or sample before gut-onset",
    "Redefined by Sophie 2026-12-16. Caveat: organ onset copied from overall; a sample between overall onset and the gut's true onset is coded 1."),
  R("Ingham",   "none", "none",
    "No gut-specific column",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "DUMMY stool-to-run mapping still in place.",
    "always NA (no provisional values computed from the DUMMY mapping).",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Study override."),
  R("Liu",      "full", "harmonized column",
    "Every Liu sample is pre-conditioning.",
    "study override: recipient samples -> 0; donors NA.",
    "every Liu recipient sample is pre-conditioning",
    "Redefined by Sophie 2026-12-16. Study override. Caveat: Liu copies the overall onset onto involved organs where applicable (but all Liu samples are pre-conditioning so the caveat is moot here)."),
  R("Orberg",   "partial", "harmonized column + POST bound",
    "harmonized `gut_gvhd_day_rel_transplant` (= agvhd onset day; Orberg GI only). POST samples with raw `Day` == \"35+\" get sample_day NA.",
    "any_current_core; for POST samples, code 1 when onset_day <= 35 and NA when later or unknown.",
    "ever gut == 0 patient, pre-transplant sample, or sample before gut-onset day",
    "Redefined by Sophie 2026-12-16. Equal to any_agvhd_current for Orberg (GI only)."),
  R("Spindelboeck","full", "study-design assertion",
    "Every patient sample is on or after GVHD onset by study design (asserted).",
    "every Spindelboeck patient sample -> 1, including NA-day samples; donors NA.",
    "never 0 (every patient enrolled with refractory intestinal aGVHD and every patient sample is on/after onset)",
    "Redefined by Sophie 2026-12-16. FMT samples are post-transplant; FMT donor stools are donor rows."),
  R("Vallet",   "none", "none",
    "No gut-specific column",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Vallet organ breakdown not recorded.")
)

rules$severe_gut_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    ALL_SEVERE_CURRENT,
    "severe_gut_ever == 0 -> 0; sample before severe-onset -> 0; sample on/after -> 1; NA when severe_ever NA or day missing.",
    "Keyed on gut stage."),
  R("Artacho",  "full", "paper statement",
    "Artacho paper asserts every sample is pre-GVHD; no onset day.",
    "study override: every Artacho patient sample -> 0.",
    "paper-stated pre-GVHD sampling",
    "Redefined by Sophie 2026-12-16. Study override. LGI-only caveat carries from _ever."),
  R("DAmico",   "partial", "harmonized column (extrapolated)",
    "harmonized `gut_gvhd_stage` (at onset); no per-sample stage dated.",
    "severe_current_core with severe-onset day = gut onset day (extrapolated when severe_gut_ever == 1).",
    "severe_gut_ever == 0 patient; sample before extrapolated severe-onset",
    "Redefined by Sophie 2026-12-16. All gut severity extrapolated."),
  R("Fujimoto", "partial", "harmonized column (extrapolated)",
    "harmonized `gut_gvhd_stage` (Max over course); no per-sample stage dated.",
    "severe_current_core with severe-onset day extrapolated to gut onset day.",
    "severe_gut_ever == 0 patient; sample before extrapolated severe-onset",
    "Redefined by Sophie 2026-12-16. All gut severity extrapolated."),
  R("Ingham",   "none", "none",
    "No gut-specific stage",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "DUMMY stool-to-run mapping still in place.",
    "always NA (no provisional severity computed from the DUMMY mapping).",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Study override."),
  R("Liu",      "none", "harmonized column (explicitly excluded)",
    "Liu's `gut_gvhd_stage` is overall grade copied in; no gut organ stage recorded.",
    "always NA (user rule; study override would be 0 for Liu but severe_gut_ever is NA).",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Liu organ severity not recorded."),
  R("Orberg",   "partial", "harmonized column (extrapolated)",
    "harmonized `gut_gvhd_stage == 3` (pooled grades 2-4); no sample-level stage used (Current_GVHD_Grade excluded).",
    "severe_current_core with severe-onset day extrapolated to gut onset day; POST sample bound applies.",
    "severe_gut_ever == 0 patient; sample before extrapolated severe-onset",
    "Redefined by Sophie 2026-12-16. Equal to any_severe_agvhd_current for Orberg (GI only). Current_GVHD_Grade in the conflicts tibble."),
  R("Spindelboeck","full", "raw TSV + paper (dated)",
    "GVHD_Onset_Grade at GVHD_Onset_Day for gut-at-onset patients (H, I, J with lower-GI onset stage >= 2); `gut_gvhd_grade` at first FMT (lower-GI stage 2-4 for 9/10, stage 2 for B). Backfilled to pre-FMT1 patient samples and LOCF forward.",
    "severe_current_core with sample-level dated gut stage. Severe-onset day = onset day for gut-at-onset severe patients, else first-FMT day.",
    "never 0 (every patient reaches lower-GI stage >= 2 at first FMT and every patient sample is on/after onset)",
    "Redefined by Sophie 2026-12-16. Dated gut grades: 3 at onset (H, I, J); 7 at first FMT (A, B, C, D, E, F, G)."),
  R("Vallet",   "none", "none",
    "No gut-specific stage",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Vallet organ breakdown not recorded.")
)

rules$any_skin_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    ALL_ANY_CURRENT,
    "Pre-transplant samples before onset -> 0. Donor/control rows NA.",
    "Keyed on `skin_gvhd_day_rel_transplant`."),
  R("Artacho",  "full", "paper statement",
    "Artacho paper asserts every sample is pre-GVHD.",
    "study override: every Artacho patient sample -> 0.",
    "paper-stated pre-GVHD sampling",
    "Redefined by Sophie 2026-12-16. Study override."),
  R("DAmico",   "partial", "harmonized column",
    "harmonized `skin_gvhd_day_rel_transplant` (= overall onset day).",
    "any_current_core using skin onset day.",
    "ever skin == 0 patient, pre-transplant sample, or sample before skin-onset",
    "Redefined by Sophie 2026-12-16. Caveat: overall onset copied onto skin; a sample between overall onset and skin's true onset is coded 1."),
  R("Fujimoto", "partial", "harmonized column",
    "harmonized `skin_gvhd_day_rel_transplant` (= overall onset day).",
    "any_current_core using skin onset day.",
    "ever skin == 0 patient, pre-transplant sample, or sample before skin-onset",
    "Redefined by Sophie 2026-12-16. Caveat: organ onset copied from overall; a sample between overall onset and skin's true onset is coded 1."),
  R("Ingham",   "none", "none",
    "No skin-specific column",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "No skin finding",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Jarosch is GI-only."),
  R("Liu",      "full", "harmonized column",
    "Every Liu sample is pre-conditioning.",
    "study override: recipient samples -> 0; donors NA.",
    "every Liu recipient sample is pre-conditioning",
    "Redefined by Sophie 2026-12-16. Study override."),
  R("Orberg",   "none", "none",
    "No skin GVHD recorded",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Orberg records GI only."),
  R("Spindelboeck","full", "study-design override",
    "any_skin_agvhd_ever (patient-level): 1 for A, B, D, E, F, J (onset organ includes skin); NA otherwise. GVHD_Onset_Day marks onset.",
    "study-design override (all patient samples after onset): 1 for every patient sample, including samples whose day is NA, when any_skin_agvhd_ever is 1; NA when the _ever column is NA.",
    "never a documented 0",
    "Redefined by Sophie 2026-12-16; override extended from any_agvhd / any_gut to skin / liver 2026-12-16 so severe_skin_current nests inside any_skin_current on pre-FMT1 / NA-day rows of B/E/J. Every patient sample was taken at or after the first FMT (given for refractory GVHD after onset)."),
  R("Vallet",   "none", "none",
    "No skin-specific column",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Vallet organ breakdown not recorded.")
)

rules$severe_skin_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    ALL_SEVERE_CURRENT,
    "severe_skin_ever == 0 -> 0 (not used; no study records a 0); sample before severe-onset -> 0; sample on/after -> 1; NA when severe_skin_ever NA or day missing.",
    "Skin dated grades: Spindelboeck onset stage only."),
  R("Artacho",  "full", "paper statement",
    "Artacho paper asserts every sample is pre-GVHD.",
    "study override: every Artacho patient sample -> 0.",
    "paper-stated pre-GVHD sampling",
    "Redefined by Sophie 2026-12-16. Study override."),
  R("DAmico",   "partial", "harmonized column (extrapolated)",
    "harmonized `skin_gvhd_stage` (at onset).",
    "severe_current_core with severe-onset extrapolated to skin onset day.",
    "severe_skin_ever == 0 patient; sample before extrapolated severe-onset",
    "Redefined by Sophie 2026-12-16. All skin severity extrapolated."),
  R("Fujimoto", "partial", "harmonized column (extrapolated)",
    "harmonized `skin_gvhd_stage` (Max over course).",
    "severe_current_core with severe-onset extrapolated to skin onset day.",
    "severe_skin_ever == 0 patient; sample before extrapolated severe-onset",
    "Redefined by Sophie 2026-12-16. All skin severity extrapolated."),
  R("Ingham",   "none", "none",
    "No skin-specific stage",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "No skin finding",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Jarosch is GI-only."),
  R("Liu",      "none", "harmonized column (explicitly excluded)",
    "Liu's `skin_gvhd_stage` is overall grade copied in; study override would be 0 but severe_skin_ever is NA.",
    "always NA (severe_skin_ever is NA for all Liu patients).",
    "never a 0",
    "Redefined by Sophie 2026-12-16. No skin severity."),
  R("Orberg",   "none", "none",
    "No skin GVHD recorded",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Orberg records GI only."),
  R("Spindelboeck","partial", "raw TSV (dated)",
    "GVHD_Onset_Grade at GVHD_Onset_Day for patients whose onset organ includes skin AND onset_grade >= 2 (B stage 2; E stage 2; J stage 4). Carried forward (LOCF) to every patient sample of those patients.",
    "severe_current_core with sample-level dated skin stage = onset_grade for B/E/J.",
    "never a documented 0",
    "Redefined by Sophie 2026-12-16. Dated skin grades for B, E, J only; no first-FMT skin stage in source. Other patients severe_skin_ever is NA, so _current NA. Nests inside any_skin_agvhd_current after the 2026-12-16 override extension (any_skin_current also = 1 on pre-FMT1 / NA-day rows of B/E/J)."),
  R("Vallet",   "none", "none",
    "No skin-specific stage",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Vallet organ breakdown not recorded.")
)

rules$any_liver_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    ALL_ANY_CURRENT,
    "Pre-transplant samples before onset -> 0. Donor/control rows NA.",
    "Keyed on `liver_gvhd_day_rel_transplant`."),
  R("Artacho",  "full", "paper statement",
    "Artacho paper asserts every sample is pre-GVHD.",
    "study override: every Artacho patient sample -> 0.",
    "paper-stated pre-GVHD sampling",
    "Redefined by Sophie 2026-12-16. Study override."),
  R("DAmico",   "partial", "harmonized column",
    "harmonized `liver_gvhd_day_rel_transplant` (= overall onset day).",
    "any_current_core using liver onset day.",
    "ever liver == 0 patient, pre-transplant sample, or sample before liver-onset",
    "Redefined by Sophie 2026-12-16. Caveat: overall onset copied onto liver."),
  R("Fujimoto", "partial", "harmonized column",
    "harmonized `liver_gvhd_day_rel_transplant` (= overall onset day).",
    "any_current_core using liver onset day.",
    "ever liver == 0 patient, pre-transplant sample, or sample before liver-onset",
    "Redefined by Sophie 2026-12-16. Caveat: organ onset copied from overall; sample between overall onset and liver's true onset coded 1."),
  R("Ingham",   "none", "none",
    "No liver-specific column",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "No liver finding",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Jarosch is GI-only."),
  R("Liu",      "full", "harmonized column",
    "Every Liu sample is pre-conditioning.",
    "study override: recipient samples -> 0; donors NA.",
    "every Liu recipient sample is pre-conditioning",
    "Redefined by Sophie 2026-12-16. Study override."),
  R("Orberg",   "none", "none",
    "No liver GVHD recorded",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Orberg records GI only."),
  R("Spindelboeck","full", "study-design override",
    "any_liver_agvhd_ever (patient-level): 1 for G, H (onset organ includes liver); NA otherwise. GVHD_Onset_Day marks onset.",
    "study-design override (all patient samples after onset): 1 for every patient sample, including samples whose day is NA, when any_liver_agvhd_ever is 1; NA when the _ever column is NA.",
    "never a documented 0",
    "Redefined by Sophie 2026-12-16; override extended from any_agvhd / any_gut to skin / liver 2026-12-16 so severe_liver_current nests inside any_liver_current on pre-FMT1 / NA-day rows of G/H. Every patient sample was taken at or after the first FMT (given for refractory GVHD after onset)."),
  R("Vallet",   "none", "none",
    "No liver-specific column",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Vallet organ breakdown not recorded.")
)

rules$severe_liver_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    ALL_SEVERE_CURRENT,
    "severe_liver_ever == 0 -> 0 (unused); sample before severe-onset -> 0; sample on/after -> 1; NA when severe_liver_ever NA or day missing.",
    "Liver dated grades: Spindelboeck onset stage only."),
  R("Artacho",  "full", "paper statement",
    "Artacho paper asserts every sample is pre-GVHD.",
    "study override: every Artacho patient sample -> 0.",
    "paper-stated pre-GVHD sampling",
    "Redefined by Sophie 2026-12-16. Study override."),
  R("DAmico",   "partial", "harmonized column (extrapolated)",
    "harmonized `liver_gvhd_stage` (at onset).",
    "severe_current_core with severe-onset extrapolated to liver onset day.",
    "severe_liver_ever == 0 patient; sample before extrapolated severe-onset",
    "Redefined by Sophie 2026-12-16. All liver severity extrapolated."),
  R("Fujimoto", "partial", "harmonized column (extrapolated)",
    "harmonized `liver_gvhd_stage` (Max over course).",
    "severe_current_core with severe-onset extrapolated to liver onset day.",
    "severe_liver_ever == 0 patient; sample before extrapolated severe-onset",
    "Redefined by Sophie 2026-12-16. All liver severity extrapolated."),
  R("Ingham",   "none", "none",
    "No liver-specific stage",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "No liver finding",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Jarosch is GI-only."),
  R("Liu",      "none", "harmonized column (explicitly excluded)",
    "Liu's `liver_gvhd_stage` is overall grade copied in; severe_liver_ever is NA.",
    "always NA (severe_liver_ever is NA for all Liu patients).",
    "never a 0",
    "Redefined by Sophie 2026-12-16. No liver severity."),
  R("Orberg",   "none", "none",
    "No liver GVHD recorded",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Orberg records GI only."),
  R("Spindelboeck","partial", "raw TSV (dated)",
    "GVHD_Onset_Grade at GVHD_Onset_Day for G and H (liver at onset, stage 3). Carried forward (LOCF) to every patient sample of G and H.",
    "severe_current_core with sample-level dated liver stage = onset_grade for G and H.",
    "never a documented 0",
    "Redefined by Sophie 2026-12-16. Dated liver grades for G, H only; no first-FMT liver stage in source. Nests inside any_liver_agvhd_current after the 2026-12-16 override extension (any_liver_current also = 1 on pre-FMT1 / NA-day rows of G/H)."),
  R("Vallet",   "none", "none",
    "No liver-specific stage",
    "always NA",
    "never a 0",
    "Redefined by Sophie 2026-12-16. Vallet organ breakdown not recorded.")
)

# -----------------------------------------------------------------------------
# 5. Attach counts to each (outcome, study) row and build the final sheets.
# -----------------------------------------------------------------------------

attach_counts <- function(outcome) {
  r <- rules[[outcome]]
  cnt <- counts[[outcome]]
  study_rows <- r %>% filter(study != "ALL")
  study_rows <- study_rows %>%
    left_join(cnt, by = "study") %>%
    mutate(
      expected_n_1  = n_1,
      expected_n_0  = n_0,
      expected_n_NA = n_NA
    ) %>%
    select(-n_1, -n_0, -n_NA)
  all_row <- r %>%
    filter(study == "ALL") %>%
    mutate(expected_n_1  = NA_integer_,
           expected_n_0  = NA_integer_,
           expected_n_NA = NA_integer_)
  bind_rows(all_row, study_rows)
}

outcome_sheets <- map(set_names(OUTCOMES), attach_counts)

# -----------------------------------------------------------------------------
# 6. README sheet.
# -----------------------------------------------------------------------------

outcome_info <- tibble(
  outcome = OUTCOMES,
  level = c(rep("patient", length(OUTCOMES_EVER)),
            rep("sample",  length(OUTCOMES_CURRENT))),
  definition = unname(unlist(all_defs[OUTCOMES])),
  sheet_name = OUTCOMES
)

shared_rules <- tribble(
  ~rule_number, ~rule,
  "SR1", "Values are character '1' / '0' / NA. A documented absence is 0; NA means unknown or not applicable.",
  "SR2", "Donor rows and Ingham's negative control row are NA for every outcome.",
  "SR3", "'ever' is patient-level; every sample of a patient carries the same value in that patient's rows.",
  "SR4", "'ever' window is the study's GVHD ascertainment window (per study caveats).",
  "SR5", "'gut' = upper or lower GI involvement (Liu precedent).",
  "SR6", "Severe = overall grade II+ OR any single organ stage 2+. Organ-specific severe uses only that organ's stage.",
  "SR7", "any_severe_ever = 1 if any grade/stage ever >= 2; 0 only when aGVHD absent OR every recorded grade/stage < 2 AND nothing missing could be >= 2; else NA.",
  "SR8", "Orberg: GI only. Stage 1 = GI grade 1 (nonsevere); stage 3 = pooled GI grades 2-4 (severe). Skin/liver NA. 0 in any_ means no GI-GvHD; keep as 0.",
  "SR9", "Spindelboeck: every patient any_agvhd_ever = any_severe_agvhd_ever = any_gut_agvhd_ever = severe_gut_agvhd_ever = 1 (Supp. Table 1 overall grade IV at first FMT; lower GI stage 2-4). Skin/liver: 1 where documented, NA where not; 0-at-FMT is not 0-for-ever.",
  "SR10", "Liu: harmonized _stage columns hold the OVERALL IBMTR grade copied in, NOT an organ stage. Organ severe columns are NA.",
  "SR11", "Ingham, Vallet: overall grade only. Gut/skin/liver columns NA.",
  "SR12", "DAmico: no overall grade. Severity is max organ stage across gut/skin/liver (all three organs recorded).",
  "SR13", paste("Redefined by Sophie 2026-12-16: current = on/after onset (LOCF).",
                "any_X_current, per sample in order: (1) donor/control -> NA;",
                "(2) any_X_ever == 0 -> 0; (3) any_X_ever is NA -> NA;",
                "(4) sample before the onset day -> 0 (this includes",
                "pre-transplant samples, which are before onset by",
                "definition); (5) sample on or after the onset day -> 1;",
                "(6) any_X_ever == 1 but the onset day is unknown, or the",
                "sample day is unknown with no bound placing it before or",
                "after onset -> NA. 'current' does NOT mean the GVHD is",
                "still active."),
  "SR14", paste("severe_X_current, per sample. The patient's severe-onset day",
                "for X is the earliest dated day on which the overall grade",
                "(any_severe) or that organ's stage (severe_<organ>) is 2 or",
                "higher if the source gives a dated grade, otherwise",
                "extrapolated to X's onset day when severe_X_ever is 1.",
                "0 if severe_X_ever is 0, or the sample is before the",
                "severe-onset day; 1 if on/after it; NA if severe_X_ever is",
                "NA, or the severe-onset day or the sample day is unknown.",
                "A dated grade below 2 on a sample after onset but before",
                "severe-onset codes that sample 0."),
  "SR15", "'transplant' and 'pre-transplant' always refer to the allogeneic hematopoietic stem cell / bone marrow transplant (allo-HSCT); day 0 of sample_day_rel_transplant. They never refer to fecal microbiota transplantation. In Spindelboeck, FMT samples (pre-FMT1, post-FMTn) are post-transplant; the only Spindelboeck samples before day 0 are FMT donor stools, which are donor rows.",
  "SR16", "Dated-grade sources (for severe-onset day): Spindelboeck -- GVHD_Onset_Grade at GVHD_Onset_Day and the GVHD status at the first FMT (overall grade IV for all 10; lower GI stage 2-4). Pre-FMT1 patient samples get first-FMT grades backfilled as dated grades on their sample day; LOCF forward from there. Jarosch -- clinical grades at each biopsy (unused while the stool-to-run mapping is DUMMY). Orberg -- Current_GVHD_Grade does NOT qualify (within-patient constant across active samples). Every other study: extrapolated.",
  "SR17", "Study overrides for _current: Artacho -- every patient sample is 0 (paper statement that samples were taken before GVHD development). Liu -- every recipient sample is pre-conditioning and thus 0 by rule 4; donors NA. Jarosch -- all eight NA until jarosch_stool_to_run_DUMMY.tsv is replaced. Spindelboeck -- every patient sample is on or after GVHD onset (asserted); any_agvhd_current and any_gut_agvhd_current are 1 for every patient sample including NA-day samples.",
  "SR18", "Counts: expected_n_1, _n_0, _n_NA are over PATIENTS for _ever outcomes and over SAMPLES for _current outcomes, computed by applying each row's stated rule to the harmonized data via build_gvhd_outcomes()."
)

readme <- bind_rows(
  tibble(section = "outcomes", key = outcome_info$outcome,
         value = paste0("level=", outcome_info$level,
                        " | sheet=", outcome_info$sheet_name,
                        " | ", outcome_info$definition)),
  tibble(section = "shared_rules", key = shared_rules$rule_number,
         value = shared_rules$rule)
)

# -----------------------------------------------------------------------------
# 6b. Decision history. One row per decision, including superseded ones.
#     Columns: date, decision, applies_to, rationale, status.
#
# Rationales are drawn from the dictionary rule rows above and from
# Merging/Metadata/Harmonization/to_log/gvhd_outcome_source_inventory.md.
# -----------------------------------------------------------------------------

SUPERSEDED_LOCF <- "superseded by 2026-12-16 LOCF redefinition (commit 4f5b4bc)"

decisions <- tibble::tribble(
  ~date, ~decision, ~applies_to, ~rationale, ~status,

  # ---- 2026-12-08: _ever severity framework -------------------------------
  "2026-12-08",
  "Severe = overall aGVHD grade II or higher OR any single organ stage 2 or higher.",
  "any_severe_agvhd_ever and severe_<organ>_agvhd_ever; all nine studies.",
  "Standard Glucksberg/IBMTR severity threshold used by every source study; keeps the pooled definition consistent with each cohort's own severe-vs-nonsevere split (SR6, SR7).",
  "current",

  "2026-12-08",
  "DAmico severity uses the maximum organ stage across gut/skin/liver (no overall grade).",
  "DAmico any_severe_agvhd_ever and severe_<organ>_agvhd_ever.",
  "Table S2 records per-organ `+` marks and stages but no composite Glucksberg grade; all three organ stages are present for every patient, so a max-organ rule is complete without an NA risk (SR12).",
  "current",

  "2026-12-08",
  "Orberg records GI involvement only; any_severe_agvhd_ever = severe_gut_agvhd_ever = 1 iff gut_gvhd_stage == 3 (pooled grades 2-4); skin and liver outcomes NA.",
  "Orberg any_agvhd_ever, any_severe_agvhd_ever, any_gut_agvhd_ever, severe_gut_agvhd_ever (coded) and any_skin/liver _ever and severe_skin/liver _ever (NA).",
  "Paper (Orberg 2024) defines severe GI-GvHD as grade 2-4 and reports only GI involvement in the source TSV; stage 1 and stage 3 are the only non-zero codes, carrying nonsevere vs severe exactly (SR8).",
  "current",

  "2026-12-08",
  "Spindelboeck: every patient has any_agvhd_ever = any_severe_agvhd_ever = any_gut_agvhd_ever = severe_gut_agvhd_ever = 1.",
  "Spindelboeck _ever outcomes for all 10 enrolled patients.",
  "Supp. Table 1 records overall grade IV at first FMT and lower-GI stage 2-4 at first FMT for every patient; the study enrolled only steroid-refractory intestinal aGVHD (SR9).",
  "current",

  "2026-12-08",
  "Ingham and Vallet organ _ever columns (any_gut/skin/liver and severe_gut/skin/liver) are NA; overall grade only.",
  "Ingham and Vallet any_gut/skin/liver_ever and severe_gut/skin/liver_ever.",
  "Both studies record registry Glucksberg grade without an organ breakdown; the source has no per-organ stage column (SR11).",
  "current",

  # ---- 2026-12-11 and 2026-12-16 strict "active on sample day" rules ------
  "2026-12-11",
  "Strict 'active on sample day' framing for _current: donor/control -> NA; pre-transplant (sample_day < 0) -> NA; missing day -> NA; ever == 0 -> 0; direct sample-level status; onset-day arithmetic 'before onset -> 0, on/after -> NA' (no resolution date would be inferred).",
  "All eight _current outcomes, framing rule applied to every study.",
  "Chosen to avoid imputing active disease past documented resolutions; produced many NAs on post-onset samples where the source gave no explicit resolution date.",
  SUPERSEDED_LOCF,

  "2026-12-16",
  "Artacho: every post-transplant patient sample is 0 for all eight _current outcomes; pre-transplant samples stay NA.",
  "Artacho all eight _current outcomes.",
  "Artacho Results and Discussion state every sample was collected before GVHD development; strict reading made post-transplant patient samples a documented negative under the active-on-day framing.",
  SUPERSEDED_LOCF,

  "2026-12-16",
  "Liu: all eight _current outcomes NA (every Liu sample is pre-conditioning).",
  "Liu all eight _current outcomes.",
  "The harmonizer sets sample_day_rel_transplant NA / timepoint = pre-conditioning for every Liu row; under the active-on-day framing pre-transplant samples were NA by rule 1.",
  SUPERSEDED_LOCF,

  "2026-12-16",
  "Spindelboeck any_agvhd_current / any_gut_agvhd_current from hospital-discharge days: responders A/B/G/H samples on or before discharge day -> 1 (A +119, B +95, G +215, H +564 per Supp. Table 1), later -> NA; patients without a discharge day (C,D,E,F,I,J) -> 1 for every patient sample.",
  "Spindelboeck any_agvhd_current and any_gut_agvhd_current.",
  "Supp. Table 1 Clinical response column records 'discharged without GvHD symptoms' at specific post-transplant days for A, B, G, H; the discharge day was taken as the last day on which active aGVHD could be inferred.",
  SUPERSEDED_LOCF,

  "2026-12-16",
  "Spindelboeck any_severe_agvhd_current / severe_gut_agvhd_current by clinical response: pre-FMT1 sample -> 1 (grade IV and lower-GI 2-4 at first FMT); post-FMT1 -> 1 for non-responders C/E/F/I/J (NC or n/a), NA for responders A/B/D/G/H (CR or PR).",
  "Spindelboeck any_severe_agvhd_current and severe_gut_agvhd_current.",
  "Supp. Table 1 severity is recorded only at first FMT; post-FMT severity for responders is not reported, so active-on-day could not be asserted; non-responders remained severe by paper narrative.",
  SUPERSEDED_LOCF,

  "2026-12-16",
  "Orberg severity _current: Current_GVHD_Grade 0 -> 0; active (1 or 2) AND patient's GVHD_Grade is 1 -> 0 (grade-1 patient, nonsevere); active AND severe pool (GVHD_Grade 3) -> NA.",
  "Orberg any_severe_agvhd_current and severe_gut_agvhd_current.",
  "Within each patient Current_GVHD_Grade never changes across active samples; Munich codes only 0/2, Regensburg codes 1 only in grade-1 patients and 2 only in the severe pool; so it carries the patient's overall grade or an active flag, not sample-day severity. Expected counts: 197/38/34 (direct rule).",
  SUPERSEDED_LOCF,

  "2026-12-16",
  "Jarosch: all eight _current outcomes NA while the authors' stool-to-run mapping is replaced by jarosch_stool_to_run_DUMMY.tsv.",
  "Jarosch all eight _current outcomes.",
  "The DUMMY mapping blocks any defensible sample-level claim about which stool sample belongs to which patient; no provisional values are to be computed.",
  SUPERSEDED_LOCF,

  # ---- 2026-12-16: LOCF redefinition --------------------------------------
  "2026-12-16",
  "_current redefined: 'on or after onset', carried forward from the onset day (last observation carried forward). It does NOT mean the GVHD is still active on the sample day.",
  "All eight _current outcomes across all nine studies (SR13, SR14).",
  "The strict active-on-day rule left many analytically useful post-onset samples as NA because no source gives a resolution date; the LOCF framing uses the information that IS recorded (onset day and severe-onset day) and keeps the _current columns comparable across studies while remaining explicit about what the sources support.",
  "current",

  "2026-12-16",
  "'transplant' and 'pre-transplant' always refer to the allogeneic HSCT (day 0 of sample_day_rel_transplant); they never refer to fecal microbiota transplantation. In Spindelboeck, FMT samples (pre-FMT1, post-FMTn) are post-transplant; the only Spindelboeck samples before day 0 are FMT donor stools (donor rows).",
  "Rule wording throughout _current and the Spindelboeck handling; SR15.",
  "Spindelboeck is the only cohort where 'transplant' could be ambiguous between HSCT and FMT; naming the axis explicitly prevents FMT days from being read as transplant days.",
  "current",

  "2026-12-16",
  "Pre-transplant patient samples (sample_day_rel_transplant < 0) are coded 0 for _current (not NA), because they are before onset by definition.",
  "All eight any_<X>_current rules; severe parallels when severe_X_ever applies.",
  "A pre-transplant sample cannot carry active GVHD, so 0 is a documented negative; keeping it 0 preserves the sample for pre/post comparisons that would otherwise lose it to NA.",
  "current",

  "2026-12-16",
  "severe_<X>_current uses a dated sample-level grade where the source clearly gives one; otherwise it extrapolates the severe-onset day from the patient's severe_X_ever and X's onset day.",
  "severe_<X>_current for all nine studies (SR14, SR16).",
  "Few sources record stage per sample; extrapolation keeps severity codable for the patients whose severe_ever is 1 while dated grades (Spindelboeck onset stage and first-FMT grade; Jarosch biopsy grades when the real mapping exists) anchor the severe-onset day precisely where the source supports it.",
  "current",

  "2026-12-16",
  "Orberg Current_GVHD_Grade does NOT qualify as a dated sample-level grade; samples where it is active before the patient's recorded onset day are listed in the conflicts tibble, not used to date severity.",
  "Orberg any_severe_agvhd_current, severe_gut_agvhd_current, and the build's conflicts tibble (SR16).",
  "Within each patient Current_GVHD_Grade is constant across active samples (Regensburg codes 1 only in grade-1 patients and 2 only in the severe pool; Munich codes only 0/2), so it reflects the patient's overall grade or an active flag, not severity on the sample day. The conflicts tibble preserves the 16 samples where it disagrees with the patient's onset day for audit.",
  "current",

  "2026-12-16",
  "Spindelboeck first-FMT GVHD status is backfilled to every pre-FMT1 patient sample as a dated grade on that sample's day, then carried forward (LOCF) to every post-FMT1 sample.",
  "Spindelboeck severe outcomes (any_severe_agvhd_current, severe_gut_agvhd_current; and for severe_skin/liver where onset grade provides a dated stage).",
  "Supp. Table 1 gives overall grade IV at first FMT and lower-GI stage 2-4 at first FMT for every patient; FMT was given for refractory GVHD, so every patient sample is on or after GVHD onset (asserted). Backfilling and LOCF make the dated grade available for samples that have no explicit per-sample reading.",
  "current",

  "2026-12-16",
  "The baseline analysis dataset will drop the _current columns later; _current is retained in the harmonized output for sensitivity analyses only.",
  "Consumers of merged_metadata.tsv; the primary cohort builder.",
  "The _current columns depend on a definition (LOCF from onset) that is useful but not what every downstream analysis will want; keeping them available but not primary separates temporal reasoning from the baseline comparisons.",
  "current",

  "2026-12-16",
  "Spindelboeck any_skin_agvhd_current and any_liver_agvhd_current use the all-patient-samples-after-onset override (1 where the organ's _ever is 1, including NA-day samples).",
  "any_skin_agvhd_current, any_liver_agvhd_current; Spindelboeck.",
  "Every Spindelboeck patient sample was taken at or after the first FMT, which was given for steroid-refractory GVHD after onset. Under the previous standard-rule path, pre-FMT1 / NA-day samples of B/E/J (skin) and G/H (liver) were NA while their matching severe_<organ>_current values were 1 via dated-onset LOCF, breaking severe => any nesting (verification check 4, 44 rows: 20 skin + 24 liver). Extending the any_agvhd / any_gut override to skin / liver resolves the nesting.",
  "current",

  "2026-12-16",
  "Jarosch _current stays NA for every sample (including patients whose _ever is 0) until the authors' stool-to-run mapping replaces jarosch_stool_to_run_DUMMY.tsv; this exception to the _ever = 0 => _current = 0 nesting rule is accepted.",
  "All eight Jarosch _current outcomes.",
  "No sample-level signal is defensible while the stool-to-run mapping is DUMMY, so computing _current = 0 for ever = 0 patients would imply a sample-to-patient linkage we do not actually have. Verification check 4 reports 48 nesting violations on this path (any_agvhd 8, any_severe 10, any_gut 11, severe_gut 19); accepted until the real mapping arrives.",
  "current"
)

# -----------------------------------------------------------------------------
# 7. Compile workbook list and write. Sheet order: README, Decisions, 16 outcomes.
# -----------------------------------------------------------------------------

sheets <- c(list(README = readme, Decisions = decisions), outcome_sheets)

writexl::write_xlsx(sheets, OUT_XLSX)
cat("wrote: ", OUT_XLSX, "\n", sep = "")

# -----------------------------------------------------------------------------
# 8. Verify by reading every sheet back with readxl.
# -----------------------------------------------------------------------------

sheet_names <- readxl::excel_sheets(OUT_XLSX)
expected_order <- c("README", "Decisions", OUTCOMES)
stopifnot(identical(sheet_names, expected_order))
for (snm in sheet_names) {
  back <- readxl::read_excel(OUT_XLSX, sheet = snm)
  if (!snm %in% c("README", "Decisions")) {
    expected_rows <- 1L + length(STUDIES)  # ALL + 9 studies
    stopifnot(nrow(back) == expected_rows)
  }
}
stopifnot(nrow(readxl::read_excel(OUT_XLSX, sheet = "Decisions")) == nrow(decisions))
cat("verified: ", length(sheet_names), " sheets read back with readxl",
    " (order: README, Decisions, then 16 outcome sheets)\n", sep = "")

cat("\n=== Decisions sheet ===\n")
print(decisions, n = Inf, width = 10000)

# -----------------------------------------------------------------------------
# 9. Munich truncation and severe-onset source summaries.
# -----------------------------------------------------------------------------

cat("\n=== Munich truncation count (Orberg MUC samples with day < 21 in patients onset_day == 21) ===\n")
cat("  ", built$munich_truncation_count, "\n", sep = "")

cat("\n=== Severe-onset source counts (patients per study x severe outcome) ===\n")
sos <- built$severe_onset_sources %>%
  tidyr::pivot_longer(-c(study, person),
                      names_to = c("outcome", ".value"),
                      names_pattern = "(overall|gut|skin|liver)_(day|source)") %>%
  group_by(study, outcome, source) %>% summarise(n = dplyr::n(), .groups = "drop") %>%
  arrange(study, outcome, dplyr::desc(n))
print(sos, n = Inf)

cat("\nSTOP: dictionary written.\n")
