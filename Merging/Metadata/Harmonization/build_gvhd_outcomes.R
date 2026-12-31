#!/usr/bin/env Rscript
#
# Merging/Metadata/Harmonization/build_gvhd_outcomes.R
#
# Builds the 16 acute-GVHD outcome columns from the harmonized metadata and the
# raw study tables, following the dictionary at
#   Merging/Metadata/Harmonization/outcomes_dictionary.xlsx
# which is the spec. Called from Merging/Metadata/Merging_Metadata.qmd.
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
# any_X_current, for every sample, in this order:
#   1. Donor and control rows:                                   NA
#   2. Patient's any_X_ever == 0:                                0
#   3. Patient's any_X_ever is NA:                               NA
#   4. Sample collected before the onset day (incl. pre-HSCT):   0
#   5. Sample collected on or after the onset day:               1
#   6. any_X_ever == 1 but onset day unknown, or sample day
#      unknown with no bound placing it before/after onset:      NA
#
# severe_X_current uses dated grades where available, extrapolated otherwise.
# A patient's severe-onset day for X is the earliest dated day on which the
# relevant grade/stage is 2 or higher (overall grade II+ for severe_agvhd;
# that organ's stage 2+ for severe_<organ>). If no dated severe grade exists
# but severe_X_ever is 1, the severe-onset day is extrapolated to X's onset
# day. Then:
#   - severe_X_ever == 0:                                        0
#   - sample's own dated grade below 2 (after onset, before      0
#     severe-onset):
#   - sample < severe-onset day:                                 0
#   - sample >= severe-onset day:                                1
#   - severe_X_ever NA, or severe-onset day NA, or sample day
#     NA with no bound:                                          NA
#
# Dated-grade sources per the dictionary:
#   - Spindelboeck:  organ stage at onset (GVHD_Onset_Grade with
#                    GVHD_Onset_Organ at GVHD_Onset_Day) and the GVHD status
#                    recorded at the first FMT (overall grade IV for all ten;
#                    lower GI stage 2-4). Backfilled to every pre-FMT1
#                    patient sample as a dated grade on that sample's day
#                    and carried forward from first FMT.
#   - Jarosch:       clinical grades at each biopsy -- unused while the
#                    stool-to-run mapping is DUMMY.
#   - Orberg:        Current_GVHD_Grade does NOT qualify (within-patient
#                    constant across active samples; recorded in conflicts).
#   - Every other study: extrapolated (severe-onset = X's onset day when
#                    severe_X_ever == 1).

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

STUDIES <- c("Artacho", "DAmico", "Fujimoto", "Ingham", "Jarosch",
             "Liu", "Orberg", "Spindelboeck", "Vallet")

# --- small helpers -----------------------------------------------------------

as_num <- function(x) suppressWarnings(as.numeric(x))

# Logical -> "1"/"0"/NA with NA preserved.
yn <- function(cond) {
  out <- rep(NA_character_, length(cond))
  out[!is.na(cond) &  cond] <- "1"
  out[!is.na(cond) & !cond] <- "0"
  out
}

# --- _ever helpers (unchanged logic) -----------------------------------------
# Kept per the task: do not change the eight _ever columns or their rules.

# Dictionary shared rule SR7 for any_severe_ever.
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

compute_ever_default <- function(patient, cfg) {
  n <- nrow(patient)
  out <- patient %>% select(study, person)
  out$any_agvhd_ever <- yn(patient$agvhd == 1)
  out$any_severe_agvhd_ever <- severe_overall_vec(
    patient$agvhd, patient$agvhd_grade,
    patient$gut_stage, patient$skin_stage, patient$liver_stage,
    cfg$has_grade, cfg$has_gut, cfg$has_skin, cfg$has_liver
  )
  organ <- function(any_mode, any_col) {
    if (any_mode == "harmonized") yn(any_col == 1) else rep(NA_character_, n)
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

# --- shared _current helpers ------------------------------------------------
# any_current_core applies rules 1-6 of the redefined any_X_current.
#   sample_source, sample_day : per sample
#   ever_val                  : the patient's any_X_ever ("1"/"0"/NA), same length
#   onset_day                 : the patient's X onset day, same length
# NOTE: pre-transplant samples (sample_day < 0) are BEFORE onset by definition
# (rule 4), so they are coded 0 when ever == 1, not NA. Only donor/control
# rows are NA by rule 1.

any_current_core <- function(sample_source, sample_day, ever_val, onset_day) {
  is_patient <- !is.na(sample_source) & sample_source == "patient"
  v <- rep(NA_character_, length(sample_day))
  v[!is_patient] <- NA_character_                 # rule 1
  # rule 2: ever == 0  -> 0
  v[is_patient & !is.na(ever_val) & ever_val == "0"] <- "0"
  pos <- is_patient & !is.na(ever_val) & ever_val == "1"
  # rule 4: sample_day < onset_day -> 0
  before <- pos & !is.na(sample_day) & !is.na(onset_day) &
            sample_day <  onset_day
  v[before] <- "0"
  # rule 5: sample_day >= onset_day -> 1
  after  <- pos & !is.na(sample_day) & !is.na(onset_day) &
            sample_day >= onset_day
  v[after]  <- "1"
  # rule 3 (ever NA) and rule 6 (ever == 1 but day/onset unknown) -> NA (default)
  v
}

# severe_current_core applies the redefined severe_X_current rule.
#   sample_dated_grade : optional per-sample dated grade (NULL or numeric
#                        vector). Overrides the day comparison:
#                          dated_grade >= 2 -> 1
#                          dated_grade <  2 -> 0

severe_current_core <- function(sample_source, sample_day,
                                severe_ever, severe_onset_day,
                                sample_dated_grade = NULL) {
  is_patient <- !is.na(sample_source) & sample_source == "patient"
  v <- rep(NA_character_, length(sample_day))
  v[!is_patient] <- NA_character_
  v[is_patient & !is.na(severe_ever) & severe_ever == "0"] <- "0"
  pos <- is_patient & !is.na(severe_ever) & severe_ever == "1"
  before <- pos & !is.na(sample_day) & !is.na(severe_onset_day) &
            sample_day <  severe_onset_day
  v[before] <- "0"
  after  <- pos & !is.na(sample_day) & !is.na(severe_onset_day) &
            sample_day >= severe_onset_day
  v[after]  <- "1"
  if (!is.null(sample_dated_grade)) {
    # A dated grade on this sample overrides the day comparison.
    v[pos & !is.na(sample_dated_grade) & sample_dated_grade >= 2] <- "1"
    v[pos & !is.na(sample_dated_grade) & sample_dated_grade <  2] <- "0"
  }
  v
}

# severe_onset_extrapolate returns, per patient, the extrapolated severe-onset
# day when no dated severe grade exists: X's onset day if severe_X_ever == 1,
# else NA.

severe_onset_extrapolate <- function(severe_ever, onset_day) {
  dplyr::if_else(!is.na(severe_ever) & severe_ever == "1", onset_day, NA_real_)
}

# --- Spindelboeck paper-derived constant ------------------------------------
# Supp. Table 1 (Spindelboeck 2021) records overall grade IV for every patient
# at the first FMT. 4 on the Glucksberg I-IV scale. Spindelboeck is the only
# study that needs a paper-sourced constant here; the dictionary carries no
# other paper-derived values for the _current columns.

SPIND_FIRST_FMT_OVERALL_GRADE <- 4L

# --- study input functions --------------------------------------------------
# Each gvhd_inputs_<study>() returns a list with:
#   patient              : one row per harmonized person for that study, with
#                          the severity inputs and per-outcome onset days.
#   ever                 : tibble (study, person, 8 _ever columns).
#   severe_onset         : tibble (study, person, overall/gut/skin/liver
#                          severe-onset day + source tag).
#   sample_extras        : optional tibble (`sample-id`, sample-level signals
#                          joined before _current is computed).
#   current_strategy     : tag the _current builder dispatches on.
# Comments cite the dictionary rule and the source column at the point of use.

# -- Artacho ----------------------------------------------------------------
# Dictionary:
#   _ever   from harmonized `agvhd`, `gut_gvhd`, `skin_gvhd`, `liver_gvhd` and
#           their stages (severe_overall uses all four).
#   _current paper statement: Artacho Results "All samples were collected
#            before GVHD development"; Discussion "were always collected
#            before GVHD development". Every patient sample, pre-transplant
#            included, is 0 for all eight _current outcomes. No onset days
#            in the source.
gvhd_inputs_artacho <- function(hm, raw, person_crosswalk) {
  pat <- patient_frame(hm) %>% filter(study == "Artacho")
  ever <- compute_ever_default(pat, list(
    has_grade = TRUE, has_gut = TRUE, has_skin = TRUE, has_liver = TRUE,
    gut_ever_mode = "harmonized", skin_ever_mode = "harmonized",
    liver_ever_mode = "harmonized",
    gut_sev_mode = "stage", skin_sev_mode = "stage", liver_sev_mode = "stage"
  ))
  list(
    patient = pat, ever = ever,
    severe_onset = severe_onset_blank(pat$study, pat$person,
                                      overall_source = "study_override",
                                      gut_source     = "study_override",
                                      skin_source    = "study_override",
                                      liver_source   = "study_override"),
    sample_extras = NULL, current_strategy = "artacho_zero"
  )
}

# -- DAmico ------------------------------------------------------------------
# Dictionary:
#   _ever   harmonized `gut_gvhd`, `skin_gvhd`, `liver_gvhd` (`AGVHD = +`) and
#           their stages at onset; no overall grade recorded.
#   _current organ onset days (all three equal to the single shared
#            `gvhd_day` in Table S2); severity extrapolated.
#   Caveat   overall onset copied onto every involved organ, so a sample
#            between overall onset and an organ's true onset is coded 1.
gvhd_inputs_damico <- function(hm, raw, person_crosswalk) {
  pat <- patient_frame(hm) %>% filter(study == "DAmico")
  ever <- compute_ever_default(pat, list(
    has_grade = FALSE, has_gut = TRUE, has_skin = TRUE, has_liver = TRUE,
    gut_ever_mode = "harmonized", skin_ever_mode = "harmonized",
    liver_ever_mode = "harmonized",
    gut_sev_mode = "stage", skin_sev_mode = "stage", liver_sev_mode = "stage"
  ))
  list(
    patient = pat, ever = ever,
    severe_onset = severe_onset_extrapolate_all(ever, pat),
    sample_extras = NULL, current_strategy = "default"
  )
}

# -- Fujimoto ----------------------------------------------------------------
# Dictionary: same shape as DAmico. Onset days per harmonized agvhd_day /
# <organ>_gvhd_day_rel_transplant; organ onset copied from overall onset
# (same caveat).
gvhd_inputs_fujimoto <- function(hm, raw, person_crosswalk) {
  pat <- patient_frame(hm) %>% filter(study == "Fujimoto")
  ever <- compute_ever_default(pat, list(
    has_grade = TRUE, has_gut = TRUE, has_skin = TRUE, has_liver = TRUE,
    gut_ever_mode = "harmonized", skin_ever_mode = "harmonized",
    liver_ever_mode = "harmonized",
    gut_sev_mode = "stage", skin_sev_mode = "stage", liver_sev_mode = "stage"
  ))
  list(
    patient = pat, ever = ever,
    severe_onset = severe_onset_extrapolate_all(ever, pat),
    sample_extras = NULL, current_strategy = "default"
  )
}

# -- Ingham ------------------------------------------------------------------
# Dictionary:
#   _ever   overall grade only (registry); organ _ever NA.
#   _current any_agvhd_current from harmonized agvhd_day; organ _current NA.
#   severe_agvhd_current extrapolated from overall grade; organ severe NA.
gvhd_inputs_ingham <- function(hm, raw, person_crosswalk) {
  pat <- patient_frame(hm) %>% filter(study == "Ingham")
  ever <- compute_ever_default(pat, list(
    has_grade = TRUE, has_gut = FALSE, has_skin = FALSE, has_liver = FALSE,
    gut_ever_mode = "na", skin_ever_mode = "na", liver_ever_mode = "na",
    gut_sev_mode = "na", skin_sev_mode = "na", liver_sev_mode = "na"
  ))
  list(
    patient = pat, ever = ever,
    severe_onset = severe_onset_extrapolate_all(ever, pat),
    sample_extras = NULL, current_strategy = "default"
  )
}

# -- Jarosch -----------------------------------------------------------------
# Dictionary:
#   _ever   harmonized `clinical GvHD total` / `clinical GvHD GI` patient max;
#           skin/liver _ever NA.
#   _current all eight NA until the authors' stool-to-run mapping replaces
#            Jarosch2023/Metadata/jarosch_stool_to_run_DUMMY.tsv. Do NOT
#            compute provisional values from the DUMMY mapping.
gvhd_inputs_jarosch <- function(hm, raw, person_crosswalk) {
  pat <- patient_frame(hm) %>% filter(study == "Jarosch")
  ever <- compute_ever_default(pat, list(
    has_grade = TRUE, has_gut = TRUE, has_skin = FALSE, has_liver = FALSE,
    gut_ever_mode = "harmonized", skin_ever_mode = "na", liver_ever_mode = "na",
    gut_sev_mode = "stage", skin_sev_mode = "na", liver_sev_mode = "na"
  ))
  list(
    patient = pat, ever = ever,
    severe_onset = severe_onset_blank(pat$study, pat$person,
                                      overall_source = "DUMMY_mapping",
                                      gut_source     = "DUMMY_mapping",
                                      skin_source    = NA_character_,
                                      liver_source   = NA_character_),
    sample_extras = NULL, current_strategy = "all_na"
  )
}

# -- Liu ---------------------------------------------------------------------
# Dictionary:
#   _ever   harmonized `agvhd` and organ tokens; overall grade used for
#           severe_agvhd (no organ severity in Liu).
#   _current every Liu sample is pre-conditioning (study design). Rule 4
#            codes recipient samples as 0 (pre-transplant -> before onset).
#            Donors remain NA.
gvhd_inputs_liu <- function(hm, raw, person_crosswalk) {
  pat <- patient_frame(hm) %>% filter(study == "Liu")
  ever <- compute_ever_default(pat, list(
    has_grade = TRUE, has_gut = FALSE, has_skin = FALSE, has_liver = FALSE,
    gut_ever_mode = "harmonized", skin_ever_mode = "harmonized",
    liver_ever_mode = "harmonized",
    gut_sev_mode = "na", skin_sev_mode = "na", liver_sev_mode = "na"
  ))
  list(
    patient = pat, ever = ever,
    severe_onset = severe_onset_blank(pat$study, pat$person,
                                      overall_source = "study_override",
                                      gut_source     = "study_override",
                                      skin_source    = "study_override",
                                      liver_source   = "study_override"),
    sample_extras = NULL, current_strategy = "liu_recipient_zero"
  )
}

# -- Vallet ------------------------------------------------------------------
# Dictionary: overall grade only. Organ _ever NA; organ _current NA.
gvhd_inputs_vallet <- function(hm, raw, person_crosswalk) {
  pat <- patient_frame(hm) %>% filter(study == "Vallet")
  ever <- compute_ever_default(pat, list(
    has_grade = TRUE, has_gut = FALSE, has_skin = FALSE, has_liver = FALSE,
    gut_ever_mode = "na", skin_ever_mode = "na", liver_ever_mode = "na",
    gut_sev_mode = "na", skin_sev_mode = "na", liver_sev_mode = "na"
  ))
  list(
    patient = pat, ever = ever,
    severe_onset = severe_onset_extrapolate_all(ever, pat),
    sample_extras = NULL, current_strategy = "default"
  )
}

# -- Orberg ------------------------------------------------------------------
# Dictionary:
#   _ever   harmonized `agvhd` / `gut_gvhd` (GI only; any_agvhd mirrors
#           any_gut). any_severe_agvhd_ever / severe_gut_ever use
#           `gut_gvhd_stage == 3` (pooled grades 2-4). Skin/liver NA.
#   _current any_: patient onset day = harmonized `agvhd_day_rel_transplant`
#           (equal to `gut_gvhd_day_rel_transplant` here). POST samples have
#           raw Day = "35+" / NA sample_day but were taken on or after day
#           35: code 1 when onset_day <= 35, NA when later or unknown.
#   _current severe: extrapolated (no dated grade qualifies; Current_GVHD_Grade
#           is a patient-level constant across active samples and goes to
#           the conflicts tibble only).
#   Caveat   Munich onset days before day 21 were landmark-truncated to day
#           21 in the paper data; Munich samples with day < 21 in patients
#           whose onset day is exactly 21 are coded 0 instead of 1. The
#           count is reported.
gvhd_inputs_orberg <- function(hm, raw, person_crosswalk) {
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

  # Sample-level POST flag from the raw `Day` column
  # (OrbergMO2024/Metadata/orbergMO_meta_qiime.tsv). "35+" = taken on or
  # after day 35; day NA in the harmonized output.
  orberg_raw <- raw$orberg
  sample_extras <- orberg_raw %>%
    transmute(
      `sample-id`         = as.character(.data$`sample-id`),
      orberg_post_35      = !is.na(.data$Day) & .data$Day == "35+",
      orberg_center       = as.character(.data$Center)
    )

  # severe-onset day: extrapolate from onset_day where severe_ever == 1.
  sev_onset <- tibble::tibble(
    study = "Orberg", person = pat$person,
    overall_day    = severe_onset_extrapolate(ever$any_severe_agvhd_ever, pat$agvhd_day),
    overall_source = if_else(!is.na(ever$any_severe_agvhd_ever) &
                               ever$any_severe_agvhd_ever == "1",
                             "extrapolated", NA_character_),
    gut_day        = severe_onset_extrapolate(ever$severe_gut_agvhd_ever, pat$agvhd_day),
    gut_source     = if_else(!is.na(ever$severe_gut_agvhd_ever) &
                               ever$severe_gut_agvhd_ever == "1",
                             "extrapolated", NA_character_),
    skin_day       = NA_real_, skin_source = NA_character_,
    liver_day      = NA_real_, liver_source = NA_character_
  )

  list(
    patient = pat, ever = ever,
    severe_onset = sev_onset,
    sample_extras = sample_extras, current_strategy = "orberg"
  )
}

# -- Spindelboeck ------------------------------------------------------------
# Dictionary:
#   _ever   every patient any_agvhd_ever = any_gut_ever = any_severe_agvhd =
#           severe_gut = 1 (inclusion; Supp. Table 1 overall grade IV and
#           lower GI stage 2-4 at first FMT). Skin/liver _ever from raw
#           GVHD_Onset_Organ containing "skin"/"liver" and
#           `GVHD_Onset_Grade` for severe_<organ>_ever.
#   _current every patient sample is on or after GVHD onset (FMT was given
#           for refractory GVHD). Assertion checked. any_agvhd_current and
#           any_gut_agvhd_current = 1 for every patient sample, including
#           samples whose day is NA. Severity uses dated grades:
#             * onset grade at GVHD_Onset_Day (if organ matches and grade >= 2)
#             * first-FMT grade at first_fmt_day
#             * backfilled to every pre-FMT1 patient sample as a dated grade
#               on that sample's day
#           and extrapolates from onset day only for the organ severe
#           outcomes where no first-FMT stage is recorded (skin, liver).
#   FMT donor stools are donor rows (NA).
gvhd_inputs_spindelboeck <- function(hm, raw, person_crosswalk) {
  pat <- patient_frame(hm) %>% filter(study == "Spindelboeck")
  n <- nrow(pat)

  spind_raw <- raw$spindelboeck
  pat_map <- person_crosswalk %>%
    filter(study == "Spindelboeck") %>%
    select(person, original_person)

  # Collapse to one patient-level row from the raw TSV. Donor rows that carry
  # the recipient's Patient letter have NA onset fields, so take the first
  # non-NA reading per Patient.
  raw_patient <- spind_raw %>%
    filter(!is.na(.data$Patient)) %>%
    group_by(.data$Patient) %>%
    summarise(
      onset_day            = as_num(dplyr::first(.data$GVHD_Onset_Day[!is.na(.data$GVHD_Onset_Day)])),
      onset_organ          = tolower(dplyr::first(.data$GVHD_Onset_Organ[!is.na(.data$GVHD_Onset_Organ)])),
      onset_grade          = as_num(dplyr::first(.data$GVHD_Onset_Grade[!is.na(.data$GVHD_Onset_Grade)])),
      # `gut_gvhd_grade` is the lower GI stage at the first FMT (per the
      # Spindelboeck data dictionary; not at onset).
      first_fmt_gut_stage  = as_num(dplyr::first(.data$gut_gvhd_grade[!is.na(.data$gut_gvhd_grade)])),
      # `fmt_cycle_day` is the day of each sample's FMT cycle. The smallest
      # value per patient is the first-FMT day.
      first_fmt_day        = suppressWarnings(min(as_num(
                                .data$fmt_cycle_day[!is.na(.data$fmt_cycle_day)]),
                                na.rm = TRUE)),
      .groups = "drop"
    ) %>%
    left_join(pat_map, by = c("Patient" = "original_person")) %>%
    filter(!is.na(person))
  raw_patient$first_fmt_day[is.infinite(raw_patient$first_fmt_day)] <- NA_real_

  # Attach raw per-patient fields to the harmonized patient frame.
  pat <- pat %>% left_join(
    raw_patient %>% select(person, onset_day, onset_organ, onset_grade,
                           first_fmt_gut_stage, first_fmt_day),
    by = "person"
  )

  ever <- pat %>% select(study, person)
  ever$any_agvhd_ever        <- rep("1", n)   # inclusion
  ever$any_severe_agvhd_ever <- rep("1", n)   # Supp. Table 1 grade IV
  ever$any_gut_agvhd_ever    <- rep("1", n)
  ever$severe_gut_agvhd_ever <- rep("1", n)
  onset_has_skin  <- !is.na(pat$onset_organ) & grepl("skin",  pat$onset_organ)
  onset_has_liver <- !is.na(pat$onset_organ) & grepl("liver", pat$onset_organ)
  ever$any_skin_agvhd_ever   <- ifelse(onset_has_skin, "1", NA_character_)
  ever$severe_skin_agvhd_ever <- ifelse(
    onset_has_skin & !is.na(pat$onset_grade) & pat$onset_grade >= 2,
    "1", NA_character_
  )
  ever$any_liver_agvhd_ever   <- ifelse(onset_has_liver, "1", NA_character_)
  ever$severe_liver_agvhd_ever <- ifelse(
    onset_has_liver & !is.na(pat$onset_grade) & pat$onset_grade >= 2,
    "1", NA_character_
  )

  # Per-patient severe-onset days and sources.
  #
  # severe_agvhd: onset day if onset_grade >= 2 (dated at onset for ANY organ
  #               >= 2); else first_fmt_day (overall grade IV; always 4 per
  #               Supp. Table 1).
  # severe_gut:   onset day if onset_grade >= 2 AND onset_organ includes any
  #               GI segment; else first_fmt_day IF first_fmt_gut_stage >= 2.
  # severe_skin:  onset day if onset_organ includes skin AND onset_grade >= 2;
  #               else NA (no first-FMT skin stage in source).
  # severe_liver: analogous.
  onset_overall_dated <- !is.na(pat$onset_grade) & pat$onset_grade >= 2
  onset_gut_dated     <- onset_overall_dated &
                        !is.na(pat$onset_organ) & grepl("gut", pat$onset_organ)
  onset_skin_dated    <- onset_overall_dated & onset_has_skin
  onset_liver_dated   <- onset_overall_dated & onset_has_liver
  first_fmt_overall_dated <- !is.na(pat$first_fmt_day)  # grade IV always >= 2
  first_fmt_gut_dated     <- !is.na(pat$first_fmt_day) &
                             !is.na(pat$first_fmt_gut_stage) &
                             pat$first_fmt_gut_stage >= 2

  sev_overall_day <- dplyr::case_when(
    onset_overall_dated                           ~ pat$onset_day,
    first_fmt_overall_dated                       ~ pat$first_fmt_day,
    TRUE                                          ~ NA_real_
  )
  sev_overall_source <- dplyr::case_when(
    onset_overall_dated                           ~ "dated_at_onset",
    first_fmt_overall_dated                       ~ "dated_at_first_fmt",
    TRUE                                          ~ NA_character_
  )
  sev_gut_day <- dplyr::case_when(
    onset_gut_dated                               ~ pat$onset_day,
    first_fmt_gut_dated                           ~ pat$first_fmt_day,
    TRUE                                          ~ NA_real_
  )
  sev_gut_source <- dplyr::case_when(
    onset_gut_dated                               ~ "dated_at_onset",
    first_fmt_gut_dated                           ~ "dated_at_first_fmt",
    TRUE                                          ~ NA_character_
  )
  sev_skin_day <- dplyr::case_when(
    onset_skin_dated                              ~ pat$onset_day,
    TRUE                                          ~ NA_real_
  )
  sev_skin_source <- dplyr::case_when(
    onset_skin_dated                              ~ "dated_at_onset",
    TRUE                                          ~ NA_character_
  )
  sev_liver_day <- dplyr::case_when(
    onset_liver_dated                             ~ pat$onset_day,
    TRUE                                          ~ NA_real_
  )
  sev_liver_source <- dplyr::case_when(
    onset_liver_dated                             ~ "dated_at_onset",
    TRUE                                          ~ NA_character_
  )

  sev_onset <- tibble::tibble(
    study = "Spindelboeck", person = pat$person,
    overall_day = sev_overall_day, overall_source = sev_overall_source,
    gut_day     = sev_gut_day,     gut_source     = sev_gut_source,
    skin_day    = sev_skin_day,    skin_source    = sev_skin_source,
    liver_day   = sev_liver_day,   liver_source   = sev_liver_source
  )

  # Sample-level signals.
  #   sample_title:        for identifying pre-FMT1 samples (pre-treatment or
  #                        pre-FMT1); all other sample titles are post-FMT1.
  #   Time:                parse "<N" upper bound for NA-day samples.
  #   dated_grade_<outcome>: first-FMT grade carried to every patient sample.
  #     On pre-FMT1 samples this is the backfill explicitly named in the
  #     dictionary ("treating them as dated grades measured on those
  #     samples"). On post-FMT1 samples it is LOCF from the first FMT
  #     ("carry them forward from there"). For skin/liver the dated grade
  #     is the onset stage, carried forward to every patient sample of a
  #     patient whose onset organ includes that organ.
  is_pre_fmt1 <- !is.na(spind_raw$sample_title) &
    grepl("pre-treatment|pre-FMT1($|[^0-9])", spind_raw$sample_title,
          ignore.case = TRUE, perl = TRUE)
  first_fmt_gut_lookup   <- setNames(pat$first_fmt_gut_stage, pat$person)
  onset_grade_lookup     <- setNames(pat$onset_grade,          pat$person)
  onset_organ_lookup     <- setNames(pat$onset_organ,          pat$person)
  row_person <- pat_map$person[match(spind_raw$Patient, pat_map$original_person)]
  row_first_fmt_gut <- first_fmt_gut_lookup[row_person]
  row_onset_grade   <- onset_grade_lookup[row_person]
  row_onset_organ   <- onset_organ_lookup[row_person]
  is_patient_row <- !is.na(row_person) &
    (!is.na(spind_raw$sample_type) & spind_raw$sample_type == "patient")

  sample_extras <- tibble::tibble(
    `sample-id`               = as.character(spind_raw$`sample-id`),
    spind_sample_title        = as.character(spind_raw$sample_title),
    spind_time_upper          = suppressWarnings(as.numeric(
                                   sub("^<", "", as.character(spind_raw$Time)))),
    spind_pre_fmt1            = is_pre_fmt1,
    spind_dated_overall       = ifelse(is_patient_row,
                                       SPIND_FIRST_FMT_OVERALL_GRADE, NA_real_),
    spind_dated_gut           = ifelse(is_patient_row,
                                       as.numeric(row_first_fmt_gut), NA_real_),
    spind_dated_skin          = ifelse(is_patient_row &
                                        !is.na(row_onset_organ) &
                                        grepl("skin", row_onset_organ),
                                       as.numeric(row_onset_grade), NA_real_),
    spind_dated_liver         = ifelse(is_patient_row &
                                        !is.na(row_onset_organ) &
                                        grepl("liver", row_onset_organ),
                                       as.numeric(row_onset_grade), NA_real_)
  )

  list(
    patient = pat, ever = ever,
    severe_onset = sev_onset,
    sample_extras = sample_extras, current_strategy = "spindelboeck"
  )
}

# severe_onset_blank: helper for studies that override the _current rule.
severe_onset_blank <- function(study, person,
                               overall_source = NA_character_,
                               gut_source     = NA_character_,
                               skin_source    = NA_character_,
                               liver_source   = NA_character_) {
  n <- length(person)
  tibble::tibble(
    study = study, person = person,
    overall_day = rep(NA_real_, n), overall_source = rep(overall_source, n),
    gut_day     = rep(NA_real_, n), gut_source     = rep(gut_source,     n),
    skin_day    = rep(NA_real_, n), skin_source    = rep(skin_source,    n),
    liver_day   = rep(NA_real_, n), liver_source   = rep(liver_source,   n)
  )
}

# severe_onset_extrapolate_all: for studies that fall under the "default"
# current strategy. Extrapolates the severe-onset day to X's onset day
# wherever severe_X_ever == 1.
severe_onset_extrapolate_all <- function(ever, pat) {
  tibble::tibble(
    study = pat$study, person = pat$person,
    overall_day    = severe_onset_extrapolate(ever$any_severe_agvhd_ever, pat$agvhd_day),
    overall_source = if_else(!is.na(ever$any_severe_agvhd_ever) &
                               ever$any_severe_agvhd_ever == "1",
                             "extrapolated", NA_character_),
    gut_day        = severe_onset_extrapolate(ever$severe_gut_agvhd_ever, pat$gut_day),
    gut_source     = if_else(!is.na(ever$severe_gut_agvhd_ever) &
                               ever$severe_gut_agvhd_ever == "1",
                             "extrapolated", NA_character_),
    skin_day       = severe_onset_extrapolate(ever$severe_skin_agvhd_ever, pat$skin_day),
    skin_source    = if_else(!is.na(ever$severe_skin_agvhd_ever) &
                               ever$severe_skin_agvhd_ever == "1",
                             "extrapolated", NA_character_),
    liver_day      = severe_onset_extrapolate(ever$severe_liver_agvhd_ever, pat$liver_day),
    liver_source   = if_else(!is.na(ever$severe_liver_agvhd_ever) &
                               ever$severe_liver_agvhd_ever == "1",
                             "extrapolated", NA_character_)
  )
}

# --- per-study _current builders --------------------------------------------
# `samples` is the sample view sliced to one study, with per-outcome onset
# days, ever columns, severe-onset days and any sample_extras joined.

compute_current_default <- function(samples) {
  n <- nrow(samples)
  mk_na <- function() rep(NA_character_, n)
  out <- list(
    any_agvhd_current       = any_current_core(samples$sample_source,
                                               samples$sample_day_rel_transplant,
                                               samples$any_agvhd_ever,
                                               samples$agvhd_day_rel_transplant),
    any_severe_agvhd_current= severe_current_core(samples$sample_source,
                                                  samples$sample_day_rel_transplant,
                                                  samples$any_severe_agvhd_ever,
                                                  samples$sev_overall_day),
    any_gut_agvhd_current   = any_current_core(samples$sample_source,
                                               samples$sample_day_rel_transplant,
                                               samples$any_gut_agvhd_ever,
                                               samples$gut_gvhd_day_rel_transplant),
    severe_gut_agvhd_current= severe_current_core(samples$sample_source,
                                                  samples$sample_day_rel_transplant,
                                                  samples$severe_gut_agvhd_ever,
                                                  samples$sev_gut_day),
    any_skin_agvhd_current  = any_current_core(samples$sample_source,
                                               samples$sample_day_rel_transplant,
                                               samples$any_skin_agvhd_ever,
                                               samples$skin_gvhd_day_rel_transplant),
    severe_skin_agvhd_current= severe_current_core(samples$sample_source,
                                                   samples$sample_day_rel_transplant,
                                                   samples$severe_skin_agvhd_ever,
                                                   samples$sev_skin_day),
    any_liver_agvhd_current = any_current_core(samples$sample_source,
                                               samples$sample_day_rel_transplant,
                                               samples$any_liver_agvhd_ever,
                                               samples$liver_gvhd_day_rel_transplant),
    severe_liver_agvhd_current= severe_current_core(samples$sample_source,
                                                    samples$sample_day_rel_transplant,
                                                    samples$severe_liver_agvhd_ever,
                                                    samples$sev_liver_day)
  )
  tibble::as_tibble(out)
}

compute_current_artacho <- function(samples) {
  # Dictionary override: paper statement codes every Artacho patient sample
  # (pre- and post-transplant alike) as 0 for all eight _current outcomes.
  n <- nrow(samples)
  is_patient <- !is.na(samples$sample_source) & samples$sample_source == "patient"
  v <- rep(NA_character_, n); v[is_patient] <- "0"
  out <- replicate(length(OUTCOMES_CURRENT), v, simplify = FALSE)
  names(out) <- OUTCOMES_CURRENT
  tibble::as_tibble(out)
}

compute_current_liu <- function(samples) {
  # Dictionary override: every Liu sample is pre-conditioning (pre-transplant).
  # Rule 4 codes recipient samples as 0; donors remain NA.
  n <- nrow(samples)
  is_patient <- !is.na(samples$sample_source) & samples$sample_source == "patient"
  v <- rep(NA_character_, n); v[is_patient] <- "0"
  out <- replicate(length(OUTCOMES_CURRENT), v, simplify = FALSE)
  names(out) <- OUTCOMES_CURRENT
  tibble::as_tibble(out)
}

compute_current_jarosch <- function(samples) {
  # Dictionary override: DUMMY stool-to-run mapping -> all eight NA.
  n <- nrow(samples)
  out <- replicate(length(OUTCOMES_CURRENT), rep(NA_character_, n), simplify = FALSE)
  names(out) <- OUTCOMES_CURRENT
  tibble::as_tibble(out)
}

compute_current_orberg <- function(samples) {
  # Dictionary: Orberg records GI only, so any_agvhd_current == any_gut_current.
  # POST samples have day NA but were taken on or after day 35 (raw `Day`
  # = "35+"): code 1 when the onset day is <= 35, NA when later or unknown.
  n <- nrow(samples)
  mk_na <- function() rep(NA_character_, n)

  # Patient / onset / sample day.
  is_patient <- !is.na(samples$sample_source) & samples$sample_source == "patient"
  sday  <- samples$sample_day_rel_transplant
  onset <- samples$agvhd_day_rel_transplant
  ever_any <- samples$any_agvhd_ever   # mirrors any_gut_agvhd_ever here
  sev_ever <- samples$any_severe_agvhd_ever

  # Baseline (any_ and severe_) via the shared helpers.
  any_v <- any_current_core(samples$sample_source, sday, ever_any, onset)
  sev_v <- severe_current_core(samples$sample_source, sday, sev_ever,
                               samples$sev_overall_day)

  # POST-sample bound: raw Day == "35+", day NA, bounded >= 35.
  post <- samples$orberg_post_35 %in% TRUE
  post_patient <- is_patient & post
  # Patient samples with onset day <= 35 are >= onset even with sample_day NA.
  bounded_after <- post_patient & !is.na(onset) & onset <= 35 &
                   !is.na(ever_any) & ever_any == "1"
  any_v[bounded_after] <- "1"
  bounded_after_sev <- post_patient & !is.na(samples$sev_overall_day) &
                       samples$sev_overall_day <= 35 &
                       !is.na(sev_ever) & sev_ever == "1"
  sev_v[bounded_after_sev] <- "1"

  tibble::as_tibble(list(
    any_agvhd_current          = any_v,
    any_severe_agvhd_current   = sev_v,
    any_gut_agvhd_current      = any_v,
    severe_gut_agvhd_current   = sev_v,
    any_skin_agvhd_current     = mk_na(),
    severe_skin_agvhd_current  = mk_na(),
    any_liver_agvhd_current    = mk_na(),
    severe_liver_agvhd_current = mk_na()
  ))
}

compute_current_spindelboeck <- function(samples) {
  # Dictionary: every patient sample is on or after GVHD onset (assertion).
  # any_agvhd / any_gut = 1 for every patient sample (including NA days).
  # Severity via dated-grade backfill on pre-FMT1 samples; skin/liver via the
  # default rule with onset day for patients whose onset_organ matches.
  n <- nrow(samples)
  mk_na <- function() rep(NA_character_, n)
  is_patient <- !is.na(samples$sample_source) & samples$sample_source == "patient"

  # Assertion: no patient sample is definitely before GVHD onset.
  sday  <- samples$sample_day_rel_transplant
  tupp  <- samples$spind_time_upper
  onset <- samples$agvhd_day_rel_transplant
  definitely_before <- is_patient &
    ((!is.na(sday) & !is.na(onset) & sday <  onset) |
     (is.na(sday) & !is.na(tupp) & !is.na(onset) & tupp <= onset))
  if (any(definitely_before, na.rm = TRUE)) {
    bad <- samples[definitely_before,
                   c("sample-id", "person",
                     "sample_day_rel_transplant",
                     "agvhd_day_rel_transplant",
                     "spind_time_upper")]
    stop("Spindelboeck assertion failed: samples before GVHD onset:\n",
         paste(utils::capture.output(print(bad)), collapse = "\n"),
         call. = FALSE)
  }

  # any_agvhd / any_gut: 1 for every patient sample.
  v_any <- rep(NA_character_, n)
  v_any[is_patient] <- "1"

  # Severity using dated-grade backfill (via severe_current_core).
  sev_overall <- severe_current_core(samples$sample_source, sday,
                                     samples$any_severe_agvhd_ever,
                                     samples$sev_overall_day,
                                     sample_dated_grade = samples$spind_dated_overall)
  sev_gut     <- severe_current_core(samples$sample_source, sday,
                                     samples$severe_gut_agvhd_ever,
                                     samples$sev_gut_day,
                                     sample_dated_grade = samples$spind_dated_gut)
  # For pre-FMT1 patient samples with the backfilled dated grade, sday is NA
  # and the dated-grade override ensured "1"; post-FMT1 samples have a known
  # sday >= severe-onset day (overall grade IV by first_fmt_day guarantees
  # this). Any remaining NA here would signal a missing input.

  # Skin / liver any_: Spindelboeck "all patient samples after onset" override
  # (decided by Sophie 2026-12-16). Every patient sample was taken at or after
  # the first FMT, which was given for steroid-refractory GVHD after onset, so
  # every patient sample is on or after onset -- including samples whose day
  # is NA. This is the same override already used for any_agvhd_current and
  # any_gut_agvhd_current and is needed so severe_<organ>_current (which does
  # use the dated-onset LOCF backfill) nests inside any_<organ>_current on
  # pre-FMT1 / NA-day rows of B/E/J (skin) and G/H (liver).
  any_skin <- rep(NA_character_, n)
  any_skin[is_patient & !is.na(samples$any_skin_agvhd_ever) &
             samples$any_skin_agvhd_ever == "1"] <- "1"
  any_skin[is_patient & !is.na(samples$any_skin_agvhd_ever) &
             samples$any_skin_agvhd_ever == "0"] <- "0"
  any_liver <- rep(NA_character_, n)
  any_liver[is_patient & !is.na(samples$any_liver_agvhd_ever) &
              samples$any_liver_agvhd_ever == "1"] <- "1"
  any_liver[is_patient & !is.na(samples$any_liver_agvhd_ever) &
              samples$any_liver_agvhd_ever == "0"] <- "0"

  # Skin / liver severity: dated onset stage carries forward to every patient
  # sample of a patient whose onset organ includes that organ (same LOCF
  # logic as above). No first-FMT stage source exists in the raw data for
  # skin/liver, so this is the only backfill source for severe_<organ>.
  sev_skin  <- severe_current_core(samples$sample_source, sday,
                                   samples$severe_skin_agvhd_ever,
                                   samples$sev_skin_day,
                                   sample_dated_grade = samples$spind_dated_skin)
  sev_liver <- severe_current_core(samples$sample_source, sday,
                                   samples$severe_liver_agvhd_ever,
                                   samples$sev_liver_day,
                                   sample_dated_grade = samples$spind_dated_liver)

  tibble::as_tibble(list(
    any_agvhd_current          = v_any,
    any_severe_agvhd_current   = sev_overall,
    any_gut_agvhd_current      = v_any,
    severe_gut_agvhd_current   = sev_gut,
    any_skin_agvhd_current     = any_skin,
    severe_skin_agvhd_current  = sev_skin,
    any_liver_agvhd_current    = any_liver,
    severe_liver_agvhd_current = sev_liver
  ))
}

# --- conflicts detector ------------------------------------------------------
# Dictionary caveats explicitly surface:
#   - organ stage >= 2 but overall `agvhd` == 0 (patient-level)
#   - Orberg sample active (Current_GVHD_Grade > 0) BEFORE the patient's onset
#     day (Current_GVHD_Grade is listed here rather than being used to date
#     per-sample severity).
#   - Spindelboeck sample proven before GVHD onset (should be empty; would
#     have thrown in compute_current_spindelboeck first).

detect_conflicts <- function(hm, raw, person_crosswalk) {
  bind_rows(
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

STUDY_CURRENT_FUN <- list(
  default            = compute_current_default,
  artacho_zero       = compute_current_artacho,
  liu_recipient_zero = compute_current_liu,
  all_na             = compute_current_jarosch,
  orberg             = compute_current_orberg,
  spindelboeck       = compute_current_spindelboeck
)

build_gvhd_outcomes <- function(harmonized_meta, raw, person_crosswalk = NULL) {
  stopifnot(is.data.frame(harmonized_meta))
  needed_raw <- c("artacho", "damico", "fujimoto", "ingham", "liu",
                  "vallet", "jarosch", "orberg", "spindelboeck")
  missing_raw <- setdiff(needed_raw, names(raw))
  if (length(missing_raw) > 0) {
    stop("raw list is missing ", paste(missing_raw, collapse = ", "),
         call. = FALSE)
  }
  if (is.null(person_crosswalk)) {
    xw_path <- "~/Documents/ODSi/ODSiData/Merging/person_crosswalk.tsv"
    if (file.exists(xw_path)) {
      person_crosswalk <- read_tsv(xw_path, show_col_types = FALSE,
                                   name_repair = "minimal")
    } else {
      stop("person_crosswalk not supplied and not found on disk at ", xw_path,
           call. = FALSE)
    }
  }

  # Build per-study inputs.
  inputs <- map(STUDIES, function(s) STUDY_INPUT_FUN[[s]](
    harmonized_meta, raw, person_crosswalk
  )) %>% set_names(STUDIES)

  ever_all <- map_dfr(inputs, "ever")
  sev_onset_all <- map_dfr(inputs, "severe_onset")

  # Sample view, in harmonized_meta row order.
  sample_view <- harmonized_meta %>%
    select(`sample-id`, study, person, sample_source,
           sample_day_rel_transplant,
           agvhd_day_rel_transplant, gut_gvhd_day_rel_transplant,
           skin_gvhd_day_rel_transplant, liver_gvhd_day_rel_transplant) %>%
    mutate(across(c(sample_day_rel_transplant,
                    agvhd_day_rel_transplant, gut_gvhd_day_rel_transplant,
                    skin_gvhd_day_rel_transplant, liver_gvhd_day_rel_transplant),
                  as_num)) %>%
    left_join(ever_all, by = c("study", "person")) %>%
    left_join(
      sev_onset_all %>%
        transmute(study, person,
                  sev_overall_day = overall_day, sev_overall_source = overall_source,
                  sev_gut_day = gut_day,         sev_gut_source     = gut_source,
                  sev_skin_day = skin_day,       sev_skin_source    = skin_source,
                  sev_liver_day = liver_day,     sev_liver_source   = liver_source),
      by = c("study", "person")
    )

  # Attach per-study sample_extras.
  for (s in STUDIES) {
    sx <- inputs[[s]]$sample_extras
    if (is.null(sx)) next
    sample_view <- sample_view %>% left_join(sx, by = "sample-id")
  }

  stopifnot(identical(sample_view$`sample-id`, harmonized_meta$`sample-id`))

  # Compute _current per study.
  current_all <- tibble::as_tibble(
    setNames(replicate(length(OUTCOMES_CURRENT),
                       rep(NA_character_, nrow(sample_view)),
                       simplify = FALSE),
             OUTCOMES_CURRENT)
  )
  for (s in STUDIES) {
    idx <- which(sample_view$study == s)
    if (length(idx) == 0) next
    fun <- STUDY_CURRENT_FUN[[inputs[[s]]$current_strategy]]
    if (is.null(fun)) stop("Unknown current_strategy: ",
                           inputs[[s]]$current_strategy, call. = FALSE)
    piece <- fun(sample_view[idx, , drop = FALSE])
    for (nm in OUTCOMES_CURRENT) current_all[[nm]][idx] <- piece[[nm]]
  }

  # Assemble the outcomes tibble in dictionary order.
  outcomes <- tibble::tibble(`sample-id` = harmonized_meta$`sample-id`)
  ever_by_sample <- sample_view %>% select(all_of(OUTCOMES_EVER))
  for (nm in OUTCOMES_EVER)    outcomes[[nm]] <- ever_by_sample[[nm]]
  for (nm in OUTCOMES_CURRENT) outcomes[[nm]] <- current_all[[nm]]
  outcomes <- outcomes %>% select(`sample-id`, all_of(gvhd_outcome_cols))

  # Munich truncation count: Munich patient samples with day < 21 in patients
  # whose onset_day is exactly 21. Orberg's paper landmark-truncated Munich
  # onset days < 21 to day 21, so samples between true onset and day 21 are
  # coded 0 instead of 1.
  orberg_cur_bysid <- raw$orberg %>%
    transmute(`sample-id` = as.character(.data$`sample-id`),
              orberg_center = as.character(.data$Center))
  munich_truncation_count <- harmonized_meta %>%
    filter(study == "Orberg") %>%
    transmute(`sample-id`,
              sample_day = as_num(sample_day_rel_transplant),
              onset_day  = as_num(agvhd_day_rel_transplant)) %>%
    left_join(orberg_cur_bysid, by = "sample-id") %>%
    filter(!is.na(orberg_center), orberg_center == "MUC",
           !is.na(sample_day), !is.na(onset_day),
           onset_day == 21, sample_day < 21) %>%
    nrow()

  conflicts <- detect_conflicts(harmonized_meta, raw, person_crosswalk)

  list(
    outcomes                 = outcomes,
    conflicts                = conflicts,
    severe_onset_sources     = sev_onset_all,
    munich_truncation_count  = munich_truncation_count
  )
}
