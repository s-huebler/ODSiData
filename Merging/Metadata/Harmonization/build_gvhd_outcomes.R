#!/usr/bin/env Rscript
#
# Merging/Metadata/Harmonization/build_gvhd_outcomes.R
#
# Builds the 16 acute-GVHD outcome columns from the harmonized metadata and the
# raw study tables, following the dictionary at
#   Merging/Metadata/Harmonization/outcomes_dictionary.xlsx
# which is the spec. Paper-derived patient-level values (Spindelboeck
# Supp. Table 1) live in gvhd_paper_derived.tsv in this folder; nothing is
# hard-coded here.
#
# Called from Merging/Metadata/Merging_Metadata.qmd. Exports:
#   gvhd_outcome_cols        - 16 column names in dictionary order
#   build_gvhd_outcomes(hm, raw) -> list(outcomes = <tibble>, conflicts = <tibble>)
#
# `hm` is result$metadata from harmonize_all(); `raw` is a named list of the
# raw study tables (artacho, damico, fujimoto, ingham, liu, vallet, jarosch,
# orberg, spindelboeck) as read in Merging_Metadata.qmd. The harmonizer's
# person crosswalk is read from Merging/person_crosswalk.tsv if present, else
# re-derived via harmonize_all when the caller supplies it. For the notebook
# flow we pass the crosswalk through via build_gvhd_outcomes's optional arg.

suppressPackageStartupMessages({
  library(dplyr)
  library(tibble)
  library(tidyr)
  library(readr)
  library(purrr)
  library(stringr)
})

# --- public: column order ----------------------------------------------------

gvhd_outcome_cols <- c(
  "any_agvhd_ever",            "any_severe_agvhd_ever",
  "any_gut_agvhd_ever",        "severe_gut_agvhd_ever",
  "any_skin_agvhd_ever",       "severe_skin_agvhd_ever",
  "any_liver_agvhd_ever",      "severe_liver_agvhd_ever",
  "any_agvhd_current",         "any_severe_agvhd_current",
  "any_gut_agvhd_current",     "severe_gut_agvhd_current",
  "any_skin_agvhd_current",    "severe_skin_agvhd_current",
  "any_liver_agvhd_current",   "severe_liver_agvhd_current"
)

OUTCOMES_EVER    <- gvhd_outcome_cols[1:8]
OUTCOMES_CURRENT <- gvhd_outcome_cols[9:16]

# --- shared helpers ----------------------------------------------------------

as_num <- function(x) suppressWarnings(as.numeric(x))

# Map a logical to "1"/"0"/NA preserving NA.
yn <- function(cond) {
  out <- rep(NA_character_, length(cond))
  out[!is.na(cond) &  cond] <- "1"
  out[!is.na(cond) & !cond] <- "0"
  out
}

# Dictionary shared rule SR7:
#   1 if any known grade/stage >= 2;
#   0 if agvhd=0 OR every recorded value < 2 AND nothing missing could be >= 2
#     (either the overall grade is known and < 2, or all three organ stages
#      are known and < 2);
#   NA otherwise.
severe_overall_vec <- function(ag, gr, gu, sk, lv,
                               has_grade, has_gut, has_skin, has_liver) {
  n <- length(ag)
  out <- rep(NA_character_, n)
  for (i in seq_len(n)) {
    if (is.na(ag[i])) next
    if (ag[i] == 0) { out[i] <- "0"; next }
    vals <- c()
    if (has_grade) vals <- c(vals, gr[i])
    if (has_gut)   vals <- c(vals, gu[i])
    if (has_skin)  vals <- c(vals, sk[i])
    if (has_liver) vals <- c(vals, lv[i])
    if (any(!is.na(vals) & vals >= 2)) { out[i] <- "1"; next }
    if (has_grade && !is.na(gr[i]) && gr[i] < 2) { out[i] <- "0"; next }
    if (has_gut && has_skin && has_liver &&
        !is.na(gu[i]) && !is.na(sk[i]) && !is.na(lv[i]) &&
        gu[i] < 2 && sk[i] < 2 && lv[i] < 2) { out[i] <- "0"; next }
  }
  out
}

# severe_<organ>_ever per the dictionary: uses only that organ's stage.
severe_organ_vec <- function(any_flag, stage) {
  dplyr::case_when(
    is.na(any_flag) ~ NA_character_,
    any_flag == 0   ~ "0",
    !is.na(stage) & stage >= 2 ~ "1",
    !is.na(stage) & stage <  2 ~ "0",
    TRUE ~ NA_character_
  )
}

# Shared rule SR13 base mask (rules 1 + 2): patient samples with a known
# transplant-relative sample day >= 0.
base_valid <- function(sample_source, sample_day) {
  !is.na(sample_source) & sample_source == "patient" &
    !is.na(sample_day)  & sample_day >= 0
}

# apply_onset_rule: rules 3 + 5 for studies with only an onset day.
#   rule 3: ever == "0" within base_ok -> "0"
#   rule 5: known onset_day and sample_day < onset_day -> "0"
#   everything else (post-/at-onset, missing onset_day): NA
apply_onset_rule <- function(base_ok, ever_val, sample_day, onset_day) {
  v <- rep(NA_character_, length(sample_day))
  r3 <- base_ok & !is.na(ever_val) & ever_val == "0"
  v[r3] <- "0"
  before <- base_ok & !r3 & !is.na(onset_day) & !is.na(sample_day) &
            sample_day < onset_day
  v[before] <- "0"
  v
}

# severe_current = "0" when the paired _current = "0", else NA. Used for
# studies with no per-sample stage.
severe_from_current <- function(any_current) {
  ifelse(!is.na(any_current) & any_current == "0", "0", NA_character_)
}

# --- paper-derived values ----------------------------------------------------

default_paper_derived_path <- function() {
  file.path(path.expand("~"), "Documents", "ODSi", "ODSiData",
            "Merging", "Metadata", "Harmonization", "gvhd_paper_derived.tsv")
}

read_paper_derived <- function(path = default_paper_derived_path()) {
  if (!file.exists(path)) {
    stop("Missing gvhd_paper_derived.tsv at ", path, call. = FALSE)
  }
  read_tsv(path, show_col_types = FALSE, name_repair = "minimal",
           col_types = cols(.default = "c"))
}

# Resolve a paper-derived field. The TSV `person` column holds the ORIGINAL
# patient identifier used in the paper (e.g. Spindelboeck "A"-"J"); the
# person_crosswalk maps that to the harmonized person label.
paper_values <- function(pd, crosswalk, study, field) {
  rows <- pd %>% filter(.data$study == !!study, .data$field == !!field)
  if (nrow(rows) == 0) {
    return(tibble::tibble(person = character(), value = character()))
  }
  cx <- crosswalk %>% filter(.data$study == !!study) %>%
    select(original_person, person)
  rows %>%
    rename(original_person = person) %>%
    left_join(cx, by = "original_person") %>%
    filter(!is.na(person)) %>%
    select(person, value)
}

# --- patient-level view: one row per harmonized (study, person) --------------

patient_frame <- function(hm) {
  hm %>%
    filter(sample_source == "patient", !is.na(person)) %>%
    distinct(study, person, .keep_all = TRUE) %>%
    transmute(
      study, person,
      agvhd            = as_num(agvhd),
      agvhd_grade      = as_num(agvhd_grade),
      gut_any          = as_num(gut_gvhd),
      gut_stage        = as_num(gut_gvhd_stage),
      skin_any         = as_num(skin_gvhd),
      skin_stage       = as_num(skin_gvhd_stage),
      liver_any        = as_num(liver_gvhd),
      liver_stage      = as_num(liver_gvhd_stage),
      agvhd_day        = as_num(agvhd_day_rel_transplant),
      gut_day          = as_num(gut_gvhd_day_rel_transplant),
      skin_day         = as_num(skin_gvhd_day_rel_transplant),
      liver_day        = as_num(liver_gvhd_day_rel_transplant)
    )
}

# --- shared _ever builder ---------------------------------------------------
# cfg$has_* flags describe which overall/organ signals a study records; the
# organ_mode controls how per-organ ever columns are formed:
#   "harmonized" - yn(<organ>_gvhd == 1)
#   "na"         - always NA (study records no organ breakdown)
# The "stage" column source controls severe_<organ>_ever:
#   "stage"      - severe_organ_vec(<organ>_gvhd, <organ>_gvhd_stage)
#   "na"         - always NA.

compute_ever_default <- function(patient, cfg) {
  n <- nrow(patient)
  out <- patient %>% select(study, person)
  # SR4: any_agvhd_ever = harmonized `agvhd` == 1 for every study on the
  # "harmonized" track (Artacho, DAmico, Fujimoto, Ingham, Jarosch, Liu,
  # Orberg, Vallet; dictionary any_agvhd_ever rows).
  out$any_agvhd_ever <- yn(patient$agvhd == 1)

  # SR7: severe_overall rule across whichever signals the study records.
  out$any_severe_agvhd_ever <- severe_overall_vec(
    patient$agvhd, patient$agvhd_grade,
    patient$gut_stage, patient$skin_stage, patient$liver_stage,
    cfg$has_grade, cfg$has_gut, cfg$has_skin, cfg$has_liver
  )

  organ <- function(any_mode, any_col) {
    if (any_mode == "harmonized") yn(any_col == 1)
    else rep(NA_character_, n)
  }
  severe <- function(mode, any_col, stage_col) {
    if (mode == "stage") severe_organ_vec(any_col, stage_col)
    else rep(NA_character_, n)
  }

  out$any_gut_agvhd_ever      <- organ(cfg$gut_ever_mode,   patient$gut_any)
  out$any_skin_agvhd_ever     <- organ(cfg$skin_ever_mode,  patient$skin_any)
  out$any_liver_agvhd_ever    <- organ(cfg$liver_ever_mode, patient$liver_any)
  out$severe_gut_agvhd_ever   <- severe(cfg$gut_sev_mode,   patient$gut_any,   patient$gut_stage)
  out$severe_skin_agvhd_ever  <- severe(cfg$skin_sev_mode,  patient$skin_any,  patient$skin_stage)
  out$severe_liver_agvhd_ever <- severe(cfg$liver_sev_mode, patient$liver_any, patient$liver_stage)
  out
}

# --- study input functions ---------------------------------------------------
# Each gvhd_inputs_<study>() returns a list:
#   patient:         tibble with one row per harmonized person for that study,
#                    carrying the severity inputs the dictionary names.
#   ever:            tibble (study, person, 8 _ever columns) with that study's
#                    _ever values already resolved via the shared helpers.
#   sample_extras:   optional tibble (`sample-id`, <sample-level signals>)
#                    joined to the sample view before _current is computed.
#   current_strategy: tag the _current builder dispatches on.

# Artacho
# Dictionary:
#   any_<outcome>_ever          <- harmonized `agvhd` / `gut_gvhd` / `skin_gvhd` /
#                                   `liver_gvhd` (LGI-only caveat on gut)
#   any_severe_agvhd_ever       <- severe_overall(.) with grade + gut + skin + liver
#   severe_<organ>_ever         <- severe_organ(., stage)
#   _current                    <- paper statement: every post-transplant patient
#                                   sample -> 0 (Decided 2026-12-16).
gvhd_inputs_artacho <- function(hm, raw, person_crosswalk, paper_derived) {
  pat <- patient_frame(hm) %>% filter(study == "Artacho")
  ever <- compute_ever_default(pat, list(
    has_grade = TRUE, has_gut = TRUE, has_skin = TRUE, has_liver = TRUE,
    gut_ever_mode = "harmonized", skin_ever_mode = "harmonized",
    liver_ever_mode = "harmonized",
    gut_sev_mode = "stage", skin_sev_mode = "stage", liver_sev_mode = "stage"
  ))
  list(patient = pat, ever = ever, sample_extras = NULL,
       current_strategy = "artacho_zero")
}

# DAmico
# Dictionary:
#   any_<outcome>_ever          <- harmonized `agvhd` / `gut_gvhd` / `skin_gvhd` /
#                                   `liver_gvhd`
#   any_severe_agvhd_ever       <- severe_overall(.) with organ stages only
#                                   (no overall grade recorded)
#   severe_<organ>_ever         <- severe_organ(., stage)
#   _current                    <- apply_onset_rule with harmonized onset day
#                                   (single shared onset day); severe_current
#                                   inherits from current (no per-sample stage).
gvhd_inputs_damico <- function(hm, raw, person_crosswalk, paper_derived) {
  pat <- patient_frame(hm) %>% filter(study == "DAmico")
  ever <- compute_ever_default(pat, list(
    has_grade = FALSE, has_gut = TRUE, has_skin = TRUE, has_liver = TRUE,
    gut_ever_mode = "harmonized", skin_ever_mode = "harmonized",
    liver_ever_mode = "harmonized",
    gut_sev_mode = "stage", skin_sev_mode = "stage", liver_sev_mode = "stage"
  ))
  list(patient = pat, ever = ever, sample_extras = NULL,
       current_strategy = "onset_arith")
}

# Fujimoto
# Dictionary:
#   any_<outcome>_ever          <- harmonized `agvhd` / `gut_gvhd` / `skin_gvhd` /
#                                   `liver_gvhd` (Supp. Table 2 Max stages)
#   any_severe_agvhd_ever       <- severe_overall(.) using Max grade + Max organ
#   severe_<organ>_ever         <- severe_organ(., Max stage)
#   _current                    <- apply_onset_rule with overall onset day
gvhd_inputs_fujimoto <- function(hm, raw, person_crosswalk, paper_derived) {
  pat <- patient_frame(hm) %>% filter(study == "Fujimoto")
  ever <- compute_ever_default(pat, list(
    has_grade = TRUE, has_gut = TRUE, has_skin = TRUE, has_liver = TRUE,
    gut_ever_mode = "harmonized", skin_ever_mode = "harmonized",
    liver_ever_mode = "harmonized",
    gut_sev_mode = "stage", skin_sev_mode = "stage", liver_sev_mode = "stage"
  ))
  list(patient = pat, ever = ever, sample_extras = NULL,
       current_strategy = "onset_arith")
}

# Ingham
# Dictionary:
#   any_agvhd_ever              <- harmonized `agvhd` (registry overall grade)
#   any_severe_agvhd_ever       <- grade >= 2 (overall grade only, no organ)
#   any_<organ>_ever / severe   <- NA (no organ breakdown in the source)
#   _current                    <- apply_onset_rule on overall agvhd_day
#                                   (overall only; organ _current all NA).
gvhd_inputs_ingham <- function(hm, raw, person_crosswalk, paper_derived) {
  pat <- patient_frame(hm) %>% filter(study == "Ingham")
  ever <- compute_ever_default(pat, list(
    has_grade = TRUE, has_gut = FALSE, has_skin = FALSE, has_liver = FALSE,
    gut_ever_mode = "na", skin_ever_mode = "na", liver_ever_mode = "na",
    gut_sev_mode = "na", skin_sev_mode = "na", liver_sev_mode = "na"
  ))
  list(patient = pat, ever = ever, sample_extras = NULL,
       current_strategy = "onset_overall_only")
}

# Jarosch
# Dictionary:
#   any_agvhd_ever / any_gut_agvhd_ever         <- harmonized `agvhd` / `gut_gvhd`
#                                                  (patient-max of `clinical GvHD
#                                                  total` / `clinical GvHD GI`)
#   any_severe_agvhd_ever / severe_gut_agvhd_ever <- severe_overall(.) with
#                                                    grade + gut; severe_organ for gut
#   any_<skin|liver>_ever / severe              <- NA (GI-only study)
#   _current                                    <- NA for all eight (DUMMY
#                                                   stool-to-run mapping;
#                                                   Decided 2026-12-16).
gvhd_inputs_jarosch <- function(hm, raw, person_crosswalk, paper_derived) {
  pat <- patient_frame(hm) %>% filter(study == "Jarosch")
  ever <- compute_ever_default(pat, list(
    has_grade = TRUE, has_gut = TRUE, has_skin = FALSE, has_liver = FALSE,
    gut_ever_mode = "harmonized", skin_ever_mode = "na", liver_ever_mode = "na",
    gut_sev_mode = "stage", skin_sev_mode = "na", liver_sev_mode = "na"
  ))
  list(patient = pat, ever = ever, sample_extras = NULL,
       current_strategy = "all_na")
}

# Liu
# Dictionary:
#   any_agvhd_ever / any_gut / any_skin / any_liver  <- harmonized (overall `agvhd`,
#                                                       gut/skin/liver from
#                                                       `agvhd_organ` tokens)
#   any_severe_agvhd_ever                              <- grade >= 2 (overall)
#   severe_<organ>_ever                                <- NA (Liu's _stage holds
#                                                       the overall grade, not organ)
#   _current                                           <- NA for all eight (every
#                                                       Liu sample is pre-conditioning
#                                                       by study design).
gvhd_inputs_liu <- function(hm, raw, person_crosswalk, paper_derived) {
  pat <- patient_frame(hm) %>% filter(study == "Liu")
  ever <- compute_ever_default(pat, list(
    has_grade = TRUE, has_gut = FALSE, has_skin = FALSE, has_liver = FALSE,
    gut_ever_mode = "harmonized", skin_ever_mode = "harmonized",
    liver_ever_mode = "harmonized",
    gut_sev_mode = "na", skin_sev_mode = "na", liver_sev_mode = "na"
  ))
  list(patient = pat, ever = ever, sample_extras = NULL,
       current_strategy = "all_na")
}

# Vallet
# Dictionary:
#   any_agvhd_ever              <- harmonized `agvhd` (source `agvhd == 1`)
#   any_severe_agvhd_ever       <- grade >= 2 (overall; `grad.agvhd`)
#   any_<organ>_ever / severe   <- NA (overall grade only)
#   _current                    <- apply_onset_rule on agvhd_day (= dat.agvhd - dat.hsct)
gvhd_inputs_vallet <- function(hm, raw, person_crosswalk, paper_derived) {
  pat <- patient_frame(hm) %>% filter(study == "Vallet")
  ever <- compute_ever_default(pat, list(
    has_grade = TRUE, has_gut = FALSE, has_skin = FALSE, has_liver = FALSE,
    gut_ever_mode = "na", skin_ever_mode = "na", liver_ever_mode = "na",
    gut_sev_mode = "na", skin_sev_mode = "na", liver_sev_mode = "na"
  ))
  list(patient = pat, ever = ever, sample_extras = NULL,
       current_strategy = "onset_overall_only")
}

# Orberg
# Dictionary:
#   any_agvhd_ever == any_gut_agvhd_ever    <- harmonized `agvhd` / `gut_gvhd`
#                                              (Orberg records GI only, so
#                                               any_agvhd mirrors gut_agvhd)
#   any_severe_agvhd_ever == severe_gut_ever <- `gut_gvhd_stage == 3`
#                                              (pooled grades 2-4; paper's
#                                               severe GI definition)
#   any_<skin|liver>_ever / severe          <- NA
#   _current (any)                          <- rule 3 (ever=0 -> 0) then rule 4:
#                                              raw `Current_GVHD_Grade` > 0 -> 1;
#                                              == 0 -> 0 (joined on sample-id).
#   _current (severe)                       <- Current_GVHD_Grade 0 -> 0;
#                                              active (>0) AND pat_gut_stage==1
#                                              -> 0 (grade-1 patient = nonsevere);
#                                              active AND pat_gut_stage==3 -> NA
#                                              (severe pool, per-sample severity
#                                               unknown). Rule 4 outranks rule 5:
#                                              a sample active before onset
#                                              keeps the direct status.
gvhd_inputs_orberg <- function(hm, raw, person_crosswalk, paper_derived) {
  pat <- patient_frame(hm) %>% filter(study == "Orberg")

  n <- nrow(pat)
  ever <- pat %>% select(study, person)
  ever$any_agvhd_ever <- yn(pat$agvhd == 1)
  ever$any_severe_agvhd_ever <- case_when(
    is.na(pat$agvhd) ~ NA_character_,
    pat$agvhd == 0 ~ "0",
    !is.na(pat$gut_stage) & pat$gut_stage == 3 ~ "1",
    !is.na(pat$gut_stage) & pat$gut_stage == 1 ~ "0",
    TRUE ~ NA_character_
  )
  ever$any_gut_agvhd_ever <- yn(pat$gut_any == 1)
  ever$severe_gut_agvhd_ever <- case_when(
    is.na(pat$gut_any) ~ NA_character_,
    pat$gut_any == 0 ~ "0",
    !is.na(pat$gut_stage) & pat$gut_stage == 3 ~ "1",
    !is.na(pat$gut_stage) & pat$gut_stage == 1 ~ "0",
    TRUE ~ NA_character_
  )
  ever$any_skin_agvhd_ever    <- rep(NA_character_, n)
  ever$severe_skin_agvhd_ever <- rep(NA_character_, n)
  ever$any_liver_agvhd_ever   <- rep(NA_character_, n)
  ever$severe_liver_agvhd_ever<- rep(NA_character_, n)

  # Sample-level: raw `Current_GVHD_Grade` joined on `sample-id` (source:
  # OrbergMO2024/Metadata/orbergMO_meta_qiime.tsv).
  # transmute()-shadowing gotcha: `Current_GVHD_Grade` is also a bare name;
  # the explicit transmute() here is safe because we only read, don't reuse.
  orberg_raw <- raw$orberg
  sample_extras <- orberg_raw %>%
    transmute(
      `sample-id`            = as.character(.data$`sample-id`),
      orberg_current_grade   = as_num(.data$`Current_GVHD_Grade`)
    )
  list(patient = pat, ever = ever, sample_extras = sample_extras,
       current_strategy = "orberg")
}

# Spindelboeck
# Dictionary:
#   any_agvhd_ever / any_gut_ever           <- every patient -> 1 (inclusion,
#                                              steroid-refractory intestinal aGVHD)
#   any_severe_agvhd_ever / severe_gut_ever <- every patient -> 1 (Supp. Table 1
#                                              grade IV at first FMT; lower-GI
#                                              2-4 at first FMT)
#   any_skin_ever                           <- raw `GVHD_Onset_Organ` contains
#                                              "skin" -> 1; else NA
#   severe_skin_ever                        <- onset organ contains "skin" AND
#                                              `GVHD_Onset_Grade` >= 2 -> 1; else NA
#   any_liver_ever / severe_liver_ever      <- symmetric with "liver"
#   _current any_agvhd / any_gut            <- responders with a discharge day
#                                              (A +119, B +95, G +215, H +564,
#                                               Supp. Table 1 Clinical response):
#                                              patient samples on or before the
#                                              discharge day -> 1; later -> NA.
#                                              NA sample days use Time "<N" upper
#                                              bound vs. discharge day.
#                                              Undischarged patients (C, D, E,
#                                              F, I, J): every patient sample -> 1.
#   _current severe (any/gut)               <- pre-FMT1 (sample_title has
#                                              "pre-treatment" or "pre-FMT1")
#                                              -> 1. Post-FMT1: 1 for
#                                              non-responders (C,E,F,I,J, NC or
#                                              n/a); NA for responders
#                                              (A,B,D,G,H, CR or PR).
#   _current skin / liver                    <- NA (no per-sample organ status)
gvhd_inputs_spindelboeck <- function(hm, raw, person_crosswalk, paper_derived) {
  pat <- patient_frame(hm) %>% filter(study == "Spindelboeck")
  n <- nrow(pat)

  # Patient-level onset organ / grade from the raw TSV (source columns
  # `GVHD_Onset_Organ`, `GVHD_Onset_Grade` live on the patient's row in
  # Spindelboek2021/Metadata/spindelboek_meta_qiime.tsv). Join via person
  # crosswalk because these are patient-level values.
  spind_raw <- raw$spindelboeck
  pat_map <- person_crosswalk %>%
    filter(study == "Spindelboeck") %>%
    select(person, original_person)
  # Collapse to one row per paper patient: some raw rows (e.g. donor rows that
  # carry the recipient's Patient letter) have NA GVHD_Onset_Organ / _Grade.
  # Take any non-NA onset reading as the patient's canonical onset row.
  spind_onset <- spind_raw %>%
    filter(!is.na(.data$Patient),
           !is.na(.data$GVHD_Onset_Organ) | !is.na(.data$GVHD_Onset_Grade)) %>%
    group_by(Patient) %>%
    summarise(
      onset_organ = tolower(first(.data$GVHD_Onset_Organ[!is.na(.data$GVHD_Onset_Organ)])),
      onset_grade = as_num(first(.data$GVHD_Onset_Grade[!is.na(.data$GVHD_Onset_Grade)])),
      .groups = "drop"
    ) %>%
    left_join(pat_map, by = c("Patient" = "original_person")) %>%
    filter(!is.na(person)) %>%
    select(person, onset_organ, onset_grade)
  onset <- tibble::tibble(person = pat$person) %>%
    left_join(spind_onset, by = "person")

  ever <- pat %>% select(study, person)
  # Every patient: inclusion rule.
  ever$any_agvhd_ever        <- rep("1", n)
  ever$any_severe_agvhd_ever <- rep("1", n)
  ever$any_gut_agvhd_ever    <- rep("1", n)
  ever$severe_gut_agvhd_ever <- rep("1", n)
  ever$any_skin_agvhd_ever   <- ifelse(
    !is.na(onset$onset_organ) & grepl("skin", onset$onset_organ),
    "1", NA_character_
  )
  ever$severe_skin_agvhd_ever <- ifelse(
    !is.na(onset$onset_organ) & grepl("skin", onset$onset_organ) &
      !is.na(onset$onset_grade) & onset$onset_grade >= 2,
    "1", NA_character_
  )
  ever$any_liver_agvhd_ever <- ifelse(
    !is.na(onset$onset_organ) & grepl("liver", onset$onset_organ),
    "1", NA_character_
  )
  ever$severe_liver_agvhd_ever <- ifelse(
    !is.na(onset$onset_organ) & grepl("liver", onset$onset_organ) &
      !is.na(onset$onset_grade) & onset$onset_grade >= 2,
    "1", NA_character_
  )

  # Sample-level signals from raw: `sample_title` and `Time` (sample-id level,
  # from Spindelboek2021/Metadata/spindelboek_meta_qiime.tsv).
  sample_extras <- spind_raw %>%
    transmute(
      `sample-id`           = as.character(.data$`sample-id`),
      spind_sample_title    = as.character(.data$sample_title),
      spind_time            = as.character(.data$Time)
    )

  # Paper-derived per-patient fields (Supp. Table 1 Clinical response).
  discharge <- paper_values(paper_derived, person_crosswalk,
                            "Spindelboeck", "discharge_day") %>%
    rename(discharge_day = value) %>%
    mutate(discharge_day = as_num(discharge_day))
  response <- paper_values(paper_derived, person_crosswalk,
                           "Spindelboeck", "clinical_response") %>%
    rename(clinical_response = value)

  # Attach discharge/response so the _current builder can join per-sample.
  attr(sample_extras, "spind_patient_fields") <-
    discharge %>% full_join(response, by = "person")

  list(patient = pat, ever = ever, sample_extras = sample_extras,
       current_strategy = "spindelboeck")
}

# --- shared _current builder --------------------------------------------------
# Per-strategy branch. `samples` already has every per-study patient-level
# input and extras joined.
#
# Strategies and their dictionary justification:
#   "artacho_zero"       - Artacho paper statement: every post-transplant
#                          patient sample -> 0 (Decided 2026-12-16).
#   "all_na"             - Liu (every sample pre-conditioning) and Jarosch
#                          (DUMMY stool-to-run mapping). All eight _current NA.
#   "onset_arith"        - DAmico, Fujimoto: apply_onset_rule for any_agvhd,
#                          any_gut, any_skin, any_liver; severe_* inherit from
#                          their _current via severe_from_current.
#   "onset_overall_only" - Ingham, Vallet: apply_onset_rule for any_agvhd only;
#                          severe_agvhd inherits from current; organ _current NA.
#   "orberg"             - Current_GVHD_Grade -> rule 4; severity rule above.
#   "spindelboeck"       - discharge-day / response-category rule above.

compute_current_for_study <- function(samples, strategy) {
  n <- nrow(samples)
  mk_na <- function() rep(NA_character_, n)
  out <- list(
    any_agvhd_current = mk_na(),       any_severe_agvhd_current = mk_na(),
    any_gut_agvhd_current = mk_na(),   severe_gut_agvhd_current  = mk_na(),
    any_skin_agvhd_current = mk_na(),  severe_skin_agvhd_current = mk_na(),
    any_liver_agvhd_current = mk_na(), severe_liver_agvhd_current = mk_na()
  )
  if (n == 0) return(tibble::as_tibble(out))

  base_ok <- base_valid(samples$sample_source, samples$sample_day_rel_transplant)

  if (strategy == "all_na") {
    # Liu + Jarosch: no _current values computed.
    return(tibble::as_tibble(out))
  }

  if (strategy == "artacho_zero") {
    # Dictionary: every post-transplant Artacho patient sample -> 0; pre-transplant
    # samples stay NA by rule 1. All eight columns receive the same value.
    for (nm in names(out)) {
      v <- rep(NA_character_, n)
      v[base_ok] <- "0"
      out[[nm]] <- v
    }
    return(tibble::as_tibble(out))
  }

  if (strategy == "onset_overall_only") {
    # Dictionary: apply_onset_rule on `agvhd_day_rel_transplant`; organ _current NA.
    out$any_agvhd_current <- apply_onset_rule(
      base_ok, samples$any_agvhd_ever,
      samples$sample_day_rel_transplant, samples$agvhd_day_rel_transplant
    )
    out$any_severe_agvhd_current <- severe_from_current(out$any_agvhd_current)
    return(tibble::as_tibble(out))
  }

  if (strategy == "onset_arith") {
    # Dictionary: apply_onset_rule per organ; severe inherits from current.
    out$any_agvhd_current <- apply_onset_rule(
      base_ok, samples$any_agvhd_ever,
      samples$sample_day_rel_transplant, samples$agvhd_day_rel_transplant
    )
    out$any_severe_agvhd_current  <- severe_from_current(out$any_agvhd_current)
    out$any_gut_agvhd_current <- apply_onset_rule(
      base_ok, samples$any_gut_agvhd_ever,
      samples$sample_day_rel_transplant, samples$gut_gvhd_day_rel_transplant
    )
    out$severe_gut_agvhd_current  <- severe_from_current(out$any_gut_agvhd_current)
    out$any_skin_agvhd_current <- apply_onset_rule(
      base_ok, samples$any_skin_agvhd_ever,
      samples$sample_day_rel_transplant, samples$skin_gvhd_day_rel_transplant
    )
    out$severe_skin_agvhd_current <- severe_from_current(out$any_skin_agvhd_current)
    out$any_liver_agvhd_current <- apply_onset_rule(
      base_ok, samples$any_liver_agvhd_ever,
      samples$sample_day_rel_transplant, samples$liver_gvhd_day_rel_transplant
    )
    out$severe_liver_agvhd_current <- severe_from_current(out$any_liver_agvhd_current)
    return(tibble::as_tibble(out))
  }

  if (strategy == "orberg") {
    # Dictionary: Orberg records GI only. any_agvhd_current == any_gut_agvhd_current.
    # Rule 3 (ever=="0" -> 0) then rule 4 on raw `Current_GVHD_Grade`:
    #   >0 -> 1; ==0 -> 0. Rule 4 outranks rule 5.
    cur <- samples$orberg_current_grade
    v_any <- rep(NA_character_, n)
    r3 <- base_ok & !is.na(samples$any_gut_agvhd_ever) &
          samples$any_gut_agvhd_ever == "0"
    v_any[r3] <- "0"
    direct <- base_ok & !r3 & !is.na(cur)
    v_any[direct & cur >  0] <- "1"
    v_any[direct & cur == 0] <- "0"

    # Severity: Current_GVHD_Grade 0 -> 0; active + pat_gut_stage==1 -> 0;
    # active + pat_gut_stage==3 -> NA (severe pool). Within-patient
    # Current_GVHD_Grade is constant across active samples, so it carries
    # the patient's overall grade, not per-sample severity.
    v_sev <- rep(NA_character_, n)
    active <- base_ok & !is.na(cur) & cur >  0
    inactive <- base_ok & !is.na(cur) & cur == 0
    v_sev[inactive] <- "0"
    v_sev[active & !is.na(samples$pat_gut_stage) & samples$pat_gut_stage == 1] <- "0"

    out$any_agvhd_current        <- v_any
    out$any_gut_agvhd_current    <- v_any
    out$any_severe_agvhd_current <- v_sev
    out$severe_gut_agvhd_current <- v_sev
    return(tibble::as_tibble(out))
  }

  if (strategy == "spindelboeck") {
    # Dictionary:
    # any_agvhd_current / any_gut_agvhd_current:
    #   With discharge day: known day <= discharge -> 1; known day > discharge -> NA;
    #     NA day with Time "<N" and N <= discharge -> 1; else NA.
    #   Without discharge day (C,D,E,F,I,J): every patient sample -> 1.
    # severe (any/gut):
    #   pre-FMT1 sample_title ("pre-treatment" or "pre-FMT1") -> 1.
    #   Post-FMT1: non-responders (C,E,F,I,J) -> 1; responders (A,B,D,G,H) -> NA.
    v_any <- rep(NA_character_, n)
    no_discharge <- base_ok & is.na(samples$discharge_day)
    v_any[no_discharge] <- "1"
    with_discharge <- base_ok & !is.na(samples$discharge_day)
    known_day <- with_discharge & !is.na(samples$sample_day_rel_transplant)
    v_any[known_day &
          samples$sample_day_rel_transplant <= samples$discharge_day] <- "1"
    # Parse upper bound from the raw `Time` "<N" strings.
    time_upper <- suppressWarnings(as.numeric(sub("^<", "", samples$spind_time)))
    unknown_day <- with_discharge & is.na(samples$sample_day_rel_transplant)
    v_any[unknown_day & !is.na(time_upper) & time_upper <= samples$discharge_day] <- "1"

    v_sev <- rep(NA_character_, n)
    pre_fmt1 <- base_ok & !is.na(samples$spind_sample_title) &
                grepl("pre-treatment|pre-FMT1(?!\\d)", samples$spind_sample_title,
                      perl = TRUE)
    v_sev[pre_fmt1] <- "1"
    post_fmt1_nonresp <- base_ok & !pre_fmt1 &
                        !is.na(samples$clinical_response) &
                        samples$clinical_response == "nonresponder"
    v_sev[post_fmt1_nonresp] <- "1"

    out$any_agvhd_current        <- v_any
    out$any_gut_agvhd_current    <- v_any
    out$any_severe_agvhd_current <- v_sev
    out$severe_gut_agvhd_current <- v_sev
    return(tibble::as_tibble(out))
  }

  stop("Unknown current_strategy: ", strategy, call. = FALSE)
}

# --- conflicts detector ------------------------------------------------------
# Dictionary caveats explicitly call out contradictions we should surface:
#   - organ stage >= 2 but overall `agvhd` == 0 (patient-level)
#   - Orberg sample active (Current_GVHD_Grade > 0) BEFORE patient's onset day
#     (rule 4 overrides rule 5; we flag the count for the caveat record).
#   - Any inconsistency where ever == 0 but a direct sample-level signal says active.
#   - Spindelboeck is coded 1 by inclusion, so no "agvhd 0 with stage" rows surface.

detect_conflicts <- function(hm, raw, person_crosswalk) {
  bind_rows(
    # Patient-level: organ stage >= 2 but overall agvhd == 0.
    patient_frame(hm) %>%
      filter(
        !is.na(agvhd), agvhd == 0,
        ((!is.na(gut_stage)   & gut_stage   >= 2) |
         (!is.na(skin_stage)  & skin_stage  >= 2) |
         (!is.na(liver_stage) & liver_stage >= 2))
      ) %>%
      transmute(
        study, person, scope = "patient", kind = "organ_stage_without_agvhd",
        detail = sprintf("agvhd=0 but gut=%s/skin=%s/liver=%s (stage)",
                         gut_stage, skin_stage, liver_stage)
      ),
    # Sample-level (Orberg): Current_GVHD_Grade > 0 but sample_day < agvhd_day.
    hm %>%
      filter(study == "Orberg") %>%
      transmute(
        `sample-id`, study, person,
        sample_day = as_num(sample_day_rel_transplant),
        onset_day  = as_num(agvhd_day_rel_transplant)
      ) %>%
      left_join(
        raw$orberg %>% transmute(
          `sample-id` = as.character(.data$`sample-id`),
          cur         = as_num(.data$`Current_GVHD_Grade`)
        ),
        by = "sample-id"
      ) %>%
      filter(
        !is.na(cur), cur > 0,
        !is.na(sample_day), !is.na(onset_day),
        sample_day < onset_day
      ) %>%
      transmute(
        study, person, scope = "sample", kind = "orberg_active_before_onset",
        detail = sprintf("sample-id=%s day=%g onset=%g cur=%g",
                         `sample-id`, sample_day, onset_day, cur)
      )
  )
}

# --- public builder ----------------------------------------------------------

STUDIES <- c("Artacho", "DAmico", "Fujimoto", "Ingham", "Jarosch",
             "Liu", "Orberg", "Spindelboeck", "Vallet")

STUDY_INPUT_FUN <- list(
  Artacho      = gvhd_inputs_artacho,
  DAmico       = gvhd_inputs_damico,
  Fujimoto     = gvhd_inputs_fujimoto,
  Ingham       = gvhd_inputs_ingham,
  Jarosch      = gvhd_inputs_jarosch,
  Liu          = gvhd_inputs_liu,
  Orberg       = gvhd_inputs_orberg,
  Spindelboeck = gvhd_inputs_spindelboeck,
  Vallet       = gvhd_inputs_vallet
)

build_gvhd_outcomes <- function(harmonized_meta, raw, person_crosswalk = NULL,
                                paper_derived_path = default_paper_derived_path()) {
  stopifnot(is.data.frame(harmonized_meta))
  needed_raw <- c("artacho", "damico", "fujimoto", "ingham", "liu",
                  "vallet", "jarosch", "orberg", "spindelboeck")
  missing_raw <- setdiff(needed_raw, names(raw))
  if (length(missing_raw) > 0) {
    stop("raw list is missing ", paste(missing_raw, collapse = ", "),
         call. = FALSE)
  }

  if (is.null(person_crosswalk)) {
    xw_path <- file.path(dirname(default_paper_derived_path()), "..", "..",
                         "person_crosswalk.tsv")
    if (file.exists(xw_path)) {
      person_crosswalk <- read_tsv(xw_path, show_col_types = FALSE,
                                   name_repair = "minimal")
    } else {
      stop("person_crosswalk not supplied and not found on disk at ", xw_path,
           call. = FALSE)
    }
  }

  paper_derived <- read_paper_derived(paper_derived_path)

  # Build per-study inputs and ever tibbles.
  inputs <- map(STUDIES, function(s) STUDY_INPUT_FUN[[s]](
    harmonized_meta, raw, person_crosswalk, paper_derived
  )) %>% set_names(STUDIES)

  ever_all <- map_dfr(inputs, "ever")

  # Patient-level stage slim view for severity branches (Orberg uses it).
  pat_slim <- patient_frame(harmonized_meta) %>%
    transmute(study, person,
              pat_agvhd_grade = agvhd_grade,
              pat_gut_stage   = gut_stage,
              pat_skin_stage  = skin_stage,
              pat_liver_stage = liver_stage)

  # Sample view, in the same row order as harmonized_meta.
  sample_view <- harmonized_meta %>%
    select(`sample-id`, study, person, sample_source,
           sample_day_rel_transplant,
           agvhd_day_rel_transplant, gut_gvhd_day_rel_transplant,
           skin_gvhd_day_rel_transplant, liver_gvhd_day_rel_transplant) %>%
    mutate(across(c(sample_day_rel_transplant,
                    agvhd_day_rel_transplant, gut_gvhd_day_rel_transplant,
                    skin_gvhd_day_rel_transplant, liver_gvhd_day_rel_transplant),
                  as_num)) %>%
    left_join(ever_all,  by = c("study", "person")) %>%
    left_join(pat_slim,  by = c("study", "person"))

  # Join per-study sample_extras onto sample_view.
  for (s in STUDIES) {
    sx <- inputs[[s]]$sample_extras
    if (is.null(sx)) next
    sample_view <- sample_view %>% left_join(sx, by = "sample-id")
    # Spindelboeck patient-level discharge / response come from an attribute.
    pf <- attr(sx, "spind_patient_fields")
    if (!is.null(pf)) {
      sample_view <- sample_view %>% left_join(pf, by = "person")
    }
  }

  # Preserve harmonized_meta row order.
  row_order <- harmonized_meta$`sample-id`
  stopifnot(identical(sample_view$`sample-id`, row_order))

  # Compute _current per study.
  current_cols <- OUTCOMES_CURRENT
  current_all <- tibble::as_tibble(
    setNames(replicate(length(current_cols), rep(NA_character_, nrow(sample_view)),
                       simplify = FALSE),
             current_cols)
  )
  for (s in STUDIES) {
    idx <- which(sample_view$study == s)
    if (length(idx) == 0) next
    piece <- compute_current_for_study(sample_view[idx, , drop = FALSE],
                                       inputs[[s]]$current_strategy)
    for (nm in current_cols) current_all[[nm]][idx] <- piece[[nm]]
  }

  # Assemble the outcomes tibble in the same row order as harmonized_meta.
  outcomes <- tibble::tibble(`sample-id` = harmonized_meta$`sample-id`)
  ever_by_sample <- sample_view %>% select(all_of(OUTCOMES_EVER))
  for (nm in OUTCOMES_EVER)    outcomes[[nm]] <- ever_by_sample[[nm]]
  for (nm in OUTCOMES_CURRENT) outcomes[[nm]] <- current_all[[nm]]

  # Reorder to dictionary order.
  outcomes <- outcomes %>% select(`sample-id`, all_of(gvhd_outcome_cols))

  conflicts <- detect_conflicts(harmonized_meta, raw, person_crosswalk)

  list(outcomes = outcomes, conflicts = conflicts)
}
