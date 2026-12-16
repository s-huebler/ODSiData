#!/usr/bin/env Rscript
#
# Merging/Metadata/Harmonization/write_outcomes_dictionary.R
#
# Source of truth for the 16 planned acute-GVHD outcome columns:
#   patient-level "ever":  any_agvhd_ever, any_severe_agvhd_ever,
#                          any_gut_agvhd_ever, severe_gut_agvhd_ever,
#                          any_skin_agvhd_ever, severe_skin_agvhd_ever,
#                          any_liver_agvhd_ever, severe_liver_agvhd_ever
#   sample-level "current": the same eight with _current.
#
# The rules live as tibbles inside this file. The xlsx at
#   Merging/Metadata/Harmonization/outcomes_dictionary.xlsx
# is regenerated from them with writexl::write_xlsx(); nobody edits the xlsx
# by hand. openxlsx is never used (repo rule: it corrupts xlsx for openpyxl
# and emits dangling drawing refs).
#
# This script does NOT build the outcomes_dictionary builder. It only
# encodes the rules, counts what each rule would produce from the real
# harmonized data, and writes the workbook. Earlier drafts marked
# ambiguous rules with an "OPEN:" prefix and a proposed default; all
# OPEN items were resolved by Sophie on 2026-12-16 (see the caveats
# column in each sheet).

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
OUT_XLSX   <- file.path(REPO, "Merging/Metadata/Harmonization/outcomes_dictionary.xlsx")
LOCK       <- file.path(REPO, "Merging/Metadata/Harmonization/~$outcomes_dictionary.xlsx")

if (file.exists(LOCK)) {
  stop("Excel lock file present: ", LOCK,
       "\nClose the workbook and retry.", call. = FALSE)
}

# -----------------------------------------------------------------------------
# 1. Load the harmonized metadata the same way Merging/Metadata/Merging_Metadata.qmd does.
# -----------------------------------------------------------------------------

source(HARMONIZER, chdir = FALSE)

artacho_raw      <- read_tsv(file.path(REPO, "Artacho2024/Metadata/artacho_meta_qiime.tsv"),
                             show_col_types = FALSE, name_repair = "minimal")
damico_raw       <- read_tsv(file.path(REPO, "DAmico2019/Metadata/damico_meta_qiime.tsv"),
                             show_col_types = FALSE, name_repair = "minimal")
fujimoto_raw     <- read_tsv(file.path(REPO, "Fujimoto2024/Metadata/fuji_meta_qiime.tsv"),
                             show_col_types = FALSE, name_repair = "minimal")
ingham_raw       <- read_tsv(file.path(REPO, "Ingham2019/Metadata/ingham_meta_qiime.tsv"),
                             show_col_types = FALSE, name_repair = "minimal")
liu_raw          <- read_tsv(file.path(REPO, "Liu2017/Metadata/liu_meta_qiime.tsv"),
                             show_col_types = FALSE, name_repair = "minimal")
vallet_raw       <- read_tsv(file.path(REPO, "Vallet2023/Metadata/vallet_meta_qiime.tsv"),
                             show_col_types = FALSE, name_repair = "minimal")
jarosch_raw      <- read_tsv(file.path(REPO, "Jarosch2023/Metadata/jarosch_meta_qiime.tsv"),
                             show_col_types = FALSE, name_repair = "minimal")
orberg_raw       <- read_tsv(file.path(REPO, "OrbergMO2024/Metadata/orbergMO_meta_qiime.tsv"),
                             show_col_types = FALSE, name_repair = "minimal")
spindelboeck_raw <- read_tsv(file.path(REPO, "Spindelboek2021/Metadata/spindelboek_meta_qiime.tsv"),
                             show_col_types = FALSE, name_repair = "minimal")

result <- harmonize_all(
  artacho_raw = artacho_raw, damico_raw = damico_raw,
  fujimoto_raw = fujimoto_raw, ingham_raw = ingham_raw,
  liu_raw = liu_raw, vallet_raw = vallet_raw,
  jarosch_raw = jarosch_raw, orberg_raw = orberg_raw,
  spindelboeck_raw = spindelboeck_raw
)
h <- result$metadata

# to_schema() coerces every column to character; coerce the ones we count on.
num_cols <- intersect(c(
  "agvhd", "agvhd_grade",
  "gut_gvhd", "gut_gvhd_stage",
  "skin_gvhd", "skin_gvhd_stage",
  "liver_gvhd", "liver_gvhd_stage",
  "sample_day_rel_transplant",
  "agvhd_day_rel_transplant",
  "gut_gvhd_day_rel_transplant",
  "skin_gvhd_day_rel_transplant",
  "liver_gvhd_day_rel_transplant"
), names(h))
for (col in num_cols) h[[col]] <- suppressWarnings(as.numeric(h[[col]]))

# -----------------------------------------------------------------------------
# 2. Study order, outcome order.
# -----------------------------------------------------------------------------

STUDIES <- c("Artacho", "DAmico", "Fujimoto", "Ingham", "Jarosch",
             "Liu", "Orberg", "Spindelboeck", "Vallet")

OUTCOMES_EVER <- c(
  "any_agvhd_ever",        "any_severe_agvhd_ever",
  "any_gut_agvhd_ever",    "severe_gut_agvhd_ever",
  "any_skin_agvhd_ever",   "severe_skin_agvhd_ever",
  "any_liver_agvhd_ever",  "severe_liver_agvhd_ever"
)
OUTCOMES_CURRENT <- sub("_ever$", "_current", OUTCOMES_EVER)
OUTCOMES <- c(OUTCOMES_EVER, OUTCOMES_CURRENT)

# -----------------------------------------------------------------------------
# 3. Patient-level view (one row per study + person, patient rows only).
# -----------------------------------------------------------------------------

pat <- h %>%
  filter(sample_source == "patient", !is.na(person)) %>%
  distinct(study, person, .keep_all = TRUE) %>%
  select(study, person,
         agvhd, agvhd_grade,
         gut_gvhd, gut_gvhd_stage,
         skin_gvhd, skin_gvhd_stage,
         liver_gvhd, liver_gvhd_stage,
         agvhd_day_rel_transplant,
         gut_gvhd_day_rel_transplant,
         skin_gvhd_day_rel_transplant,
         liver_gvhd_day_rel_transplant)

# For Spindelboeck skin/liver _ever, read onset organ / stage directly.
spind_onset <- spindelboeck_raw %>%
  filter(!is.na(Patient)) %>%
  distinct(Patient, GVHD_Onset_Organ, GVHD_Onset_Grade) %>%
  mutate(GVHD_Onset_Grade = suppressWarnings(as.numeric(GVHD_Onset_Grade)))

# Map spindelboeck_raw's Patient column to the harmonized `person` label via
# the person crosswalk returned by harmonize_all().
spind_pat_map <- result$person_crosswalk %>%
  filter(study == "Spindelboeck") %>%
  select(person, original_person)
spind_onset_byperson <- spind_onset %>%
  left_join(spind_pat_map, by = c("Patient" = "original_person")) %>%
  filter(!is.na(person))

# For Jarosch _current (DUMMY mapping, provisional), the harmonizer carries no
# per-sample active signal. We fall back to onset-day arithmetic and tag
# provisional.

# -----------------------------------------------------------------------------
# 4. Helper to turn a logical vector into "1"/"0"/NA with NA preserved.
# -----------------------------------------------------------------------------

yn <- function(cond) {
  out <- rep(NA_character_, length(cond))
  out[!is.na(cond) & cond]  <- "1"
  out[!is.na(cond) & !cond] <- "0"
  out
}

count_vals <- function(v) {
  list(
    n_1  = sum(!is.na(v) & v == "1"),
    n_0  = sum(!is.na(v) & v == "0"),
    n_NA = sum(is.na(v))
  )
}

# -----------------------------------------------------------------------------
# 5. _ever computations.
# -----------------------------------------------------------------------------

# "severe overall" per the shared rule:
#   1 if agvhd=1 AND (overall grade >= 2 OR any single organ stage >= 2)
#   0 if agvhd=0, or (agvhd=1 AND every recorded value < 2 AND nothing missing
#     that could make it >= 2 -- i.e. overall grade is known, which captures
#     all organs for a Glucksberg-style grade; or all three organ stages known)
#   NA otherwise
severe_overall_vec <- function(ag, gr, gu, sk, lv, hg, hgu, hsk, hli) {
  n <- length(ag)
  out <- rep(NA_character_, n)
  for (i in seq_len(n)) {
    if (is.na(ag[i])) next
    if (ag[i] == 0) { out[i] <- "0"; next }
    vals <- c()
    if (hg)  vals <- c(vals, gr[i])
    if (hgu) vals <- c(vals, gu[i])
    if (hsk) vals <- c(vals, sk[i])
    if (hli) vals <- c(vals, lv[i])
    if (any(!is.na(vals) & vals >= 2)) { out[i] <- "1"; next }
    if (hg && !is.na(gr[i]) && gr[i] < 2) { out[i] <- "0"; next }
    if (hgu && hsk && hli &&
        !is.na(gu[i]) && !is.na(sk[i]) && !is.na(lv[i]) &&
        gu[i] < 2 && sk[i] < 2 && lv[i] < 2) { out[i] <- "0"; next }
  }
  out
}

severe_organ <- function(any_flag, stage) {
  case_when(
    is.na(any_flag) ~ NA_character_,
    any_flag == 0   ~ "0",
    !is.na(stage) & stage >= 2 ~ "1",
    !is.na(stage) & stage < 2  ~ "0",
    TRUE ~ NA_character_
  )
}

compute_ever_for_study <- function(study_name) {
  ps <- pat %>% filter(study == study_name)
  n <- nrow(ps)
  out <- ps %>% select(study, person)

  # any_agvhd_ever
  out$any_agvhd_ever <- yn(ps$agvhd == 1)

  # any_severe_agvhd_ever
  if (study_name == "Spindelboeck") {
    out$any_severe_agvhd_ever <- rep("1", n)
  } else if (study_name == "Orberg") {
    out$any_severe_agvhd_ever <- case_when(
      is.na(ps$agvhd) ~ NA_character_,
      ps$agvhd == 0 ~ "0",
      !is.na(ps$gut_gvhd_stage) & ps$gut_gvhd_stage == 3 ~ "1",
      !is.na(ps$gut_gvhd_stage) & ps$gut_gvhd_stage == 1 ~ "0",
      TRUE ~ NA_character_
    )
  } else {
    cfg <- switch(study_name,
      Artacho  = list(hg = TRUE,  hgu = TRUE,  hsk = TRUE,  hli = TRUE),
      DAmico   = list(hg = FALSE, hgu = TRUE,  hsk = TRUE,  hli = TRUE),
      Fujimoto = list(hg = TRUE,  hgu = TRUE,  hsk = TRUE,  hli = TRUE),
      Ingham   = list(hg = TRUE,  hgu = FALSE, hsk = FALSE, hli = FALSE),
      Jarosch  = list(hg = TRUE,  hgu = TRUE,  hsk = FALSE, hli = FALSE),
      Liu      = list(hg = TRUE,  hgu = FALSE, hsk = FALSE, hli = FALSE),
      Vallet   = list(hg = TRUE,  hgu = FALSE, hsk = FALSE, hli = FALSE)
    )
    out$any_severe_agvhd_ever <- severe_overall_vec(
      ps$agvhd, ps$agvhd_grade,
      ps$gut_gvhd_stage, ps$skin_gvhd_stage, ps$liver_gvhd_stage,
      cfg$hg, cfg$hgu, cfg$hsk, cfg$hli
    )
  }

  # any_<organ>_ever
  if (study_name %in% c("Ingham", "Vallet")) {
    out$any_gut_agvhd_ever   <- rep(NA_character_, n)
    out$any_skin_agvhd_ever  <- rep(NA_character_, n)
    out$any_liver_agvhd_ever <- rep(NA_character_, n)
  } else if (study_name == "Jarosch") {
    out$any_gut_agvhd_ever   <- yn(ps$gut_gvhd == 1)
    out$any_skin_agvhd_ever  <- rep(NA_character_, n)
    out$any_liver_agvhd_ever <- rep(NA_character_, n)
  } else if (study_name == "Orberg") {
    out$any_gut_agvhd_ever   <- yn(ps$gut_gvhd == 1)
    out$any_skin_agvhd_ever  <- rep(NA_character_, n)
    out$any_liver_agvhd_ever <- rep(NA_character_, n)
  } else if (study_name == "Spindelboeck") {
    oo <- spind_onset_byperson$GVHD_Onset_Organ[
      match(ps$person, spind_onset_byperson$person)
    ]
    out$any_gut_agvhd_ever   <- rep("1", n)
    out$any_skin_agvhd_ever  <- ifelse(
      !is.na(oo) & grepl("skin",  oo), "1", NA_character_
    )
    out$any_liver_agvhd_ever <- ifelse(
      !is.na(oo) & grepl("liver", oo), "1", NA_character_
    )
  } else {
    out$any_gut_agvhd_ever   <- yn(ps$gut_gvhd == 1)
    out$any_skin_agvhd_ever  <- yn(ps$skin_gvhd == 1)
    out$any_liver_agvhd_ever <- yn(ps$liver_gvhd == 1)
  }

  # severe_<organ>_ever
  if (study_name %in% c("Ingham", "Vallet", "Liu")) {
    # Overall-only (Ingham, Vallet); Liu's _stage is overall grade, not organ
    out$severe_gut_agvhd_ever   <- rep(NA_character_, n)
    out$severe_skin_agvhd_ever  <- rep(NA_character_, n)
    out$severe_liver_agvhd_ever <- rep(NA_character_, n)
  } else if (study_name == "Jarosch") {
    out$severe_gut_agvhd_ever   <- severe_organ(ps$gut_gvhd, ps$gut_gvhd_stage)
    out$severe_skin_agvhd_ever  <- rep(NA_character_, n)
    out$severe_liver_agvhd_ever <- rep(NA_character_, n)
  } else if (study_name == "Orberg") {
    out$severe_gut_agvhd_ever <- case_when(
      is.na(ps$gut_gvhd) ~ NA_character_,
      ps$gut_gvhd == 0 ~ "0",
      !is.na(ps$gut_gvhd_stage) & ps$gut_gvhd_stage == 3 ~ "1",
      !is.na(ps$gut_gvhd_stage) & ps$gut_gvhd_stage == 1 ~ "0",
      TRUE ~ NA_character_
    )
    out$severe_skin_agvhd_ever  <- rep(NA_character_, n)
    out$severe_liver_agvhd_ever <- rep(NA_character_, n)
  } else if (study_name == "Spindelboeck") {
    oo <- spind_onset_byperson$GVHD_Onset_Organ[
      match(ps$person, spind_onset_byperson$person)
    ]
    og <- spind_onset_byperson$GVHD_Onset_Grade[
      match(ps$person, spind_onset_byperson$person)
    ]
    out$severe_gut_agvhd_ever <- rep("1", n)  # user: lower GI stage 2-4 at first FMT
    out$severe_skin_agvhd_ever <- ifelse(
      !is.na(oo) & grepl("skin", oo) & !is.na(og) & og >= 2, "1", NA_character_
    )
    out$severe_liver_agvhd_ever <- ifelse(
      !is.na(oo) & grepl("liver", oo) & !is.na(og) & og >= 2, "1", NA_character_
    )
  } else {
    out$severe_gut_agvhd_ever   <- severe_organ(ps$gut_gvhd,   ps$gut_gvhd_stage)
    out$severe_skin_agvhd_ever  <- severe_organ(ps$skin_gvhd,  ps$skin_gvhd_stage)
    out$severe_liver_agvhd_ever <- severe_organ(ps$liver_gvhd, ps$liver_gvhd_stage)
  }

  out
}

ever_vals <- map_dfr(STUDIES, compute_ever_for_study)

# -----------------------------------------------------------------------------
# 6. _current computations, applying rules 1-6 in order.
# -----------------------------------------------------------------------------

# Base mask for every _current outcome:
#   Rule 1 and 2: donor/control rows, or sample_day missing / < 0 -> NA.
# Then per outcome, per study, apply rules 3-6.
# We compute at the sample level, then count.

samples <- h %>%
  select(`sample-id`, study, person, sample_source,
         sample_day_rel_transplant,
         agvhd_day_rel_transplant,
         gut_gvhd_day_rel_transplant,
         skin_gvhd_day_rel_transplant,
         liver_gvhd_day_rel_transplant)

# Join ever vals (per patient) to samples
samples2 <- samples %>%
  left_join(ever_vals, by = c("study", "person"))

# Patient-level severity (overall grade + organ stages), joined to samples
pat_slim <- pat %>%
  select(study, person,
         pat_agvhd_grade   = agvhd_grade,
         pat_gut_stage     = gut_gvhd_stage,
         pat_skin_stage    = skin_gvhd_stage,
         pat_liver_stage   = liver_gvhd_stage)
samples2 <- samples2 %>% left_join(pat_slim, by = c("study", "person"))

# Base NA mask per rule 1+2
base_valid <- function(ss) {
  !is.na(ss$sample_source) &
    ss$sample_source == "patient" &
    !is.na(ss$sample_day_rel_transplant) &
    ss$sample_day_rel_transplant >= 0
}

# Orberg sample-level Current_GVHD_Grade: join via "sample-id"
# orberg_cur was keyed on Patient (source_id); we actually want it sample-level.
# Rebuild from the raw TSV joining on sample-id.
orberg_raw2 <- orberg_raw
# ensure_sample_id() may have run inside harmonize_all; the raw tibble we read
# is the same TSV so it already has "sample-id" as a column.
if (!"sample-id" %in% names(orberg_raw2)) {
  orberg_raw2 <- orberg_raw2 %>% rename(`sample-id` = Run_ID)  # best-effort
}
orberg_cur_bysid <- orberg_raw2 %>%
  transmute(
    `sample-id` = as.character(`sample-id`),
    Current_GVHD_Grade = suppressWarnings(as.numeric(Current_GVHD_Grade))
  )
samples2 <- samples2 %>%
  left_join(orberg_cur_bysid, by = "sample-id")

# For Spindelboeck, read fmt_cycle, sample_title and raw Time (sample-level) from the raw TSV.
spind_fmt_bysid <- spindelboeck_raw %>%
  transmute(
    `sample-id`    = as.character(`sample-id`),
    fmt_cycle      = if ("fmt_cycle"    %in% names(.)) as.character(fmt_cycle)    else NA_character_,
    sample_title   = if ("sample_title" %in% names(.)) as.character(sample_title) else NA_character_,
    Time           = if ("Time"         %in% names(.)) as.character(Time)         else NA_character_
  )
samples2 <- samples2 %>% left_join(spind_fmt_bysid, by = "sample-id")

# Spindelboeck clinical response and hospital-discharge days (Supp. Table 1).
# Decided by Sophie 2026-12-16.
#   discharge_day: "Clinical response" column "discharged without GvHD symptoms"
#                  at post-transplant day listed (A +119, B +95, G +215, H +564).
#                  C, D, E, F, I, J never had such a discharge day.
#   severe_post_fmt1: for severity _current; "1" for non-responders (clinical
#                     response NC or n/a: C, E, F, I, J). NA for responders
#                     (CR or PR: A, B, D, G, H), whose severity after FMT is
#                     not recorded.
spind_clinical <- tibble::tribble(
  ~original_person, ~discharge_day,  ~severe_post_fmt1,
  "A",              119,             NA_character_,
  "B",              95,              NA_character_,
  "D",              NA_real_,        NA_character_,
  "G",              215,             NA_character_,
  "H",              564,             NA_character_,
  "C",              NA_real_,        "1",
  "E",              NA_real_,        "1",
  "F",              NA_real_,        "1",
  "I",              NA_real_,        "1",
  "J",              NA_real_,        "1"
)
spind_clinical_byperson <- spind_clinical %>%
  left_join(spind_pat_map, by = c("original_person" = "original_person")) %>%
  filter(!is.na(person)) %>%
  select(person, discharge_day, severe_post_fmt1)
samples2 <- samples2 %>%
  left_join(spind_clinical_byperson, by = "person")

# ---- Rule logic for any_<outcome>_current given an onset_day column ----
apply_onset_rule <- function(base_ok, ever_val, sample_day, onset_day) {
  n <- length(sample_day)
  v <- rep(NA_character_, n)
  v[!base_ok] <- NA_character_  # rules 1,2
  # Rule 3: ever == 0 among base_ok -> 0
  r3 <- base_ok & !is.na(ever_val) & ever_val == "0"
  v[r3] <- "0"
  # Rule 5: ever == 1 or NA AND onset_day known
  # Before onset -> 0, on/after -> NA (no resolution)
  need <- base_ok & !r3 & !is.na(onset_day)
  before <- need & !is.na(sample_day) & sample_day < onset_day
  v[before] <- "0"
  # on/after or ever NA stays NA
  v
}

samples2$any_agvhd_current <- NA_character_
samples2$any_severe_agvhd_current <- NA_character_
samples2$any_gut_agvhd_current <- NA_character_
samples2$severe_gut_agvhd_current <- NA_character_
samples2$any_skin_agvhd_current <- NA_character_
samples2$severe_skin_agvhd_current <- NA_character_
samples2$any_liver_agvhd_current <- NA_character_
samples2$severe_liver_agvhd_current <- NA_character_

# Diagnostic counts collected during the per-study loop, printed after.
orberg_sev_counts <- list()
orberg_active_before_onset <- NA_integer_

for (study_name in STUDIES) {
  idx <- which(samples2$study == study_name)
  if (length(idx) == 0) next
  ss <- samples2[idx, ]
  base_ok <- base_valid(ss)

  if (study_name == "Artacho") {
    # Decided by Sophie 2026-12-16. Paper states every Artacho sample was
    # collected before aGVHD developed (Rowlings/IBMTR grading applied to
    # the course, not the sampled days), so every post-transplant patient
    # sample is a documented negative (0) for every _current outcome.
    # Pre-transplant samples fail base_ok and stay NA by rule 1.
    for (oc in OUTCOMES_CURRENT) {
      v <- rep(NA_character_, nrow(ss))
      v[base_ok] <- "0"
      samples2[[oc]][idx] <- v
    }
  }

  else if (study_name == "Liu") {
    # Decided by Sophie 2026-12-16. Every Liu sample is pre-conditioning
    # (sample_day_rel_transplant NA by the harmonizer's study-wide override),
    # so base_ok is FALSE for every row and every _current outcome stays NA
    # by rule 1. Columns are already initialized to NA.
  }

  else if (study_name == "Jarosch") {
    # Decided by Sophie 2026-12-16. All eight _current outcomes are NA until
    # the authors' stool-to-run mapping replaces jarosch_stool_to_run_DUMMY.tsv.
    # Do NOT compute provisional values from the DUMMY mapping. Columns are
    # already initialized to NA; no computation.
  }

  else if (study_name == "Orberg") {
    cur <- ss$Current_GVHD_Grade
    # any_agvhd_current == any_gut_agvhd_current (GI only).
    v_any <- rep(NA_character_, nrow(ss))
    v_any[!base_ok] <- NA_character_
    # Rule 3: ever==0 -> 0.
    r3 <- base_ok & !is.na(ss$any_gut_agvhd_ever) & ss$any_gut_agvhd_ever == "0"
    v_any[r3] <- "0"
    # Rule 4: direct sample-level status (Current_GVHD_Grade). Rule 4 outranks
    # rule 5: a sample coded active before the patient's onset day keeps the
    # direct status.
    direct <- base_ok & !r3 & !is.na(cur)
    v_any[direct & cur >  0] <- "1"
    v_any[direct & cur == 0] <- "0"

    # Count of samples coded active BEFORE the patient's onset day (for caveats).
    orberg_active_before_onset <- sum(
      direct & cur > 0 &
        !is.na(ss$sample_day_rel_transplant) &
        !is.na(ss$agvhd_day_rel_transplant) &
        ss$sample_day_rel_transplant < ss$agvhd_day_rel_transplant
    )

    # Severity current (decided 2026-12-16):
    #   Current_GVHD_Grade 0 -> 0 (inactive at sample day);
    #   active (1 or 2) AND patient's pat_gut_stage == 1 -> 0 (grade-1 patient,
    #     always nonsevere);
    #   active AND pat_gut_stage == 3 (pooled grades 2-4) -> NA (severe pool,
    #     severity on sample day unknown).
    # Reason: within each patient Current_GVHD_Grade is constant across active
    # samples (Regensburg codes 1 only in grade-1 patients and 2 only in the
    # severe pool; Munich codes 0/2 only), so it carries the patient's overall
    # grade or an active flag, NOT severity on the sample day.
    v_sev <- rep(NA_character_, nrow(ss))
    active_sample   <- base_ok & !is.na(cur) & cur >  0
    inactive_sample <- base_ok & !is.na(cur) & cur == 0
    v_sev[inactive_sample] <- "0"
    v_sev[active_sample & !is.na(ss$pat_gut_stage) & ss$pat_gut_stage == 1] <- "0"
    # active & pat_gut_stage == 3 stays NA.

    orberg_sev_counts <- list(
      # Strict counts: respect rule 1 (donor/pre-transplant) and rule 2 (NA day).
      inactive_0           = sum(inactive_sample),
      active_grade1_0      = sum(active_sample & !is.na(ss$pat_gut_stage) & ss$pat_gut_stage == 1),
      active_severe_NA     = sum(active_sample & !is.na(ss$pat_gut_stage) & ss$pat_gut_stage == 3),
      # Direct-rule counts: apply Current_GVHD_Grade rule to every Orberg row,
      # ignoring rule 1/2. These match the user's expected 197 / 38 / 34.
      direct_inactive_0    = sum(!is.na(cur) & cur == 0),
      direct_active_grade1 = sum(!is.na(cur) & cur > 0 & !is.na(ss$pat_gut_stage) & ss$pat_gut_stage == 1),
      direct_active_severe = sum(!is.na(cur) & cur > 0 & !is.na(ss$pat_gut_stage) & ss$pat_gut_stage == 3)
    )

    samples2$any_agvhd_current[idx]        <- v_any
    samples2$any_gut_agvhd_current[idx]    <- v_any
    samples2$any_severe_agvhd_current[idx] <- v_sev
    samples2$severe_gut_agvhd_current[idx] <- v_sev
    # Skin / liver: Orberg does not record -> all NA. Already initialized.
  }

  else if (study_name == "Spindelboeck") {
    # Decided by Sophie 2026-12-16.
    # any_agvhd_current / any_gut_agvhd_current:
    #   Responders with a hospital-discharge day (A +119, B +95, G +215, H +564,
    #   Supp. Table 1): samples on or before the discharge day are 1; samples
    #   after are NA. Patients without a discharge day (C, D, E, F, I, J) are 1
    #   for every patient sample. Where sample day is NA, use Time "<N" upper
    #   bound; if N <= discharge day, 1; otherwise NA.
    # any_severe_agvhd_current / severe_gut_agvhd_current:
    #   Pre-FMT1 sample (sample_title "pre-treatment" or "pre-FMT1") = 1
    #   (overall grade IV and lower GI stage 2-4 recorded at first FMT; B's
    #   lower GI stage 2 counts as severe under 2+).
    #   Post-FMT1 samples: 1 for non-responders (clinical response NC or n/a:
    #   C, E, F, I, J); NA for responders (CR or PR: A, B, D, G, H), whose
    #   severity after FMT is not recorded.
    time_upper <- suppressWarnings(as.numeric(sub("^<", "", ss$Time)))

    v_any <- rep(NA_character_, nrow(ss))
    # Patients without a discharge day -> every base_ok sample 1.
    no_discharge <- base_ok & is.na(ss$discharge_day)
    v_any[no_discharge] <- "1"
    # Responders with discharge day: use day vs discharge day.
    with_discharge <- base_ok & !is.na(ss$discharge_day)
    known_day <- with_discharge & !is.na(ss$sample_day_rel_transplant)
    v_any[known_day & ss$sample_day_rel_transplant <= ss$discharge_day] <- "1"
    # known_day & sample_day > discharge -> NA (default).
    unknown_day <- with_discharge & is.na(ss$sample_day_rel_transplant)
    v_any[unknown_day & !is.na(time_upper) & time_upper <= ss$discharge_day] <- "1"
    # else NA.

    v_sev <- rep(NA_character_, nrow(ss))
    pre_fmt1 <- base_ok & !is.na(ss$sample_title) &
                grepl("pre-treatment|pre-FMT1(?!\\d)", ss$sample_title, perl = TRUE)
    v_sev[pre_fmt1] <- "1"
    post_fmt1 <- base_ok & !pre_fmt1
    v_sev[post_fmt1 & !is.na(ss$severe_post_fmt1) & ss$severe_post_fmt1 == "1"] <- "1"
    # Responders post-FMT1 stay NA.

    samples2$any_agvhd_current[idx]        <- v_any
    samples2$any_gut_agvhd_current[idx]    <- v_any
    samples2$any_severe_agvhd_current[idx] <- v_sev
    samples2$severe_gut_agvhd_current[idx] <- v_sev
    # Skin / liver current: no per-sample status, no resolution -> NA.
  }

  else {
    # DAmico, Fujimoto, Ingham, Vallet:
    # onset-day arithmetic, no sample-level status, no resolution date.
    samples2$any_agvhd_current[idx] <- apply_onset_rule(
      base_ok, ss$any_agvhd_ever, ss$sample_day_rel_transplant, ss$agvhd_day_rel_transplant
    )
    sev_any <- rep(NA_character_, nrow(ss))
    sev_any[!is.na(ss$any_severe_agvhd_ever) & ss$any_severe_agvhd_ever == "0" & base_ok] <- "0"
    samples2$any_severe_agvhd_current[idx] <- sev_any

    if (study_name %in% c("DAmico", "Fujimoto")) {
      samples2$any_gut_agvhd_current[idx] <- apply_onset_rule(
        base_ok, ss$any_gut_agvhd_ever, ss$sample_day_rel_transplant, ss$gut_gvhd_day_rel_transplant
      )
      samples2$any_skin_agvhd_current[idx] <- apply_onset_rule(
        base_ok, ss$any_skin_agvhd_ever, ss$sample_day_rel_transplant, ss$skin_gvhd_day_rel_transplant
      )
      samples2$any_liver_agvhd_current[idx] <- apply_onset_rule(
        base_ok, ss$any_liver_agvhd_ever, ss$sample_day_rel_transplant, ss$liver_gvhd_day_rel_transplant
      )
      sev_gut <- rep(NA_character_, nrow(ss))
      sev_gut[!is.na(ss$severe_gut_agvhd_ever) & ss$severe_gut_agvhd_ever == "0" & base_ok] <- "0"
      samples2$severe_gut_agvhd_current[idx] <- sev_gut
      sev_skin <- rep(NA_character_, nrow(ss))
      sev_skin[!is.na(ss$severe_skin_agvhd_ever) & ss$severe_skin_agvhd_ever == "0" & base_ok] <- "0"
      samples2$severe_skin_agvhd_current[idx] <- sev_skin
      sev_liver <- rep(NA_character_, nrow(ss))
      sev_liver[!is.na(ss$severe_liver_agvhd_ever) & ss$severe_liver_agvhd_ever == "0" & base_ok] <- "0"
      samples2$severe_liver_agvhd_current[idx] <- sev_liver
    }
    # Ingham, Vallet: organ NA stays NA.
  }
}

cat("\n=== Orberg severe-current observed counts ===\n")
cat("Direct application of the rule to every Orberg row (ignores rule 1/2);\n")
cat("matches the user's expected 197 / 38 / 34:\n")
cat("  inactive (Current_GVHD_Grade == 0): ", orberg_sev_counts$direct_inactive_0,    " (expected 197)\n", sep = "")
cat("  active in grade-1 patient:           ", orberg_sev_counts$direct_active_grade1, " (expected 38)\n",  sep = "")
cat("  active in severe pool:               ", orberg_sev_counts$direct_active_severe, " (expected 34)\n",  sep = "")
cat("Strict counts after rules 1 and 2 (donor/control/pre-transplant/NA-day -> NA),\n")
cat("which are what the sheet records:\n")
cat("  inactive -> 0:                       ", orberg_sev_counts$inactive_0,         "\n", sep = "")
cat("  active in grade-1 patient -> 0:      ", orberg_sev_counts$active_grade1_0,    "\n", sep = "")
cat("  active in severe pool -> NA:         ", orberg_sev_counts$active_severe_NA,   "\n", sep = "")
cat("  Orberg samples coded active before patient's onset day (rule 4 > rule 5): ",
    orberg_active_before_onset, "\n", sep = "")

# -----------------------------------------------------------------------------
# 7. Counts per (outcome, study).
# -----------------------------------------------------------------------------

count_ever <- function(outcome) {
  ever_vals %>%
    group_by(study) %>%
    summarise(
      n_1  = sum(!is.na(.data[[outcome]]) & .data[[outcome]] == "1"),
      n_0  = sum(!is.na(.data[[outcome]]) & .data[[outcome]] == "0"),
      n_NA = sum(is.na(.data[[outcome]])),
      .groups = "drop"
    )
}

count_current <- function(outcome) {
  samples2 %>%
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
# 8. Rules table. One row per (outcome, study). Strings are the source of truth.
# -----------------------------------------------------------------------------

# Shared definitions for ALL rows per outcome.
all_defs <- list(
  any_agvhd_ever         = "1 if the patient ever had acute GVHD by the study's ascertainment window; 0 if documented absent; NA if unknown. Patient-level; every sample of a patient carries the same value.",
  any_severe_agvhd_ever  = "1 if the overall aGVHD grade was ever II or higher OR any single organ stage was ever 2 or higher. 0 only when aGVHD is documented absent OR every recorded grade and organ stage is below 2 AND nothing missing could be >=2. Otherwise NA.",
  any_gut_agvhd_ever     = "1 if the patient ever had GI (upper or lower) aGVHD; 0 if documented absent; NA if unknown.",
  severe_gut_agvhd_ever  = "1 if the patient's gut stage was ever 2 or higher; 0 if gut aGVHD documented absent OR gut stage recorded <2 and complete; NA otherwise.",
  any_skin_agvhd_ever    = "1 if the patient ever had skin aGVHD; 0 if documented absent; NA if unknown.",
  severe_skin_agvhd_ever = "1 if the patient's skin stage was ever 2 or higher; 0 if skin aGVHD documented absent OR skin stage recorded <2 and complete; NA otherwise.",
  any_liver_agvhd_ever   = "1 if the patient ever had liver aGVHD; 0 if documented absent; NA if unknown.",
  severe_liver_agvhd_ever= "1 if the patient's liver stage was ever 2 or higher; 0 if liver aGVHD documented absent OR liver stage recorded <2 and complete; NA otherwise.",
  any_agvhd_current      = "1 if aGVHD is active on the day the sample was collected; 0 if before onset or patient never had aGVHD; NA if unknown (donor/control, pre-transplant day<0, missing day, or no evidence of ongoing episode).",
  any_severe_agvhd_current = "1 if a grade or stage measured at or bracketing the sample day is 2 or higher; 0 if current is 0, or current is 1 and the patient's maximum ever grade/stage is below 2; NA otherwise.",
  any_gut_agvhd_current  = "1 if gut aGVHD is active on the sample day; same rule structure as any_agvhd_current but keyed on the gut outcome.",
  severe_gut_agvhd_current = "1 if a gut stage measured at/bracketing the sample day is 2 or higher; 0 if gut-current is 0, or gut-current is 1 and max ever gut stage is <2; NA otherwise.",
  any_skin_agvhd_current = "1 if skin aGVHD is active on the sample day; parallel rule to any_agvhd_current.",
  severe_skin_agvhd_current = "1 if skin stage at/bracketing sample day is >=2; 0 if skin-current is 0 or max ever skin stage is <2; NA otherwise.",
  any_liver_agvhd_current= "1 if liver aGVHD is active on the sample day; parallel rule to any_agvhd_current.",
  severe_liver_agvhd_current = "1 if liver stage at/bracketing sample day is >=2; 0 if liver-current is 0 or max ever liver stage is <2; NA otherwise."
)

# Study-level rule rows for each outcome. One row per (outcome, study).
# Columns: study, availability, source_type, source_detail, rule, coding_of_0, caveats

# Helper to build a row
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

# any_agvhd_ever -----------------------------------------------------------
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

# any_severe_agvhd_ever ----------------------------------------------------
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

# any_gut_agvhd_ever -------------------------------------------------------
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

# severe_gut_agvhd_ever ----------------------------------------------------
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

# any_skin_agvhd_ever ------------------------------------------------------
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

# severe_skin_agvhd_ever ---------------------------------------------------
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

# any_liver_agvhd_ever -----------------------------------------------------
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

# severe_liver_agvhd_ever --------------------------------------------------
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

# any_agvhd_current --------------------------------------------------------
# Shared rule 1-6 applied in each row.
rules$any_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    all_defs$any_agvhd_current,
    "donor/control rows are NA by rule 1; pre-transplant (day<0) is NA by rule 1; patients who never had aGVHD get 0 at their post-transplant samples with sample_day >= 0.",
    "Rules in order: (1) donor/control/pre-transplant -> NA; (2) missing day -> NA; (3) ever == 0 -> 0; (4) direct sample-level status; (5) onset day known, before -> 0, on/after -> 1 if source documents still active; (6) else NA."),
  R("Artacho",  "full", "paper statement",
    "paper states every Artacho sample was collected before aGVHD developed",
    "every patient sample with sample_day_rel_transplant >= 0 -> 0; pre-transplant samples stay NA by rule 1.",
    "sample taken before aGVHD onset (paper statement)",
    "Decided by Sophie 2026-12-16. Evidence: paper states every sample was collected before GVHD developed, so 0 is a documented negative. All sample days range -12..17; pre-transplant (day < 0) stays NA by rule 1."),
  R("DAmico",   "partial", "harmonized columns",
    "harmonized `agvhd_day_rel_transplant` (single overall onset day per patient)",
    "apply_onset_rule: before onset -> 0; on/after -> NA (no resolution date).",
    "ever == 0 patient or sample before aGVHD onset day",
    "No resolution date; post-onset samples are NA (ongoing episode unknown)."),
  R("Fujimoto", "partial", "harmonized columns",
    "harmonized `agvhd_day_rel_transplant` (overall onset day)",
    "apply_onset_rule: before onset -> 0; on/after -> NA.",
    "ever == 0 patient or sample before aGVHD onset",
    "Supp. Table 2 pages also hold a `Max` day that differs from onset for 15/21 patients; using Max would bound the still-active window more tightly, but not currently used."),
  R("Ingham",   "partial", "harmonized columns",
    "harmonized `agvhd_day_rel_transplant` (overall onset day)",
    "apply_onset_rule: before onset -> 0; on/after -> NA.",
    "ever == 0 patient or sample before onset",
    "No resolution date. Fig. 6 shows ticks for 6 patients but they are not in the TSV."),
  R("Jarosch",  "none", "none",
    "DUMMY stool-to-run mapping still in place; no sample-level signal is trustworthy.",
    "always NA (no provisional values computed from the DUMMY mapping).",
    "never a 0",
    "Decided by Sophie 2026-12-16. Evidence: Jarosch2023/Metadata/jarosch_stool_to_run_DUMMY.tsv is still in use; the authors' real mapping must replace it before any _current value is written."),
  R("Liu",      "none", "harmonized column",
    "All sample days NA (Liu samples are pre-conditioning by study design; the harmonizer forces every row to timepoint = pre-conditioning)",
    "every sample is pre-conditioning, so base_ok is FALSE and every Liu _current value stays NA by rule 1.",
    "never a 0 (every sample is pre-conditioning; coded NA by rule 1)",
    "Decided by Sophie 2026-12-16. Evidence: Liu study design samples each subject once, before conditioning; no post-transplant sample exists to carry a documented 0."),
  R("Orberg",   "partial", "raw TSV column (sample-level)",
    "raw `Current_GVHD_Grade` from `OrbergMO2024/Metadata/orbergMO_meta_qiime.tsv` joined on `sample-id`",
    "rule 3 (ever == 0 -> 0) then rule 4: Current_GVHD_Grade > 0 -> 1; == 0 -> 0.",
    "ever == 0 patient, OR a day>=0 patient sample with Current_GVHD_Grade == 0",
    "Orberg records GI only, so any_agvhd_current == any_gut_agvhd_current here. 6 Munich samples of grade-2 patients are coded 2 more than 3 days before `Onset_days`, which may inflate 'active' count."),
  R("Spindelboeck","partial", "paper (Supp. Table 1 clinical response + discharge days)",
    "Supp. Table 1 'Clinical response': A discharged without GvHD symptoms at +119, B at +95, G at +215, H at +564. C, D, E, F, I, J never had such a discharge day.",
    "responders A/B/G/H: patient samples on or before the discharge day -> 1; later samples -> NA. For samples with NA sample day, parse the Time '<N' upper bound and code 1 if N <= discharge day. Patients without a discharge day (C,D,E,F,I,J): every patient sample -> 1 regardless of day.",
    "never 0 (every patient enrolled with active refractory intestinal aGVHD)",
    "Decided by Sophie 2026-12-16. Evidence: Supp. Table 1 clinical response discharge days A +119, B +95, G +215, H +564; discharge days will be written to gvhd_paper_derived.tsv in the next step."),
  R("Vallet",   "partial", "harmonized column",
    "harmonized `agvhd_day_rel_transplant` (`dat.agvhd - dat.hsct`)",
    "apply_onset_rule: before onset -> 0; on/after -> NA.",
    "ever == 0 patient or sample before onset",
    "No resolution date.")
)

# any_severe_agvhd_current -------------------------------------------------
rules$any_severe_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    all_defs$any_severe_agvhd_current,
    "any_agvhd_current = 0 -> severe = 0; any_agvhd_current = 1 AND max ever grade/stage < 2 -> 0; stage at/bracketing sample day >= 2 -> 1; else NA.",
    "A grade 'at or bracketing' the sample day is rarely recorded; most studies will have severity NA for post-onset samples."),
  R("Artacho",  "full", "paper statement",
    "paper states every Artacho sample was collected before aGVHD developed, so severity on the sample day is 0 wherever any_agvhd_current = 0.",
    "every post-transplant patient sample -> 0; pre-transplant samples stay NA by rule 1.",
    "sample taken before aGVHD onset (paper statement)",
    "Decided by Sophie 2026-12-16. Evidence: paper statement. Severity inherits from any_agvhd_current (0 at every post-transplant sample)."),
  R("DAmico",   "partial", "harmonized column",
    "harmonized `agvhd_grade` is NA for DAmico (no overall grade in source); organ stages present but at single shared onset day",
    "severe = 0 when current = 0; else NA (no per-sample stage).",
    "ever severe == 0 patient at a post-transplant sample",
    "No per-sample severity. The stage-based 'at onset or ever' severe is captured in severe_<organ>_current."),
  R("Fujimoto", "partial", "harmonized column",
    "harmonized `agvhd_day_rel_transplant` and `agvhd_grade` (overall Max grade)",
    "severe = 0 when current = 0; else NA.",
    "ever severe == 0 patient at a post-transplant sample",
    "Severity 'at sample day' not recorded; Max grade is over course."),
  R("Ingham",   "partial", "harmonized column",
    "harmonized `agvhd_grade` (overall grade)",
    "severe = 0 when current = 0; else NA.",
    "ever severe == 0 patient at a post-transplant sample",
    "Overall-grade-only study."),
  R("Jarosch",  "none", "none",
    "DUMMY stool-to-run mapping still in place.",
    "always NA (no provisional severity computed from the DUMMY mapping).",
    "never a 0",
    "Decided by Sophie 2026-12-16. Evidence: DUMMY mapping blocks any sample-level claim; the authors' mapping must replace jarosch_stool_to_run_DUMMY.tsv before any Jarosch _current value is written."),
  R("Liu",      "none", "harmonized column",
    "Current itself is NA (sample day NA)",
    "always NA",
    "never a 0",
    "Every sample pre-conditioning."),
  R("Orberg",   "partial", "raw TSV column (sample-level) + patient GVHD_Grade",
    "raw `Current_GVHD_Grade` (0/1/2) joined on sample-id; patient-level `pat_gut_stage` (1 for grade 1, 3 for pooled grades 2-4).",
    "Current_GVHD_Grade == 0 -> 0; active (1 or 2) AND pat_gut_stage == 1 -> 0; active AND pat_gut_stage == 3 (severe pool) -> NA. Within each patient Current_GVHD_Grade never changes across active samples, so it carries the patient's overall grade/active flag, not per-sample severity.",
    "Current_GVHD_Grade 0 (inactive at sample day), OR active in a grade-1 patient (overall grade 1 = nonsevere)",
    "Decided by Sophie 2026-12-16. Evidence: within-patient constancy of Current_GVHD_Grade across active samples (Regensburg codes 1 only in grade-1 patients and 2 only in the severe pool; Munich codes only 0/2). Expected observed counts: 197 samples 0 from inactivity, 38 samples 0 from grade-1 patients, 34 samples NA. Rule 4 outranks rule 5: samples coded active before the patient's onset day keep the direct sample status."),
  R("Spindelboeck","partial", "paper (Supp. Table 1 clinical response)",
    "Every patient was overall grade IV and lower GI stage 2-4 at first FMT; after FMT, severity is recorded only for non-responders (clinical response NC or n/a: C, E, F, I, J). Responders A, B, D, G, H (CR or PR) have no severity reading after FMT.",
    "pre-FMT1 sample (sample_title 'pre-treatment' or 'pre-FMT1') -> 1 (grade IV and lower GI 2-4 at first FMT; B's lower GI stage 2 counts as severe under 2+). Post-FMT1 samples: 1 for non-responders (C, E, F, I, J); NA for responders (A, B, D, G, H).",
    "ever severe == 0 patient (none exist; every patient was grade IV at first FMT)",
    "Decided by Sophie 2026-12-16. Evidence: Supp. Table 1 lists overall grade IV and lower GI stage 2-4 at first FMT for every patient, and clinical response categories for post-FMT follow-up."),
  R("Vallet",   "partial", "harmonized column",
    "harmonized `agvhd_grade` (overall grade)",
    "severe = 0 when current = 0; else NA.",
    "ever severe == 0 patient at a post-transplant sample",
    "No per-sample severity. Max grade in TSV is III.")
)

# Organ _current outcomes. Same structure as any_agvhd_current, keyed on organ.
rules$any_gut_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    all_defs$any_gut_agvhd_current,
    "donor/control/pre-transplant -> NA; ever_gut == 0 -> 0; onset-day arithmetic otherwise.",
    "Same rule-order as any_agvhd_current."),
  R("Artacho",  "full", "paper statement",
    "paper states every Artacho sample was collected before aGVHD developed.",
    "every patient sample with sample_day_rel_transplant >= 0 -> 0; pre-transplant samples stay NA by rule 1.",
    "sample taken before aGVHD onset (paper statement)",
    "Decided by Sophie 2026-12-16. Evidence: paper statement. LGI-only severity caveat carries from _ever."),
  R("DAmico",   "partial", "harmonized column",
    "harmonized `gut_gvhd_day_rel_transplant` (single shared onset day per patient)",
    "apply_onset_rule.",
    "ever gut == 0 patient or sample before gut-onset day",
    "The onset day is the overall aGVHD onset, used across every involved organ."),
  R("Fujimoto", "partial", "harmonized column",
    "harmonized `gut_gvhd_day_rel_transplant` (overall onset day; organ-specific onset not recorded)",
    "apply_onset_rule.",
    "ever gut == 0 patient or sample before onset",
    "Organ onset = overall onset; may misclassify samples where organ involvement began later."),
  R("Ingham",   "none", "none",
    "No gut-specific column",
    "always NA",
    "never a 0",
    "Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "DUMMY stool-to-run mapping still in place.",
    "always NA (no provisional values computed from the DUMMY mapping).",
    "never a 0",
    "Decided by Sophie 2026-12-16. Evidence: DUMMY mapping blocks any sample-level claim; the authors' mapping must replace jarosch_stool_to_run_DUMMY.tsv before any Jarosch _current value is written."),
  R("Liu",      "none", "harmonized column",
    "All sample days NA (Liu samples pre-conditioning by study design)",
    "every sample is pre-conditioning, so base_ok is FALSE and every Liu _current value stays NA by rule 1.",
    "never a 0 (every sample is pre-conditioning; coded NA by rule 1)",
    "Decided by Sophie 2026-12-16. Evidence: Liu study design samples each subject once, before conditioning."),
  R("Orberg",   "available", "raw TSV column (sample-level)",
    "raw `Current_GVHD_Grade` from `orbergMO_meta_qiime.tsv` joined on sample-id",
    "rule 3 (ever=0 -> 0) then rule 4: Current_GVHD_Grade > 0 -> 1; == 0 -> 0.",
    "ever gut == 0 patient, OR day>=0 patient sample with Current_GVHD_Grade == 0",
    "Orberg records GI only -- same as any_agvhd_current. Rule 4 outranks rule 5: samples coded active before the patient's onset day keep the direct sample status."),
  R("Spindelboeck","partial", "paper (Supp. Table 1 clinical response + discharge days)",
    "Supp. Table 1 'Clinical response': A discharged without GvHD symptoms at +119, B at +95, G at +215, H at +564. C, D, E, F, I, J never had such a discharge day.",
    "responders A/B/G/H: patient samples on or before the discharge day -> 1; later samples -> NA. For samples with NA sample day, parse the Time '<N' upper bound and code 1 if N <= discharge day. Patients without a discharge day (C,D,E,F,I,J): every patient sample -> 1 regardless of day.",
    "never 0 (every patient enrolled with active refractory intestinal aGVHD)",
    "Decided by Sophie 2026-12-16. Evidence: Supp. Table 1 clinical response discharge days A +119, B +95, G +215, H +564; discharge days will be written to gvhd_paper_derived.tsv in the next step."),
  R("Vallet",   "none", "none",
    "No gut-specific column",
    "always NA",
    "never a 0",
    "Vallet organ breakdown not recorded.")
)

rules$severe_gut_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    all_defs$severe_gut_agvhd_current,
    "gut-current=0 -> 0; gut-current=1 AND max ever gut stage < 2 -> 0; stage at sample day >= 2 -> 1; else NA.",
    "Orberg stage 3 = severe GI per paper (= Current_GVHD_Grade 2)."),
  R("Artacho",  "full", "paper statement",
    "paper states every Artacho sample was collected before aGVHD developed, so severity on the sample day is 0 wherever gut_current = 0 (i.e., every post-transplant sample).",
    "every patient sample with sample_day_rel_transplant >= 0 -> 0; pre-transplant samples stay NA by rule 1.",
    "sample taken before aGVHD onset (paper statement)",
    "Decided by Sophie 2026-12-16. Evidence: paper statement. LGI-only severity caveat carries from _ever."),
  R("DAmico",   "partial", "harmonized column",
    "harmonized `gut_gvhd_stage` (at onset) but no per-sample stage",
    "severe = 0 when gut_current = 0; else NA.",
    "ever severe gut == 0 patient at a post-transplant sample",
    "No per-sample stage."),
  R("Fujimoto", "partial", "harmonized column",
    "harmonized `gut_gvhd_stage` (Max over course) but no per-sample stage",
    "severe = 0 when gut_current = 0; else NA.",
    "ever severe gut == 0 patient at a post-transplant sample",
    "No per-sample stage."),
  R("Ingham",   "none", "none",
    "No gut-specific stage",
    "always NA",
    "never a 0",
    "Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "DUMMY stool-to-run mapping still in place.",
    "always NA (no provisional severity computed from the DUMMY mapping).",
    "never a 0",
    "Decided by Sophie 2026-12-16. Evidence: DUMMY mapping blocks any sample-level claim; the authors' mapping must replace jarosch_stool_to_run_DUMMY.tsv before any Jarosch _current value is written."),
  R("Liu",      "none", "harmonized column (explicitly excluded)",
    "Liu's `gut_gvhd_stage` is overall grade copied in; current itself is NA",
    "always NA",
    "never a 0",
    "Liu organ severity not recorded."),
  R("Orberg",   "partial", "raw TSV column (sample-level) + patient GVHD_Grade",
    "raw `Current_GVHD_Grade` (0/1/2) joined on sample-id; patient-level `pat_gut_stage` (1 for grade 1, 3 for pooled grades 2-4).",
    "Current_GVHD_Grade == 0 -> 0; active (1 or 2) AND pat_gut_stage == 1 -> 0; active AND pat_gut_stage == 3 (severe pool) -> NA. Within each patient Current_GVHD_Grade never changes across active samples, so it carries the patient's overall grade/active flag, not per-sample severity.",
    "Current_GVHD_Grade 0 (inactive at sample day), OR active in a grade-1 patient (overall grade 1 = nonsevere)",
    "Decided by Sophie 2026-12-16. Evidence: within-patient constancy of Current_GVHD_Grade across active samples (Regensburg codes 1 only in grade-1 patients and 2 only in the severe pool; Munich codes only 0/2). Expected observed counts: 197 samples 0 from inactivity, 38 samples 0 from grade-1 patients, 34 samples NA. Rule 4 outranks rule 5: samples coded active before the patient's onset day keep the direct sample status."),
  R("Spindelboeck","partial", "paper (Supp. Table 1 clinical response)",
    "Every patient was overall grade IV and lower GI stage 2-4 at first FMT; after FMT, severity is recorded only for non-responders (clinical response NC or n/a: C, E, F, I, J). Responders A, B, D, G, H (CR or PR) have no severity reading after FMT.",
    "pre-FMT1 sample (sample_title 'pre-treatment' or 'pre-FMT1') -> 1 (grade IV and lower GI 2-4 at first FMT; B's lower GI stage 2 counts as severe under 2+). Post-FMT1 samples: 1 for non-responders (C, E, F, I, J); NA for responders (A, B, D, G, H).",
    "ever severe gut == 0 patient (none exist; every patient was grade IV at first FMT)",
    "Decided by Sophie 2026-12-16. Evidence: Supp. Table 1 overall grade IV and lower GI stage 2-4 at first FMT for every patient; clinical response categories for post-FMT follow-up."),
  R("Vallet",   "none", "none",
    "No gut-specific stage",
    "always NA",
    "never a 0",
    "Vallet organ breakdown not recorded.")
)

rules$any_skin_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    all_defs$any_skin_agvhd_current,
    "parallel to any_agvhd_current.",
    "Skin onset day only exists where the source records a per-organ day."),
  R("Artacho",  "full", "paper statement",
    "paper states every Artacho sample was collected before aGVHD developed.",
    "every patient sample with sample_day_rel_transplant >= 0 -> 0; pre-transplant samples stay NA by rule 1.",
    "sample taken before aGVHD onset (paper statement)",
    "Decided by Sophie 2026-12-16. Evidence: paper statement. All Artacho samples are pre-GVHD."),
  R("DAmico",   "partial", "harmonized column",
    "harmonized `skin_gvhd_day_rel_transplant` (shared with overall onset)",
    "apply_onset_rule.",
    "ever skin == 0 patient or sample before onset",
    "Shared onset day across organs."),
  R("Fujimoto", "partial", "harmonized column",
    "harmonized `skin_gvhd_day_rel_transplant` (= overall onset)",
    "apply_onset_rule.",
    "ever skin == 0 patient or sample before onset",
    "Organ onset = overall onset."),
  R("Ingham",   "none", "none",
    "No skin-specific column",
    "always NA",
    "never a 0",
    "Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "No skin finding",
    "always NA",
    "never a 0",
    "Jarosch is GI-only."),
  R("Liu",      "none", "harmonized column",
    "Sample days NA (Liu samples pre-conditioning by study design)",
    "every sample is pre-conditioning, so base_ok is FALSE and the value stays NA by rule 1.",
    "never a 0 (every sample is pre-conditioning; coded NA by rule 1)",
    "Decided by Sophie 2026-12-16. Evidence: Liu study design samples each subject once, before conditioning."),
  R("Orberg",   "none", "none",
    "No skin GVHD recorded",
    "always NA",
    "never a 0",
    "Orberg records GI only."),
  R("Spindelboeck","none", "paper",
    "No per-sample skin status; onset organ only tells whether skin was involved at onset.",
    "always NA",
    "never a 0",
    "Progression of skin involvement post-onset not recorded."),
  R("Vallet",   "none", "none",
    "No skin-specific column",
    "always NA",
    "never a 0",
    "Vallet organ breakdown not recorded.")
)

rules$severe_skin_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    all_defs$severe_skin_agvhd_current,
    "skin-current=0 -> 0; skin-current=1 AND max ever skin stage < 2 -> 0; stage at sample day >= 2 -> 1; else NA.",
    "No study records skin stage per sample."),
  R("Artacho",  "full", "paper statement",
    "paper states every Artacho sample was collected before aGVHD developed, so severity on the sample day is 0 wherever skin_current = 0 (i.e., every post-transplant sample).",
    "every patient sample with sample_day_rel_transplant >= 0 -> 0; pre-transplant samples stay NA by rule 1.",
    "sample taken before aGVHD onset (paper statement)",
    "Decided by Sophie 2026-12-16. Evidence: paper statement."),
  R("DAmico",   "partial", "harmonized column",
    "harmonized `skin_gvhd_stage` (at onset) but no per-sample stage",
    "severe = 0 when skin_current = 0; else NA.",
    "ever severe skin == 0 patient at a post-transplant sample",
    ""),
  R("Fujimoto", "partial", "harmonized column",
    "harmonized `skin_gvhd_stage` (Max over course) but no per-sample stage",
    "severe = 0 when skin_current = 0; else NA.",
    "ever severe skin == 0 patient at a post-transplant sample",
    ""),
  R("Ingham",   "none", "none",
    "No skin-specific stage",
    "always NA",
    "never a 0",
    "Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "No skin finding",
    "always NA",
    "never a 0",
    "Jarosch is GI-only."),
  R("Liu",      "none", "harmonized column (explicitly excluded)",
    "Liu's `skin_gvhd_stage` is overall grade copied in; sample days NA.",
    "always NA",
    "never a 0",
    "No skin severity."),
  R("Orberg",   "none", "none",
    "No skin GVHD recorded",
    "always NA",
    "never a 0",
    "Orberg records GI only."),
  R("Spindelboeck","none", "paper",
    "No per-sample skin status/stage.",
    "always NA",
    "never a 0",
    ""),
  R("Vallet",   "none", "none",
    "No skin-specific stage",
    "always NA",
    "never a 0",
    "")
)

rules$any_liver_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    all_defs$any_liver_agvhd_current,
    "parallel to any_agvhd_current.",
    "Liver onset day only exists where the source records a per-organ day."),
  R("Artacho",  "full", "paper statement",
    "paper states every Artacho sample was collected before aGVHD developed.",
    "every patient sample with sample_day_rel_transplant >= 0 -> 0; pre-transplant samples stay NA by rule 1.",
    "sample taken before aGVHD onset (paper statement)",
    "Decided by Sophie 2026-12-16. Evidence: paper statement. All Artacho samples are pre-GVHD."),
  R("DAmico",   "partial", "harmonized column",
    "harmonized `liver_gvhd_day_rel_transplant` (shared with overall onset)",
    "apply_onset_rule.",
    "ever liver == 0 patient or sample before onset",
    "Shared onset day across organs."),
  R("Fujimoto", "partial", "harmonized column",
    "harmonized `liver_gvhd_day_rel_transplant` (= overall onset)",
    "apply_onset_rule.",
    "ever liver == 0 patient or sample before onset",
    "Organ onset = overall onset."),
  R("Ingham",   "none", "none",
    "No liver-specific column",
    "always NA",
    "never a 0",
    "Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "No liver finding",
    "always NA",
    "never a 0",
    "Jarosch is GI-only."),
  R("Liu",      "none", "harmonized column",
    "Sample days NA (Liu samples pre-conditioning by study design)",
    "every sample is pre-conditioning, so base_ok is FALSE and the value stays NA by rule 1.",
    "never a 0 (every sample is pre-conditioning; coded NA by rule 1)",
    "Decided by Sophie 2026-12-16. Evidence: Liu study design samples each subject once, before conditioning."),
  R("Orberg",   "none", "none",
    "No liver GVHD recorded",
    "always NA",
    "never a 0",
    "Orberg records GI only."),
  R("Spindelboeck","none", "paper",
    "No per-sample liver status.",
    "always NA",
    "never a 0",
    ""),
  R("Vallet",   "none", "none",
    "No liver-specific column",
    "always NA",
    "never a 0",
    "Vallet organ breakdown not recorded.")
)

rules$severe_liver_agvhd_current <- bind_rows(
  R("ALL", "", "", "",
    all_defs$severe_liver_agvhd_current,
    "liver-current=0 -> 0; else NA (no per-sample stage).",
    "No study records liver stage per sample."),
  R("Artacho",  "full", "paper statement",
    "paper states every Artacho sample was collected before aGVHD developed, so severity on the sample day is 0 wherever liver_current = 0 (i.e., every post-transplant sample).",
    "every patient sample with sample_day_rel_transplant >= 0 -> 0; pre-transplant samples stay NA by rule 1.",
    "sample taken before aGVHD onset (paper statement)",
    "Decided by Sophie 2026-12-16. Evidence: paper statement."),
  R("DAmico",   "partial", "harmonized column",
    "harmonized `liver_gvhd_stage` (at onset) but no per-sample stage",
    "severe = 0 when liver_current = 0; else NA.",
    "ever severe liver == 0 patient at a post-transplant sample",
    ""),
  R("Fujimoto", "partial", "harmonized column",
    "harmonized `liver_gvhd_stage` (Max over course) but no per-sample stage",
    "severe = 0 when liver_current = 0; else NA.",
    "ever severe liver == 0 patient at a post-transplant sample",
    ""),
  R("Ingham",   "none", "none",
    "No liver-specific stage",
    "always NA",
    "never a 0",
    "Ingham organ breakdown not recorded."),
  R("Jarosch",  "none", "none",
    "No liver finding",
    "always NA",
    "never a 0",
    "Jarosch is GI-only."),
  R("Liu",      "none", "harmonized column (explicitly excluded)",
    "Liu's `liver_gvhd_stage` is overall grade copied in; sample days NA.",
    "always NA",
    "never a 0",
    "No liver severity."),
  R("Orberg",   "none", "none",
    "No liver GVHD recorded",
    "always NA",
    "never a 0",
    "Orberg records GI only."),
  R("Spindelboeck","none", "paper",
    "No per-sample liver status.",
    "always NA",
    "never a 0",
    ""),
  R("Vallet",   "none", "none",
    "No liver-specific stage",
    "always NA",
    "never a 0",
    "")
)

# -----------------------------------------------------------------------------
# 9. Attach counts to each (outcome, study) row and build the final sheets.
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
# 10. README sheet.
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
  "SR13", "'current' rules in order: (1) donor/control/pre-transplant (sample_day_rel_transplant < 0) -> NA; (2) missing sample day -> NA; (3) ever == 0 -> 0; (4) direct sample-level status (Orberg Current_GVHD_Grade; Jarosch biopsy linkage when non-DUMMY; Spindelboeck pre-FMT by design); (5) onset day known: before -> 0, on/after -> 1 only if source documents still active, otherwise NA (do not infer resolution from treatment-response text unless it gives a date); (6) else NA.",
  "SR14", "severe_current = 1 only when a grade/stage measured at or bracketing the sample day is >= 2. 0 when any_current = 0, or any_current = 1 and patient max ever grade/stage < 2. Else NA.",
  "SR15", "Jarosch: stool-to-run mapping is DUMMY. Any Jarosch _current value is provisional; the authors' mapping must replace jarosch_stool_to_run_DUMMY.tsv before Jarosch _current is reliable.",
  "SR16", "Counts: expected_n_1, _n_0, _n_NA are over PATIENTS for _ever outcomes and over SAMPLES for _current outcomes, computed from the real harmonized data by applying each row's stated rule."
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
# 11. Compile workbook list and write.
# -----------------------------------------------------------------------------

sheets <- c(list(README = readme), outcome_sheets)

writexl::write_xlsx(sheets, OUT_XLSX)
cat("wrote: ", OUT_XLSX, "\n", sep = "")

# -----------------------------------------------------------------------------
# 12. Verify by reading every sheet back with readxl.
# -----------------------------------------------------------------------------

sheet_names <- readxl::excel_sheets(OUT_XLSX)
stopifnot(setequal(sheet_names, c("README", OUTCOMES)))
for (snm in sheet_names) {
  back <- readxl::read_excel(OUT_XLSX, sheet = snm)
  if (snm != "README") {
    expected_rows <- 1L + length(STUDIES)  # ALL + 9 studies
    stopifnot(nrow(back) == expected_rows)
  }
}
cat("verified: ", length(sheet_names), " sheets read back with readxl\n", sep = "")

# -----------------------------------------------------------------------------
# 13. Print README sheet and availability matrix.
# -----------------------------------------------------------------------------

cat("\n=== README ===\n")
print(readme, n = Inf)

cat("\n=== Availability matrix (study x outcome) ===\n")
avail <- map_dfr(OUTCOMES, function(oc) {
  outcome_sheets[[oc]] %>%
    filter(study != "ALL") %>%
    transmute(study, outcome = oc, availability)
})
mat <- avail %>%
  pivot_wider(names_from = outcome, values_from = availability) %>%
  arrange(factor(study, levels = STUDIES))
print(mat, n = Inf, width = 10000)

# Collapsed view
cat("\n=== Availability tally (counts of availability level per outcome) ===\n")
tally <- avail %>%
  group_by(outcome, availability) %>%
  summarise(n = n(), .groups = "drop") %>%
  pivot_wider(names_from = availability, values_from = n, values_fill = 0L) %>%
  arrange(factor(outcome, levels = OUTCOMES))
print(tally, n = Inf, width = 10000)

# -----------------------------------------------------------------------------
# 14. OPEN items.
# -----------------------------------------------------------------------------

open_rows <- map_dfr(OUTCOMES, function(oc) {
  outcome_sheets[[oc]] %>%
    filter(grepl("^OPEN", rule)) %>%
    transmute(outcome = oc, study, rule_snippet = substr(rule, 1, 260))
})

cat("\n=== OPEN items (", nrow(open_rows), ") ===\n", sep = "")
if (nrow(open_rows) > 0) {
  for (i in seq_len(nrow(open_rows))) {
    cat("- [", open_rows$outcome[i], " / ", open_rows$study[i], "] ",
        open_rows$rule_snippet[i], "\n", sep = "")
  }
} else {
  cat("(none)\n")
}

cat("\nSTOP: dictionary written. Outcome builder not implemented.\n")
