# Harmonize metadata from six GVHD studies into one sample-level data frame.
#
# Design principles:
#   * sample-id is copied exactly and must be globally unique.
#   * person is a study-prefixed anonymized identifier generated from a saved
#     crosswalk (for example, Liu_01). Original patient codes are not retained
#     in the harmonized metadata.
#   * sex uses: male, female.
#   * binary outcomes use: 1 (event occurred), 0 (did not occur); NA means
#     unknown or not applicable.
#   * dates use ISO YYYY-MM-DD after to_schema() converts them to character.
#   * time variables are days relative to transplant day 0.
#   * timepoint is a coarse ordered phase label for the sample; see
#     harmonize_timepoint() for the shared day-based rules and the per-study
#     overrides documented in each harmonize_* function.
#   * overall aGVHD is not treated as organ GVHD unless the source identifies
#     that organ's involvement.
#   * every time-to-event outcome gets the same triple: <outcome> (1/0),
#     <outcome>_day_rel_transplant, and a severity column where the source
#     supports one. The outcomes are agvhd (overall acute), gut_gvhd,
#     skin_gvhd, liver_gvhd, cgvhd (chronic), death and relapse.
#   * event day columns are masked by their own event: a day is retained only
#     when that outcome equals 1, so censoring or diagnosis times are never
#     mistaken for event times.

suppressPackageStartupMessages({
  library(dplyr)
  library(lubridate)
  library(purrr)
  library(readr)
  library(stringr)
  library(tibble)
})

target_cols <- c(
  "sample-id",
  "study",
  "person",
  # sample_source distinguishes patient stool from donor stool and from
  # extraction controls. "donor" rows carry a donor-only person ID and have
  # recipient covariates/outcomes NA (Liu, OrbergMO, Spindelboek precedent).
  # "control" is used only for the Ingham blank extraction control (ERR2666947).
  "sample_source",
  "timepoint",
  # manual_exclude is "1" for every sample of a patient removed by hand (see
  # manual_exclusions), "0" otherwise. Merging_Metadata.qmd folds it into
  # `exclude`, together with donors, controls and samples after the first FMT.
  "manual_exclude",
  "sex",
  "age",
  "disease",
  "nutrition",
  "transplant_type",
  "transplant_date",
  "sample_date",
  "sample_day_rel_transplant",
  # Approximate day (days, relative to transplant), filled only where the
  # source has no exact day, so a non-NA value here always means approximate.
  # Never copied into sample_day_rel_transplant. Spindelboeck only.
  "sample_day_rel_transplant_approx",
  # Conditioning. The preparative regimen given before graft infusion, captured
  # on four axes: intensity (MAC/RIC/NMA), drug combination (sorted token
  # string), TBI flag, and serotherapy flag.
  "conditioning_intensity",
  "conditioning_regimen",
  "conditioning_tbi",
  "conditioning_serotherapy",
  # GVHD prophylaxis. gvhd_prophylaxis is the partner-agent category (the
  # axis most likely to act on the gut microbiome); gvhd_prophylaxis_cni is
  # the calcineurin inhibitor backbone identity.
  "gvhd_prophylaxis",
  "gvhd_prophylaxis_cni",
  # Overall acute GVHD. agvhd_grade is the composite Glucksberg/IBMTR grade.
  "agvhd",
  "agvhd_grade",
  "agvhd_day_rel_transplant",
  # Organ-specific acute GVHD. The _stage columns hold an organ stage for the
  # grade-per-organ studies (Artacho, DAmico, Fujimoto); Liu is the only study
  # that still contributes an overall grade through _stage for lack of an
  # organ-level column. See gvhd_stage_note in the decision log.
  "gut_gvhd",
  "gut_gvhd_stage",
  "gut_gvhd_day_rel_transplant",
  "skin_gvhd",
  "skin_gvhd_stage",
  "skin_gvhd_day_rel_transplant",
  "liver_gvhd",
  "liver_gvhd_stage",
  "liver_gvhd_day_rel_transplant",
  # Chronic GVHD. cgvhd_stage is 1 mild / 2 moderate / 3 severe.
  "cgvhd",
  "cgvhd_stage",
  "cgvhd_day_rel_transplant",
  # Engraftment landmarks. anc_engraftment = ANC >= 500/uL sustained;
  # platelet_engraftment = platelets >= 20,000/uL untransfused.
  "anc_engraftment",
  "anc_engraftment_day_rel_transplant",
  "platelet_engraftment",
  "platelet_engraftment_day_rel_transplant",
  "death",
  "death_date",
  "cause_of_death",
  "death_day_rel_transplant",
  "relapse",
  "relapse_day_rel_transplant",
  # End of observation window. Serves as the censoring time for subjects who
  # never experience a given event. Not masked by an event (unlike the outcome
  # day columns above) because every subject has an end-observation time.
  "end_observation_reason",
  "end_observation_day_rel_transplant",
  # Secondary post-transplant complications. Binary event flags, no
  # time-to-event columns. Heavy NA expected — most are single-study.
  "mucositis",
  "bloodstream_infection",
  "bronchiolitis_obliterans"
)

# Every column that must contain only "1", "0" or NA.
binary_outcome_cols <- c(
  "manual_exclude",
  "conditioning_tbi", "conditioning_serotherapy",
  "agvhd", "gut_gvhd", "skin_gvhd", "liver_gvhd", "cgvhd",
  "anc_engraftment", "platelet_engraftment",
  "death", "relapse",
  "mucositis", "bloodstream_infection", "bronchiolitis_obliterans"
)

# -----------------------------------------------------------------------------
# sample_source
#
# Distinguishes patient stool from donor stool and from extraction controls.
# A "donor" row carries a donor-only person ID and has every recipient-level
# covariate and outcome left NA (Liu precedent, re-used for OrbergMO and
# Spindelboek donor rows in round 2). A "control" row has person NA and every
# clinical column NA; today this covers only Ingham's blank extraction control
# ERR2666947.
# -----------------------------------------------------------------------------
sample_source_levels <- c("patient", "donor", "control")

# Study labels are the capitalized author surname with no year, matching the
# keys in Functions/study_colors.R. Liu carried a "Liu2017" suffix until
# 2026-08-19; it was dropped so every cohort labels the same way and plots can
# look colors up directly. Edit these constants if you prefer year suffixes.
study_labels <- c(
  artacho      = "Artacho",
  damico       = "DAmico",
  fujimoto     = "Fujimoto",
  ingham       = "Ingham",
  liu          = "Liu",
  vallet       = "Vallet",
  # Round 2 (wired in 2026-12-07). Canonical labels decided 2026-10-28:
  # the folder `OrbergMO2024` emits `Orberg` (held `#332288` for a future
  # OrbergSJ cohort with a distinct label); the folder `Spindelboek2021`
  # misspells the author but the canonical label is `Spindelboeck`.
  jarosch      = "Jarosch",
  orberg       = "Orberg",
  spindelboeck = "Spindelboeck"
)

# Person prefixes are deliberately separate from study labels so Liu2017 can
# produce person IDs such as Liu_01.
person_prefixes <- c(
  artacho      = "Artacho",
  damico       = "DAmico",
  fujimoto     = "Fujimoto",
  ingham       = "Ingham",
  liu          = "Liu",
  vallet       = "Vallet",
  jarosch      = "Jarosch",
  orberg       = "Orberg",
  spindelboeck = "Spindelboeck"
)

# Patients removed by hand. source_person is the patient code in the study's
# source metadata. Every sample of the patient gets manual_exclude = "1".
manual_exclusions <- tribble(
  ~study,         ~source_person, ~reason,
  "Spindelboeck", "H",            "aGVHD onset day 465, first FMT day 487; far outside every other patient's timeline (Sophie, 2026-12-31)"
)

# Coerce to character, add any missing target columns as NA, and order columns.
to_schema <- function(df) {
  df <- df %>% mutate(across(everything(), as.character))
  for (col in target_cols) {
    if (!col %in% names(df)) df[[col]] <- NA_character_
  }
  df[target_cols]
}

clean_chr <- function(x) {
  out <- str_squish(as.character(x))
  out[out %in% c("", "NA", "N/A", "NaN", "nan", "not available")] <- NA_character_
  out
}

as_num <- function(x) {
  suppressWarnings(as.numeric(clean_chr(x)))
}

# Accept either the dictionary name sample-id or the Liu example name ID.
ensure_sample_id <- function(df) {
  if ("sample-id" %in% names(df)) return(df)
  if ("ID" %in% names(df)) return(df %>% rename(`sample-id` = ID))
  stop("No sample identifier column found. Expected 'sample-id' or 'ID'.", call. = FALSE)
}

parse_date_flexible <- function(x) {
  x <- clean_chr(x)
  out <- suppressWarnings(as.Date(ymd_hms(x, quiet = TRUE, tz = "UTC")))

  idx <- is.na(out) & !is.na(x)
  if (any(idx)) out[idx] <- suppressWarnings(as.Date(ymd(x[idx], quiet = TRUE)))

  idx <- is.na(out) & !is.na(x)
  if (any(idx)) out[idx] <- suppressWarnings(as.Date(dmy(x[idx], quiet = TRUE)))

  out
}

harmonize_sex <- function(x) {
  key <- str_to_upper(clean_chr(x))
  case_when(
    is.na(key) ~ NA_character_,
    key %in% c("M", "MALE", "1") ~ "male",
    key %in% c("F", "FEMALE", "2") ~ "female",
    TRUE ~ NA_character_
  )
}

# Canonical binary coding for the event outcomes gut_gvhd, death and relapse.
# 1 = event occurred, 0 = event did not occur, NA = unknown or not applicable.
# Takes a logical (or a vector coercible to logical) so each study can express
# its own source-specific event test and get the shared coding for free.
harmonize_binary <- function(event) {
  event <- as.logical(event)
  case_when(
    is.na(event) ~ NA_character_,
    event ~ "1",
    TRUE ~ "0"
  )
}

# -----------------------------------------------------------------------------
# timepoint
#
# Coarse transplant-phase label for the sample. The shared rule bins the
# sample's day relative to transplant (day 0 = graft infusion):
#
#            day < -7   pre-conditioning
#      -7 <= day < -1   conditioning
#      -1 <= day <=  1  transplant
#       1 <  day < 14   pre-engraftment
#      14 <= day < 21   engraftment
#      21 <= day        follow-up
#
# Studies that do not supply a usable numeric day override this with a
# study-specific rule inside their harmonize_* function (Liu, Fujimoto 'pre',
# Vallet pre-transplant samples). Those overrides are documented at the point
# of use.
# -----------------------------------------------------------------------------
timepoint_levels <- c(
  "pre-conditioning",
  "conditioning",
  "transplant",
  "pre-engraftment",
  "engraftment",
  "follow-up"
)

# -----------------------------------------------------------------------------
# GVHD organ involvement
#
# Studies split into two families:
#
#   * grade-per-organ (Artacho, DAmico, Fujimoto) supply a separate 0-4 stage
#     for gut, skin and liver. Organ involvement is stage > 0 and the stage
#     column is a true organ stage. Fujimoto's stages are MAXIMUM stages over
#     the aGVHD course (Supplementary Table 2), parsed in
#     Fujimoto2024/Metadata/Parsing_metadata.qmd as `AGVHD_<Organ>_MaxStage`;
#     the organ onset day stays the overall onset day (an earliest-possible
#     day for each organ), and patient 045 is max grade II with gut stage 3
#     in the source (authors' inconsistency, kept as published).
#   * organ-list (Liu) supplies one overall aGVHD grade plus a list of involved
#     organs, e.g. "skin, upper gut". Involvement is membership in that list,
#     and the overall grade and overall onset day are applied to every organ
#     named in the list. Liu is the only remaining member of this family after
#     the 2026-12-03 Fujimoto correction moved it to the grade-per-organ family.
#
# Studies with neither (Ingham, Vallet) leave all organ columns NA and populate
# only the overall agvhd triple.
# -----------------------------------------------------------------------------

# Regexes are matched against the lower-cased organ list. "gut" deliberately
# also matches Liu's "upper gut": upper and lower GI involvement are combined
# into the single gut_gvhd outcome.
organ_patterns <- c(gut = "gut", skin = "skin", liver = "liver")

# Returns a logical: is this organ involved? Requires the study's overall aGVHD
# event so that a documented aGVHD-negative patient becomes FALSE (a confirmed
# negative) rather than NA, while an aGVHD-positive patient with no recorded
# organ list stays NA (genuinely unknown).
organ_involved <- function(agvhd_event, organ_text, pattern) {
  agvhd_event <- as.logical(agvhd_event)
  organ <- str_to_lower(clean_chr(organ_text))
  case_when(
    !is.na(agvhd_event) & !agvhd_event ~ FALSE,
    is.na(organ) ~ NA,
    str_detect(organ, pattern) ~ TRUE,
    TRUE ~ FALSE
  )
}

# Liu records severity as free text on the IBMTR scale. "no" is an explicit
# aGVHD-negative. "yes" and "suspected" mean aGVHD occurred but was never
# assigned a grade, so they become NA rather than being forced onto the scale.
parse_liu_agvhd_grade <- function(x) {
  key <- str_to_lower(clean_chr(x))
  case_when(
    is.na(key) ~ NA_real_,
    key == "no" ~ 0,
    key == "grade i" ~ 1,
    key == "grade ii" ~ 2,
    key == "grade iii" ~ 3,
    key == "grade iv" ~ 4,
    TRUE ~ NA_real_
  )
}

# Chronic GVHD severity on a shared 1-3 scale. Liu reports Shulman-style
# "Stage 1/2/3"; Vallet reports NIH consensus "mild/moderate/severe". These are
# different instruments that happen to share a three-level ordinal structure;
# they are aligned here so cgvhd_stage is usable across studies, and the
# instrument difference is recorded in the decision log.
harmonize_cgvhd_stage <- function(x) {
  key <- str_to_lower(clean_chr(x))
  case_when(
    is.na(key) ~ NA_real_,
    key %in% c("mild", "stage 1", "1") ~ 1,
    key %in% c("moderate", "stage 2", "2") ~ 2,
    key %in% c("severe", "stage 3", "3") ~ 3,
    TRUE ~ NA_real_
  )
}

harmonize_timepoint <- function(day) {
  day <- as.numeric(day)
  case_when(
    is.na(day) ~ NA_character_,
    day < -7 ~ "pre-conditioning",
    day < -1 ~ "conditioning",
    day <= 1 ~ "transplant",
    day < 14 ~ "pre-engraftment",
    day < 21 ~ "engraftment",
    TRUE ~ "follow-up"
  )
}

# -----------------------------------------------------------------------------
# disease
#
# Each study's own diagnosis label, spelled out in English with its most common
# interpretation and with spelling mistakes corrected. There is NO grouping
# across studies: "ALL, T-cell" stays "T-cell acute lymphoblastic leukemia" and
# Fujimoto's broad "AL" stays "acute leukemia", so that groupings can be chosen
# later with clinical input (decided with Sophie 2026-12-04; replaces the
# earlier shared vocabulary of 28 grouped values).
#
# disease_labels is the complete crosswalk: one row per study and exact source
# label (after clean_chr(), with the invisible U+200E mark removed). A source
# label without a row returns NA and is listed by the QA table
# unmapped_disease_values, so a new label can never pass through silently.
# Abbreviation keys come from each paper (cited in the note column); the
# round 2 rows (jarosch, orberg, spindelboeck) are ready for when those
# studies are wired in.
#
# Source columns: Artacho Disease; DAmico Diagnosis; Fujimoto Disease; Ingham
# disease; Liu disease (donor rows -> "none"); Vallet diagnosis2, falling back
# to the French free text diag.other where diagnosis2 is blank.
# -----------------------------------------------------------------------------
disease_labels <- tribble(
  ~study,         ~source,                                   ~disease,                                                              ~note,
  # Artacho: Table S1 footnote (b) gives every abbreviation.
  "artacho",      "ALL",                                     "acute lymphoblastic leukemia",                                        "",
  "artacho",      "AML",                                     "acute myeloid leukemia",                                              "",
  "artacho",      "BMA",                                     "bone marrow aplasia",                                                 "S1 (b): bone marrow aplasia",
  "artacho",      "CML",                                     "chronic myeloid leukemia",                                            "",
  "artacho",      "HD",                                      "Hodgkin lymphoma",                                                    "S1 (b): Hodgkin's Disease",
  "artacho",      "MDS",                                     "myelodysplastic syndrome",                                            "",
  "artacho",      "MDS/MPS",                                 "myelodysplastic/myeloproliferative neoplasm",                         "S1 (b): combined myelodysplastic/myeloproliferative syndrome",
  "artacho",      "MM",                                      "multiple myeloma or other plasma cell disorder",                      "S1 (b): Multiple Myeloma & Plasma cell disorders",
  "artacho",      "MPS",                                     "myeloproliferative neoplasm",                                         "S1 (b): myeloproliferative syndromes",
  "artacho",      "NHL",                                     "non-Hodgkin lymphoma",                                                "",
  "artacho",      "OAL",                                     "other acute leukemia",                                                "S1 (b): other acute leukemias",
  "artacho",      "SAL",                                     "secondary acute leukemia",                                            "S1 (b)",
  # DAmico: Supplementary Table 2.
  "damico",       "ALL B",                                   "B-cell acute lymphoblastic leukemia",                                 "",
  "damico",       "ALL T",                                   "T-cell acute lymphoblastic leukemia",                                 "",
  "damico",       "AML",                                     "acute myeloid leukemia",                                              "",
  "damico",       "CGD",                                     "chronic granulomatous disease",                                       "",
  "damico",       "HLH",                                     "hemophagocytic lymphohistiocytosis",                                  "",
  "damico",       "JMML",                                    "juvenile myelomonocytic leukemia",                                    "",
  "damico",       "MDS",                                     "myelodysplastic syndrome",                                            "",
  "damico",       "RCC",                                     "refractory cytopenia of childhood",                                   "supplement spells it out",
  "damico",       "TM",                                      "thalassemia major",                                                   "",
  # Fujimoto: Supplementary Table 1 categories (broad by design).
  "fujimoto",     "AL",                                      "acute leukemia",                                                      "Supp. Table 1: acute leukaemia",
  "fujimoto",     "Lymphoma",                                "malignant lymphoma",                                                  "Supp. Table 1",
  "fujimoto",     "MDS/MPN",                                 "myelodysplastic syndrome or myeloproliferative neoplasm",             "a category (26% of patients), not the MDS/MPN overlap",
  "fujimoto",     "Other disease",                           "other disease",                                                       "Supp. Table 1",
  # Ingham: IBMTR disease names.
  "ingham",       "ALL, T-cell",                                              "T-cell acute lymphoblastic leukemia",                 "",
  "ingham",       "ALL, null cell (early pre-B)",                             "pro-B (null cell) acute lymphoblastic leukemia",      "",
  "ingham",       "cALL (pre-B)",                                             "common (pre-B) acute lymphoblastic leukemia",         "",
  "ingham",       "AML or ANLL, not otherwise specified",                     "acute myeloid leukemia, not otherwise specified",     "",
  "ingham",       "AMML, M4 myelomonocytic",                                  "acute myelomonocytic leukemia (FAB M4)",              "",
  "ingham",       "JMML (Juv CML) (Ph neg.)",                                 "juvenile myelomonocytic leukemia",                    "",
  "ingham",       "MDS, Myelodysplastic disorder unspec",                     "myelodysplastic syndrome, unspecified",               "",
  "ingham",       "NHL, diffuse large cell",                                  "diffuse large cell non-Hodgkin lymphoma",             "",
  "ingham",       "Precurser T-lymphoblastic lymphoma/leukemia",              "precursor T-lymphoblastic lymphoma/leukemia",         "spelling corrected (Precurser)",
  "ingham",       "Unspecified leukemia",                                     "leukemia, unspecified",                               "",
  "ingham",       "Severe aplastic anemia",                                   "severe aplastic anemia",                              "",
  "ingham",       "Absence of T and B cells (SCID)",                          "severe combined immunodeficiency (T-B- SCID)",        "",
  "ingham",       "CD40 ligand deficiency (Hyper-IgM syndrome)",              "CD40 ligand deficiency (hyper-IgM syndrome)",         "",
  "ingham",       "Fam. erythrophagocytic lymphohistiocytosis (HLH, FEL)",    "familial hemophagocytic lymphohistiocytosis",         "",
  "ingham",       "Hurler syndrom (IH)",                                      "Hurler syndrome (mucopolysaccharidosis type IH)",     "spelling corrected (syndrom)",
  "ingham",       "Osteopetrosis (malignant inf osteopetrosis)",              "malignant infantile osteopetrosis",                   "",
  # Liu: Table 1 legend.
  "liu",          "AA",                                      "aplastic anemia",                                                     "",
  "liu",          "ALL",                                     "acute lymphoblastic leukemia",                                        "",
  "liu",          "AML",                                     "acute myeloid leukemia",                                              "",
  "liu",          "CLL",                                     "chronic lymphocytic leukemia",                                        "",
  "liu",          "CML",                                     "chronic myeloid leukemia",                                            "",
  "liu",          "HD",                                      "Hodgkin lymphoma",                                                    "Table 1: Hodgkin's lymphoma",
  "liu",          "MDS",                                     "myelodysplastic syndrome",                                            "",
  "liu",          "NHL",                                     "non-Hodgkin lymphoma",                                                "",
  "liu",          "TCL",                                     "T-cell leukemia/lymphoma",                                            "Table 1 legend",
  # Vallet: diagnosis2, plus the one more specific diag.other (French) value.
  "vallet",       "ALL",                                     "acute lymphoblastic leukemia",                                        "",
  "vallet",       "AML",                                     "acute myeloid leukemia",                                              "",
  "vallet",       "Biphenotypic leukemia",                   "biphenotypic acute leukemia",                                         "diag.other: LEUCEMIE AIGUE BIPHENOTYPIQUE",
  "vallet",       "CLL",                                     "chronic lymphocytic leukemia",                                        "",
  "vallet",       "CML",                                     "chronic myeloid leukemia",                                            "",
  "vallet",       "CMML",                                    "chronic myelomonocytic leukemia",                                     "",
  "vallet",       "Dual Hemopathy",                          "chronic myelomonocytic leukemia with T-lymphoblastic lymphoma",       "diag.other: LMMC associee a un lymphome lymphoblastique T",
  "vallet",       "Hodgkin",                                 "Hodgkin lymphoma",                                                    "",
  "vallet",       "MDS",                                     "myelodysplastic syndrome",                                            "",
  "vallet",       "Myelofibrosis",                           "myelofibrosis",                                                       "",
  "vallet",       "NHL",                                     "non-Hodgkin lymphoma",                                                "",
  "vallet",       "SARCOME GRANULOCYTAIRE",                  "myeloid sarcoma",                                                     "French: granulocytic sarcoma; diagnosis2 says AML",
  # Round 2 (not yet wired into harmonize_all).
  "jarosch",      "ALL",                                     "acute lymphoblastic leukemia",                                        "",
  "jarosch",      "AML",                                     "acute myeloid leukemia",                                              "",
  "jarosch",      "B-NHL",                                   "B-cell non-Hodgkin lymphoma",                                         "",
  "jarosch",      "Hdogkin",                                 "Hodgkin lymphoma",                                                    "spelling corrected",
  "jarosch",      "Hodgkin",                                 "Hodgkin lymphoma",                                                    "",
  "jarosch",      "MDS",                                     "myelodysplastic syndrome",                                            "",
  "jarosch",      "MDS/MPN",                                 "myelodysplastic/myeloproliferative neoplasm",                         "",
  "jarosch",      "MPN",                                     "myeloproliferative neoplasm",                                         "",
  "jarosch",      "T-NHL",                                   "T-cell non-Hodgkin lymphoma",                                         "",
  "orberg",     "ALL",                                     "acute lymphoblastic leukemia",                                        "",
  "orberg",     "AML",                                     "acute myeloid leukemia",                                              "",
  "orberg",     "BPDCN",                                   "blastic plasmacytoid dendritic cell neoplasm",                        "",
  "orberg",     "CAEBV/Immunodeficiency",                  "chronic active Epstein-Barr virus infection / immunodeficiency",      "",
  "orberg",     "CLL",                                     "chronic lymphocytic leukemia",                                        "",
  "orberg",     "CML",                                     "chronic myeloid leukemia",                                            "",
  "orberg",     "CMML",                                    "chronic myelomonocytic leukemia",                                     "",
  "orberg",     "MDS",                                     "myelodysplastic syndrome",                                            "",
  "orberg",     "MDS/MPN",                                 "myelodysplastic/myeloproliferative neoplasm",                         "",
  "orberg",     "MM",                                      "multiple myeloma",                                                    "",
  "orberg",     "Myelom",                                  "multiple myeloma",                                                    "German",
  "orberg",     "MPS",                                     "myeloproliferative neoplasm",                                         "myeloproliferative syndrome",
  "orberg",     "Myelofibrose",                            "myelofibrosis",                                                       "German",
  "orberg",     "Myelosarkom",                             "myeloid sarcoma",                                                     "German",
  "orberg",     "NHL",                                     "non-Hodgkin lymphoma",                                                "",
  "orberg",     "OMF",                                     "primary myelofibrosis",                                               "German Osteomyelofibrose",
  "orberg",     "OMF nach ET",                             "post-essential thrombocythemia myelofibrosis",                        "German: OMF after ET",
  "orberg",     "T-NHL",                                   "T-cell non-Hodgkin lymphoma",                                         "",
  "orberg",     "T-PLL",                                   "T-cell prolymphocytic leukemia",                                      "",
  "orberg",     "sAA",                                     "severe aplastic anemia",                                              "",
  "spindelboeck", "AML",                                     "acute myeloid leukemia",                                              "",
  "spindelboeck", "MDS",                                     "myelodysplastic syndrome",                                            "",
  "spindelboeck", "Multiple myeloma",                        "multiple myeloma",                                                    "",
  "spindelboeck", "PMF",                                     "primary myelofibrosis",                                               "Supp. Table 1 abbreviations",
  "spindelboeck", "Secondary AML/MDS",                       "secondary acute myeloid leukemia following myelodysplastic syndrome", ""
)

# Source column(s) for each study. With several columns, an earlier column is
# used only where its value has a row in disease_labels; the LAST column is the
# main source and is used otherwise, so its unmapped values still reach QA.
# Vallet: the French free text diag.other is used only where it is more
# specific than diagnosis2 and mapped (one patient: diagnosis2 "AML",
# diag.other "SARCOME GRANULOCYTAIRE" -> myeloid sarcoma).
disease_source_columns <- list(
  artacho      = "Disease",
  damico       = "Diagnosis",
  fujimoto     = "Disease",
  ingham       = "disease",
  liu          = "disease",
  vallet       = c("diag.other", "diagnosis2"),
  jarosch      = "Diagnosis",
  orberg       = "Disease",
  spindelboeck = "diagnosis"
)

# Cleaned lookup key: clean_chr() plus removal of the invisible U+200E mark.
disease_source_key <- function(x) {
  str_squish(str_remove_all(clean_chr(x), "‎"))
}

# The study's source key for every row of df.
disease_source_key_for <- function(df, study) {
  cols <- disease_source_columns[[study]]
  known <- disease_labels$source[disease_labels$study == study]
  keys <- lapply(cols, function(col) {
    if (col %in% names(df)) disease_source_key(df[[col]]) else rep(NA_character_, nrow(df))
  })
  n <- length(keys)
  # Earlier columns count only where mapped; the last column always counts.
  keys[-n] <- lapply(keys[-n], function(k) if_else(k %in% known, k, NA_character_))
  Reduce(coalesce, keys)
}

harmonize_disease <- function(key, study, donor = FALSE) {
  map <- disease_labels[disease_labels$study == study, ]
  out <- map$disease[match(key, map$source)]
  donor <- rep_len(replace(as.logical(donor), is.na(donor), FALSE), length(out))
  out[donor] <- "none"
  out
}

# Canonical vocabulary for conditioning intensity.
conditioning_intensity_levels <- c("MAC", "RIC", "NMA")

# Canonical vocabularies for the two GVHD prophylaxis columns.
# cni-mmf-ptcy covers post-transplant cyclophosphamide + CNI + MMF (PTCy
# regimens). Used only by round 2 studies (Jarosch, Spindelboek patient E
# second HSCT); no round 1 study emits it, but the level is registered here
# so cross-study QA tables accept it once round 2 is wired in.
gvhd_prophylaxis_levels <- c(
  "cni-mtx", "cni-mmf", "cni-mmf-ptcy", "cni-steroid", "cni-alone", "other"
)
gvhd_prophylaxis_cni_levels <- c("cyclosporine", "tacrolimus")

# -----------------------------------------------------------------------------
# nutrition
#
# Nutritional support received during the transplant course (decided
# 2026-12-03 with Sophie). This is a course-level exposure, not status at
# sampling, so samples drawn before transplant are not covered and get NA
# regardless of what the patient-level source column holds. Per-study
# source encodings and the pre-transplant masks:
#
#   Artacho  "Yes" / "No" in Parenteral.Nutrition → parenteral / oral.
#            "No" means "did not receive parenteral nutrition" (Table S1
#            Yes/No column, Table S4 footnote c). Oral intake is the
#            default assumption for an adult allo-HSCT cohort with no
#            enteral or tube feeding column; it is not enteral. Pre-
#            transplant samples (Timepoint <= 0, 104 samples) get NA.
#   DAmico   The paper's trial groups are assigned per patient by rule
#            (Methods 2.1: EN group = enteral > 7 days post-HSCT; PN group
#            = total PN or EN < 7 days), and every result uses those
#            groups. The TSV encodes the group in the Patient prefix: E
#            → enteral, P → parenteral. The study is NOT randomized (PN
#            patients were matched to EN patients). Three patients
#            (E10, P6, P9) had a short EN window then PN; the EN/PN-token
#            rule previously labelled them "mixed", which drops the
#            paper's own group assignment and is replaced here. "mixed"
#            stays in nutrition_levels but is now unused. The 20 PRE
#            samples (identified by the PRE label in HostID, not by
#            day <= 0, since P7's PRE sample now reads as day 0) get NA.
#   Vallet   French "parenterale" → parenteral; "enteral" and "oral" pass
#            through. Samples with j.hsct < 0 (21 samples, 19 of which
#            currently carry a value) get NA.
# -----------------------------------------------------------------------------
# "mixed" is kept for schema stability but is no longer emitted by any
# round 1 study after the 2026-12-03 nutrition rule change.
nutrition_levels <- c("parenteral", "enteral", "mixed", "oral")

harmonize_nutrition <- function(x) {
  key <- str_to_lower(clean_chr(x))
  case_when(
    is.na(key) ~ NA_character_,
    key %in% c("parenteral", "parenterale") ~ "parenteral",
    key == "enteral" ~ "enteral",
    key == "mixed"   ~ "mixed",
    key == "oral"    ~ "oral",
    TRUE ~ NA_character_
  )
}

# -----------------------------------------------------------------------------
# transplant_type
#
# Stem cell source / transplant type. Per-study codes handled:
#   Artacho  numeric 1/2/3 in Transplant.source
#   DAmico   "BM" / "PBSC" in Stem_cell_source
#   Fujimoto "BM" / "PB" / "CB" in Graft_Type
#   Ingham   "BM" / "PBSC" / "UC" / "BM_UC" in transplant_type (source column)
#   Liu      "pbsc" / "marrow" / "cord+cord" in donor_source; donors → "none"
#   Vallet   "PBC" / "cord blood" / "bone marrow" in csh_type
# -----------------------------------------------------------------------------
transplant_type_levels <- c(
  "none",
  "bone marrow",
  "umbilical cord blood",
  "peripheral blood stem cells",
  "bone marrow and umbilical cord blood"
)

harmonize_transplant_type <- function(x) {
  key <- str_to_lower(clean_chr(x))
  case_when(
    is.na(key)                                       ~ NA_character_,
    key == "none"                                    ~ "none",
    key == "bone marrow"                             ~ "bone marrow",
    key == "umbilical cord blood"                    ~ "umbilical cord blood",
    key == "peripheral blood stem cells"             ~ "peripheral blood stem cells",
    key == "bone marrow and umbilical cord blood"    ~ "bone marrow and umbilical cord blood",
    TRUE ~ NA_character_
  )
}

harmonize_liu_cause_of_death <- function(x) {
  key <- str_to_lower(clean_chr(x))
  case_when(
    is.na(key) ~ NA_character_,
    key == "relapse" ~ "relapse",
    key %in% c("relapse/resipatory", "relapse/respiratory") ~
      "relapse; respiratory failure",
    key == "sepsis" ~ "sepsis",
    key == "sepsis/ards/gvhd" ~
      "sepsis; acute respiratory distress syndrome; graft-versus-host disease",
    key == "agvhd/infection" ~
      "acute graft-versus-host disease; infection",
    key == "respiratory failure" ~ "respiratory failure",
    key == "ards/respiratory failure" ~
      "acute respiratory distress syndrome; respiratory failure",
    key == "septic shock" ~ "septic shock",
    TRUE ~ str_replace_all(key, "/", "; ")
  )
}

make_person_crosswalk <- function(x, study, prefix, source_column) {
  keys <- clean_chr(x)
  keys <- keys[!is.na(keys)]
  keys <- str_sort(unique(keys), numeric = TRUE)
  width <- max(2L, nchar(length(keys)))
  fmt <- paste0(prefix, "_%0", width, "d")

  tibble(
    study = study,
    source_column = source_column,
    original_person = keys,
    person = sprintf(fmt, seq_along(keys))
  )
}

lookup_person <- function(x, crosswalk, study) {
  rows <- crosswalk$study == study
  keys <- crosswalk$original_person[rows]
  values <- crosswalk$person[rows]
  unname(values[match(clean_chr(x), keys)])
}

assert_sample_ids_preserved <- function(input, output, study) {
  expected <- as.character(input[["sample-id"]])
  observed <- output[["sample-id"]]
  if (!identical(expected, observed)) {
    stop("sample-id changed during harmonization for study: ", study, call. = FALSE)
  }
}

harmonize_artacho <- function(df, person_crosswalk) {
  df <- ensure_sample_id(df)
  transplant_date <- parse_date_flexible(df[["date.of.transplant"]])
  sample_day <- as_num(df[["Timepoint"]])

  # Grade-per-organ study: gut, skin and liver each carry their own 0-4 organ
  # stage, and GVHD_grade is the overall composite. No aGVHD onset date or day
  # is recorded anywhere in the source, so every *_day_rel_transplant column in
  # the acute GVHD block stays NA. Chronic GVHD is not recorded at all.
  overall_grade <- as_num(df[["GVHD_grade"]])
  gut_stage <- as_num(df[["gut_gvhd_grade"]])
  skin_stage <- as_num(df[["skin_gvhd_grade"]])
  liver_stage <- as_num(df[["liver_GVHD_grade"]])
  # Conditioning intensity comes from Myelosuppression (0/98 samples,
  # 1/74 samples; 60 and 45 patients): Table S1 footnote (e) decodes the
  # column as "0 = complete; 1 = reduced", a second footnote calls the groups
  # "intense" vs "reduced" myelosuppression treatment, and Methods list
  # "conditioning intensity, either reduced or complete" (citing Bacigalupo
  # 2009). 0 -> MAC, 1 -> RIC. Caveat: "reduced" per Bacigalupo may include
  # NMA, which the source does not separate. Conditioning_regimen, TBI and
  # serotherapy are not recorded in the source and stay NA via to_schema().
  myelo_src <- as.integer(df[["Myelosuppression"]])
  intensity_artacho <- case_when(
    is.na(myelo_src) ~ NA_character_,
    myelo_src == 0L  ~ "MAC",
    myelo_src == 1L  ~ "RIC",
    TRUE             ~ NA_character_
  )

  # Secondary outcomes: only Mucositis (Yes/No).
  # bloodstream_infection and bronchiolitis_obliterans not recorded → NA.
  mucositis_artacho <- harmonize_binary(
    str_to_lower(clean_chr(df[["Mucositis"]])) == "yes"
  )

  # gvhd_prophylaxis / gvhd_prophylaxis_cni: no prophylaxis column in the
  # source at all → both stay NA via to_schema().

  # Parenteral.Nutrition is Yes/No with no NAs; Yes -> parenteral, No -> oral
  # (not enteral — "No" means "did not receive parenteral nutrition" per
  # Table S1 Yes/No column and Table S4 footnote c; nothing in the paper
  # supports enteral tube feeding, so oral is the default for this cohort,
  # decided with Sophie 2026-12-03). Nutrition is a course-level exposure,
  # so pre-transplant samples (Timepoint <= 0, 104 of 172) get NA.
  pn_flag <- str_to_lower(clean_chr(df[["Parenteral.Nutrition"]]))
  nutrition_artacho <- if_else(
    !is.na(sample_day) & sample_day <= 0,
    NA_character_,
    harmonize_nutrition(case_when(
      pn_flag == "yes" ~ "parenteral",
      pn_flag == "no"  ~ "oral",
      TRUE             ~ NA_character_
    ))
  )
  # Transplant.source is numeric: 1 = bone marrow, 2 = umbilical cord blood,
  # 3 = peripheral blood stem cells. No NAs.
  tx_src <- as_num(df[["Transplant.source"]])
  transplant_type_artacho <- harmonize_transplant_type(case_when(
    tx_src == 1 ~ "bone marrow",
    tx_src == 2 ~ "umbilical cord blood",
    tx_src == 3 ~ "peripheral blood stem cells",
    TRUE        ~ NA_character_
  ))

  out <- df %>%
    transmute(
      `sample-id` = as.character(.data[["sample-id"]]),
      study = study_labels[["artacho"]],
      person = lookup_person(.data[["Patient"]], person_crosswalk, study_labels[["artacho"]]),
      sample_source = "patient",
      # Timepoint is an exact day relative to transplant, so the shared rule
      # applies. Timepoint_Class (pre/post) is not used: the numeric day is
      # more precise and splits 'post' into pre-engraftment and engraftment.
      timepoint = harmonize_timepoint(sample_day),
      sex = harmonize_sex(.data[["Gender"]]),
      age = as_num(.data[["Age"]]),
      disease = harmonize_disease(disease_source_key_for(df, "artacho"), "artacho"),
      nutrition = nutrition_artacho,
      transplant_type = transplant_type_artacho,
      transplant_date = transplant_date,
      sample_date = transplant_date + as.integer(sample_day),
      sample_day_rel_transplant = sample_day,
      conditioning_intensity = intensity_artacho,
      agvhd = harmonize_binary(overall_grade > 0),
      agvhd_grade = overall_grade,
      gut_gvhd = harmonize_binary(gut_stage > 0),
      gut_gvhd_stage = gut_stage,
      skin_gvhd = harmonize_binary(skin_stage > 0),
      skin_gvhd_stage = skin_stage,
      liver_gvhd = harmonize_binary(liver_stage > 0),
      liver_gvhd_stage = liver_stage,
      mucositis = mucositis_artacho
    ) %>%
    to_schema()

  assert_sample_ids_preserved(df, out, study_labels[["artacho"]])
  out
}

harmonize_damico <- function(df, person_crosswalk) {
  df <- ensure_sample_id(df)
  sample_day <- as_num(df[["Timepoint"]])
  outcome_100 <- str_to_lower(clean_chr(df[["Outcome_at_100"]]))
  # PRE samples are identified by the "PRE" tag in HostID (20 rows, 1 per
  # patient), not by day <= 0, because P7's PRE sample now reads as day 0
  # after the Figure 1 correction (DAmico2019/Metadata/Parsing_metadata.qmd,
  # see the 2026-12-03 audit and the 2026-12-07 corrections entry).
  is_pre_sample <- str_detect(clean_chr(df[["HostID"]]), "PRE")
  # E prefix -> enteral group, P prefix -> parenteral group (Methods 2.1
  # group rule).
  patient_prefix <- str_to_upper(str_sub(clean_chr(df[["Patient"]]), 1L, 1L))

  # Grade-per-organ study, but unlike Artacho it records a single aGVHD onset
  # day (gvhd_day = day of first clinical aGVHD diagnosis, any organ) and no
  # overall grade. gvhd_day is therefore applied to every organ the patient has
  # a non-zero stage for: a patient with both gut and skin involvement gets the
  # same onset day on both outcomes. That is the source's resolution -- it does
  # not distinguish which organ presented first. agvhd_grade stays NA because
  # no composite grade exists. Chronic GVHD is not recorded.
  gut_stage <- as_num(df[["gut_gvhd_grade"]])
  skin_stage <- as_num(df[["Skin_gvhd_grade"]])
  liver_stage <- as_num(df[["liver_gvhd_grade"]])
  # Conditioning. Conditioning_regimen is the preparative regimen (see below).
  # conditioning_intensity = MAC for all 104 samples (decided 2026-12-04 with
  # Sophie). The paper does NOT label the regimens "myeloablative" (Table S2
  # header is just "Conditioning regimen"), so the earlier "manuscript asserts
  # MAC" rationale was wrong. New rationale: the EN group's regimens
  # (Bu/TT/Flu, Bu/TT/Cy, Treo/TT/Flu) are conventionally myeloablative, and
  # the Methods say the PN group was matched to the EN group on conditioning
  # regimen (among other variables), so the same label is applied to both.
  # Weakest case: P7 (Cy/Flu/TBI, 5 samples) has no EN-group counterpart and
  # no TBI dose; labelled MAC by inference, flagged in the decision log.
  # conditioning_serotherapy -> NA (not reported; 4 haploidentical BM
  # transplants make "no ATG" unverifiable).
  dm_cond_src <- str_to_upper(str_squish(clean_chr(df[["Conditioning_regimen"]])))
  dm_regimen <- case_when(
    is.na(dm_cond_src)                    ~ NA_character_,
    dm_cond_src == "BU, TT, FLUDARA"     ~ "bu/flu/thio",
    dm_cond_src == "BU, EDX, L-PAM"      ~ "bu/cy/mel",
    dm_cond_src == "BU, TT, EDX"         ~ "bu/cy/thio",
    dm_cond_src == "TREO, TT, FLUDARA"   ~ "flu/thio/treo",
    # TBI is stripped from the regimen string into conditioning_tbi.
    dm_cond_src == "EDX, FLUDARA, TBI"   ~ "cy/flu",
    dm_cond_src == "TREO, TT, EDX"       ~ "cy/thio/treo",
    TRUE                                  ~ NA_character_
  )
  dm_tbi <- harmonize_binary(str_detect(dm_cond_src, "\\bTBI\\b"))

  # gvhd_prophylaxis / gvhd_prophylaxis_cni: not recorded in this study.
  # Conditioning_regimen (EDX = cyclophosphamide, BU, FLUDARA, etc.) is the
  # PREPARATIVE regimen, not post-transplant GVHD prophylaxis — do not map it.
  # Both columns stay NA via to_schema().

  # Secondary outcomes.
  # Mucositis_grade I/II/III -> 1; "/" (E2 only, 5 samples) -> 0; blank
  # (E5 only, 5 samples) -> 0. Both are read as "none" (decided with Sophie
  # 2026-12-04): "/" is a conventional mark for no finding, and blank cells
  # mean "none" elsewhere in Table S2. The earlier "documents mucositis only
  # as a graded adverse event" rationale is dropped as unsupported.
  dm_mucositis_grade <- clean_chr(df[["Mucositis_grade"]])
  dm_mucositis <- case_when(
    dm_mucositis_grade %in% c("I", "II", "III") ~ "1",
    TRUE                                         ~ "0"
  )
  # BSI: free-text organisms + event day (e.g. "S.aureus (+7)"); any non-missing
  # value → 1, NA → 0. NA genuinely means no BSI — all events were in the PN
  # group and the EN group had zero (confirmed by manuscript Table 2).
  # myelosuppression and bronchiolitis_obliterans not recorded → NA.
  dm_bsi <- harmonize_binary(!is.na(df[["BSI"]]))

  # Suffixed: DAmico has a raw column named gvhd_day, which transmute() would
  # otherwise resolve in preference to this cleaned local.
  gvhd_day_num <- as_num(df[["gvhd_day"]])

  # NA only when all three organ stages are missing.
  max_stage <- suppressWarnings(pmax(gut_stage, skin_stage, liver_stage, na.rm = TRUE))
  max_stage[is.infinite(max_stage)] <- NA_real_
  # Suffixed to avoid shadowing the source columns PMN_day / PLT_over_20000_day
  # if those names were ever used bare inside transmute().
  pmn_day_num <- as_num(df[["PMN_day"]])
  plt_day_num <- as_num(df[["PLT_over_20000_day"]])
  # Stem_cell_source: BM = bone marrow, PBSC = peripheral blood stem cells.
  scs <- str_to_upper(clean_chr(df[["Stem_cell_source"]]))
  transplant_type_damico <- harmonize_transplant_type(case_when(
    scs == "BM"   ~ "bone marrow",
    scs == "PBSC" ~ "peripheral blood stem cells",
    TRUE          ~ NA_character_
  ))

  # Nutrition is the paper's study-group assignment, applied to every sample
  # in the post-transplant window (decided with Sophie 2026-12-04). Methods
  # 2.1 assigns groups by rule (EN > 7 days post-HSCT -> EN group; total PN
  # or EN < 7 days -> PN group), and the TSV encodes the group in the
  # Patient prefix: E -> enteral, P -> parenteral. The earlier EN/PN-token
  # rule labelled E10, P6 and P9 "mixed" (13 samples), dropping the paper's
  # own grouping; replaced here, so "mixed" is now unused. The study is NOT
  # randomised — PN patients were matched to EN patients on age, stem cell
  # source, disease and conditioning regimen. PRE samples (identified by
  # HostID PRE, not day <= 0) get NA.
  nutrition_damico <- if_else(
    is_pre_sample,
    NA_character_,
    harmonize_nutrition(case_when(
      patient_prefix == "E" ~ "enteral",
      patient_prefix == "P" ~ "parenteral",
      TRUE                  ~ NA_character_
    ))
  )

  out <- df %>%
    transmute(
      `sample-id` = as.character(.data[["sample-id"]]),
      study = study_labels[["damico"]],
      person = lookup_person(.data[["Patient"]], person_crosswalk, study_labels[["damico"]]),
      sample_source = "patient",
      # Timepoint is days relative to transplant; shared rule applies.
      timepoint = harmonize_timepoint(sample_day),
      sex = harmonize_sex(.data[["Sex"]]),
      age = as_num(.data[["Age"]]),
      disease = harmonize_disease(disease_source_key_for(df, "damico"), "damico"),
      nutrition = nutrition_damico,
      transplant_type = transplant_type_damico,
      sample_day_rel_transplant = sample_day,
      conditioning_intensity = "MAC",
      conditioning_regimen = dm_regimen,
      conditioning_tbi = dm_tbi,
      agvhd = harmonize_binary(max_stage > 0),
      agvhd_day_rel_transplant = if_else(max_stage > 0, gvhd_day_num, NA_real_),
      gut_gvhd = harmonize_binary(gut_stage > 0),
      gut_gvhd_stage = gut_stage,
      gut_gvhd_day_rel_transplant = if_else(gut_stage > 0, gvhd_day_num, NA_real_),
      skin_gvhd = harmonize_binary(skin_stage > 0),
      skin_gvhd_stage = skin_stage,
      skin_gvhd_day_rel_transplant = if_else(skin_stage > 0, gvhd_day_num, NA_real_),
      liver_gvhd = harmonize_binary(liver_stage > 0),
      liver_gvhd_stage = liver_stage,
      liver_gvhd_day_rel_transplant = if_else(liver_stage > 0, gvhd_day_num, NA_real_),
      # PMN_day is present for all 20 patients, so anc_engraftment is always 1.
      # PLT_over_20000_day is absent for 1 patient (E10, alive at day +100);
      # that patient gets platelet_engraftment = 0. A missing PLT day cannot be
      # distinguished from a patient who failed to achieve platelet recovery —
      # see decision log for the caveat.
      anc_engraftment = harmonize_binary(!is.na(pmn_day_num)),
      anc_engraftment_day_rel_transplant = if_else(!is.na(pmn_day_num), pmn_day_num, NA_real_),
      platelet_engraftment = harmonize_binary(!is.na(plt_day_num)),
      platelet_engraftment_day_rel_transplant = if_else(!is.na(plt_day_num), plt_day_num, NA_real_),
      # This endpoint is limited to vital status through day +100.
      death = harmonize_binary(case_when(
        outcome_100 == "d" ~ TRUE,
        outcome_100 == "a" ~ FALSE,
        TRUE ~ NA
      )),
      # P6 is the only death (Table S2 "Outcome at +100 = d", no death day;
      # last P6 sample is day 36). Decided with Sophie 2026-12-04, same rule
      # as Liu CCHWVERY: assume the death occurred by day 100 and set
      # death_day_rel_transplant = 100 as an upper bound.
      death_day_rel_transplant = if_else(outcome_100 == "d", 100, NA_real_),
      # End of observation. P6 (the one death) uses "death" at day 100;
      # every other patient stays "administrative" at day 100 (follow-up
      # was clinically censored at day 100 for the whole cohort). End of
      # observation covers clinical follow-up, not sampling: P8 has a
      # sample at day 120 (BP8P120) that lies outside this window.
      end_observation_reason = if_else(outcome_100 == "d", "death",
                                        "administrative"),
      end_observation_day_rel_transplant = 100,
      mucositis = dm_mucositis,
      bloodstream_infection = dm_bsi
    ) %>%
    to_schema()

  assert_sample_ids_preserved(df, out, study_labels[["damico"]])
  out
}

harmonize_fujimoto <- function(df, person_crosswalk) {
  df <- ensure_sample_id(df)
  timepoint <- str_to_lower(clean_chr(df[["Timepoint"]]))
  # Graft_Type: BM = bone marrow, PB = peripheral blood stem cells,
  # CB = umbilical cord blood. No NAs.
  gt <- str_to_upper(clean_chr(df[["Graft_Type"]]))
  transplant_type_fujimoto <- harmonize_transplant_type(case_when(
    gt == "BM" ~ "bone marrow",
    gt == "PB" ~ "peripheral blood stem cells",
    gt == "CB" ~ "umbilical cord blood",
    TRUE       ~ NA_character_
  ))

  # Conditioning intensity and TBI map directly from source columns.
  # conditioning_regimen and conditioning_serotherapy not recorded → NA.
  # Secondary outcomes (myelosuppression, mucositis, bloodstream_infection,
  # bronchiolitis_obliterans): none recorded in this study → all NA via to_schema().
  intensity_fujimoto <- case_when(
    is.na(clean_chr(df[["Conditioning_Intensity"]])) ~ NA_character_,
    str_to_upper(clean_chr(df[["Conditioning_Intensity"]])) == "MAC" ~ "MAC",
    str_to_upper(clean_chr(df[["Conditioning_Intensity"]])) == "RIC" ~ "RIC",
    str_to_upper(clean_chr(df[["Conditioning_Intensity"]])) == "NMA" ~ "NMA",
    TRUE ~ NA_character_
  )
  # Suffixed to avoid shadowing source column Conditioning_TBI inside transmute().
  tbi_fujimoto <- harmonize_binary(
    str_to_lower(clean_chr(df[["Conditioning_TBI"]])) == "yes"
  )

  # gvhd_prophylaxis / gvhd_prophylaxis_cni: not recorded in this study.
  # AGVHD_Treatment (mPSL, ATG, MSC) is rescue therapy given after aGVHD
  # was diagnosed — it is NOT prophylaxis. Both columns stay NA via to_schema().

  # Grade-per-organ study (moved from organ-list to grade-per-organ by the
  # 2026-12-03 paper audit). AGVHD is the overall event; AGVHD_Severity the
  # overall max grade; AGVHD_TTE the overall onset day; and
  # AGVHD_<Skin|Liver|Gut>_MaxStage the maximum stage per organ over the
  # aGVHD course, parsed from Supplementary Table 2 in
  # Fujimoto2024/Metadata/Parsing_metadata.qmd. 0 for AGVHD = 0 patients is
  # a documented negative, not NA; NA otherwise. Organ onset days stay the
  # overall onset day (an earliest-possible day for each organ). Note that
  # patient 045 is overall grade II with gut stage 3 (authors'
  # inconsistency, kept as published), and patients 011a (first transplant,
  # 8 samples) and 011b (second transplant, 7 samples; renamed in
  # Parsing_metadata.qmd) are the same person -- two `person` IDs are
  # emitted here; Sophie will decide downstream whether to exclude one.
  # Chronic GVHD is not recorded.
  agvhd_event <- as_num(df[["AGVHD"]]) == 1
  organ <- clean_chr(df[["AGVHD_Organ"]])
  overall_grade <- as_num(df[["AGVHD_Severity"]])
  overall_day <- as_num(df[["AGVHD_TTE"]])
  # MaxStage columns are blank for AGVHD = 0 patients; the CLAUDE.md bullet
  # is explicit that those are documented negatives, so coerce NA -> 0 under
  # AGVHD == 0 and leave genuine NAs elsewhere.
  gut_stage <- as_num(df[["AGVHD_Gut_MaxStage"]])
  skin_stage <- as_num(df[["AGVHD_Skin_MaxStage"]])
  liver_stage <- as_num(df[["AGVHD_Liver_MaxStage"]])
  not_agvhd <- !is.na(agvhd_event) & !agvhd_event
  gut_stage[not_agvhd & is.na(gut_stage)]     <- 0
  skin_stage[not_agvhd & is.na(skin_stage)]   <- 0
  liver_stage[not_agvhd & is.na(liver_stage)] <- 0

  gut_event <- organ_involved(agvhd_event, organ, organ_patterns[["gut"]])
  skin_event <- organ_involved(agvhd_event, organ, organ_patterns[["skin"]])
  liver_event <- organ_involved(agvhd_event, organ, organ_patterns[["liver"]])

  # 'pre' has no numeric day in the source; every other label is dayN.
  sample_day <- if_else(
    str_detect(timepoint, "^day-?[0-9]+$"),
    as_num(str_remove(timepoint, "^day")),
    NA_real_
  )

  # Study-specific override: the 'pre' label is the preconditioning baseline
  # sample (Baseline1), so it is assigned pre-conditioning even though no
  # numeric day exists. All other labels go through the shared day rule.
  sample_timepoint <- if_else(
    timepoint == "pre",
    "pre-conditioning",
    harmonize_timepoint(sample_day)
  )

  out <- df %>%
    transmute(
      `sample-id` = as.character(.data[["sample-id"]]),
      study = study_labels[["fujimoto"]],
      person = lookup_person(.data[["Patient"]], person_crosswalk, study_labels[["fujimoto"]]),
      sample_source = "patient",
      timepoint = sample_timepoint,
      sex = harmonize_sex(.data[["Sex"]]),
      age = as_num(.data[["Age"]]),
      disease = harmonize_disease(disease_source_key_for(df, "fujimoto"), "fujimoto"),
      transplant_type = transplant_type_fujimoto,
      sample_day_rel_transplant = sample_day,
      conditioning_intensity = intensity_fujimoto,
      conditioning_tbi = tbi_fujimoto,
      agvhd = harmonize_binary(agvhd_event),
      agvhd_grade = overall_grade,
      agvhd_day_rel_transplant = overall_day,
      gut_gvhd = harmonize_binary(gut_event),
      gut_gvhd_stage = gut_stage,
      gut_gvhd_day_rel_transplant = if_else(gut_event, overall_day, NA_real_),
      skin_gvhd = harmonize_binary(skin_event),
      skin_gvhd_stage = skin_stage,
      skin_gvhd_day_rel_transplant = if_else(skin_event, overall_day, NA_real_),
      liver_gvhd = harmonize_binary(liver_event),
      liver_gvhd_stage = liver_stage,
      liver_gvhd_day_rel_transplant = if_else(liver_event, overall_day, NA_real_)
    ) %>%
    to_schema()

  assert_sample_ids_preserved(df, out, study_labels[["fujimoto"]])
  out
}

harmonize_ingham <- function(df, person_crosswalk) {
  df <- ensure_sample_id(df)
  # ERR2666947 is the blank extraction control (sample_title "negative_control";
  # Methods: "DNA from fecal samples and a blank control were isolated"). It is
  # kept in the harmonized metadata so it can be filtered out or used for
  # decontamination; sample_source = "control", person NA, and every clinical
  # column stays NA. Every other row is sample_source = "patient".
  is_control <- str_to_lower(clean_chr(df[["sample_title"]])) == "negative_control"
  sample_source_ingham <- if_else(is_control, "control", "patient")
  death_event <- as_num(df[["death"]])
  relapse_event <- as_num(df[["relapse"]])
  death_code <- clean_chr(df[["cause_of_death"]])
  sample_day <- as_num(df[["timepoint"]])

  # Overall-only study: aGVHD is recorded as an event, a Glucksberg grade and a
  # calendar onset date, with no organ breakdown anywhere in the source, so all
  # gut/skin/liver columns stay NA. agvhd_date is converted to a day relative to
  # transplant. The source cgvhd column is NOT used: Table S1 reports cGVHD in
  # 5 of the 30 subcohort patients and Fig. 6 says P24 developed cGVHD on day
  # +187 (coded 0 in the source), so the flag is unreliable. The whole cGVHD
  # triple stays NA for every Ingham patient (decided 2026-12-03 with Sophie).
  # Secondary outcomes (mucositis, bloodstream_infection,
  # bronchiolitis_obliterans): none recorded in this study → all NA via to_schema().
  #
  # NOTE ON NAMING: these locals are suffixed because transmute() resolves bare
  # names against the source data frame first. Ingham has raw columns literally
  # named transplant_date and agvhd_date, so an unsuffixed local would be
  # silently shadowed by the unparsed character column.
  transplant_date_parsed <- parse_date_flexible(df[["transplant_date"]])
  agvhd_event <- as_num(df[["agvhd"]]) == 1
  agvhd_date_parsed <- parse_date_flexible(df[["agvhd_date"]])
  # Suffixed: Ingham has a raw column named censor; the bare name inside
  # transmute() would resolve to the unparsed source column.
  censor_day_num <- as_num(df[["censor"]])
  # Engraphment (source spelling) is a 0/1 flag; no day column exists in
  # Ingham, so anc_engraftment_day_rel_transplant stays NA via to_schema().
  engraftment_num <- as_num(df[["Engraphment"]])
  # Conditioning. Myeloabl is constant 1 for all 96 documented rows → MAC.
  # The one row with Myeloabl = NA is ERR2666947, the blank extraction control
  # (sample_title = "negative_control"), so clinical columns stay NA.
  intensity_ingham <- if_else(!is.na(df[["Myeloabl"]]), "MAC", NA_character_)

  # Drug-presence flags for conditioning_regimen assembly.
  # X233Bu: 1 and 2 both mean busulfan was given; value 2 is undocumented
  # but treated as positive per spec.
  # Thiotepa is constant 0 in this cohort, kept so the branch is uniform.
  ig_bu   <- !is.na(df[["X233Bu"]])                & df[["X233Bu"]] %in% c(1, 2)
  ig_cy   <- !is.na(df[["X270Cyclo"]])             & df[["X270Cyclo"]]  == 1
  ig_flu  <- !is.na(df[["X284.2Fludarab"]])        & df[["X284.2Fludarab"]] == 1
  ig_mel  <- !is.na(df[["Total.dose.melphalan..mg."]]) &
               as.numeric(df[["Total.dose.melphalan..mg."]]) > 0
  ig_vp16 <- !is.na(df[["Total.dose.VP16..mg."]]) &
               as.numeric(df[["Total.dose.VP16..mg."]]) > 0
  ig_thio <- !is.na(df[["Total.dose.thiotepa..mg."]]) &
               as.numeric(df[["Total.dose.thiotepa..mg."]]) > 0
  # Blank extraction control row (ERR2666947): all indicators are FALSE → empty
  # token set → NA.
  ig_regimen <- mapply(function(b, c, f, m, v, t) {
    tokens <- c(if (b) "bu", if (c) "cy", if (f) "flu",
                if (m) "mel", if (v) "vp16", if (t) "thio")
    if (length(tokens) == 0L) NA_character_ else paste(sort(tokens), collapse = "/")
  }, ig_bu, ig_cy, ig_flu, ig_mel, ig_vp16, ig_thio,
  SIMPLIFY = TRUE, USE.NAMES = FALSE)

  # TBI: source TBI is NA for 28 samples where Irrad = 0 (confirmed: every
  # TBI-missing row has Irrad = 0). Recover those to TBI = 0.
  # Suffixed to avoid shadowing source column TBI inside transmute().
  tbi_raw_ingham  <- as.integer(df[["TBI"]])
  irrad_ingham    <- as.integer(df[["Irrad"]])
  tbi_ingham <- case_when(
    !is.na(tbi_raw_ingham)                           ~ tbi_raw_ingham,
    !is.na(irrad_ingham) & irrad_ingham == 0L        ~ 0L,
    TRUE                                             ~ NA_integer_
  )

  # Serotherapy: X197ATGmm only (decided 2026-12-03 with Sophie). 23 patients,
  # matching Table S1 "Anti-thymocyte globulin treatment" (23 of 30 in the
  # subcohort). X10Ab is unidentified in the paper and the authors' docx;
  # dropping it moves P17 and P22 (6 samples) from 1 to 0. The blank control
  # row (ERR2666947) has X197ATGmm = NA -> serotherapy NA.
  sero_ingham <- case_when(
    is.na(df[["X197ATGmm"]])     ~ NA,
    df[["X197ATGmm"]] == 1       ~ TRUE,
    TRUE                          ~ FALSE
  )

  # GVHD prophylaxis. Source column gvhd_prophylaxis has three string levels,
  # all cyclosporine-based. X197ATGmm (ATG in conditioning, n=72) and
  # Was.graft.manipulated.for.GVHD.prophylaxis (constant 0) are intentionally
  # excluded — ATG is conditioning, not prophylaxis; see decision log.
  # Suffixed because transmute() would shadow a bare local named gvhd_prophylaxis
  # with the source column of the same name.
  src_proph_ingham <- str_to_lower(clean_chr(df[["gvhd_prophylaxis"]]))
  proph_val_ingham <- case_when(
    is.na(src_proph_ingham)                          ~ NA_character_,
    src_proph_ingham == "cyclosporine a + methotrexate" ~ "cni-mtx",
    src_proph_ingham == "cyclosporine + corticosteroids" ~ "cni-steroid",
    # The EBMT registry code 1 ("Cyclosporine A") is a distinct category that
    # records the backbone without any partner agent. Taken at face value as
    # monotherapy; see decision log.
    src_proph_ingham == "cyclosporine a"             ~ "cni-alone",
    TRUE                                             ~ NA_character_
  )
  proph_cni_val_ingham <- if_else(!is.na(proph_val_ingham), "cyclosporine", NA_character_)

  # Suffixed: Ingham has a raw column literally named transplant_type; the bare
  # name inside transmute() would resolve to the source column.
  tt_ingham <- str_to_upper(clean_chr(df[["transplant_type"]]))
  transplant_type_ingham <- harmonize_transplant_type(case_when(
    tt_ingham == "BM"    ~ "bone marrow",
    tt_ingham == "PBSC"  ~ "peripheral blood stem cells",
    tt_ingham == "UC"    ~ "umbilical cord blood",
    tt_ingham == "BM_UC" ~ "bone marrow and umbilical cord blood",
    TRUE                 ~ NA_character_
  ))

  out <- df %>%
    transmute(
      `sample-id` = as.character(.data[["sample-id"]]),
      study = study_labels[["ingham"]],
      person = lookup_person(.data[["patient"]], person_crosswalk, study_labels[["ingham"]]),
      sample_source = sample_source_ingham,
      # Source 'timepoint' is days relative to transplant; shared rule applies.
      timepoint = harmonize_timepoint(sample_day),
      sex = harmonize_sex(.data[["sex"]]),
      age = as_num(.data[["age"]]),
      disease = harmonize_disease(disease_source_key_for(df, "ingham"), "ingham"),
      transplant_type = transplant_type_ingham,
      transplant_date = transplant_date_parsed,
      sample_date = parse_date_flexible(.data[["sampling_date"]]),
      sample_day_rel_transplant = sample_day,
      conditioning_intensity = intensity_ingham,
      conditioning_regimen = ig_regimen,
      conditioning_tbi = harmonize_binary(tbi_ingham == 1L),
      conditioning_serotherapy = harmonize_binary(sero_ingham),
      gvhd_prophylaxis = proph_val_ingham,
      gvhd_prophylaxis_cni = proph_cni_val_ingham,
      agvhd = harmonize_binary(agvhd_event),
      agvhd_grade = as_num(.data[["agvhd_grade"]]),
      agvhd_day_rel_transplant = if_else(
        agvhd_event & !is.na(agvhd_date_parsed) & !is.na(transplant_date_parsed),
        as.numeric(agvhd_date_parsed - transplant_date_parsed),
        NA_real_
      ),
      # cGVHD triple is NA for every Ingham patient (source flag unreliable;
      # see block comment above). cgvhd_stage and cgvhd_day_rel_transplant
      # stay NA via to_schema().
      cgvhd = NA_character_,
      anc_engraftment = harmonize_binary(engraftment_num == 1),
      death = harmonize_binary(death_event == 1),
      # Decoded from the Explanation_of_data.docx legend (decided 2026-12-03
      # with Sophie; the legend fits the paper): 10 -> graft rejection or
      # failure (P24, Fig. 6 died of graft rejection after re-transplantation);
      # 22 -> fungal infection (P02, the only NRM); 70 -> relapse (P09, P10,
      # P30, all relapse == 1; P30 Fig. 6 "died ... after relapse on day +77");
      # 900 -> other. 60 = chronic GvHD exists in the legend but not in the
      # data. 6 deaths / 19 sample rows across patients P02, P09, P10, P24,
      # P26, P30.
      cause_of_death = case_when(
        death_event != 1 | is.na(death_code) ~ NA_character_,
        death_code == "10"  ~ "graft rejection or failure",
        death_code == "22"  ~ "fungal infection",
        death_code == "70"  ~ "relapse",
        death_code == "900" ~ "other",
        TRUE                 ~ NA_character_
      ),
      death_day_rel_transplant = if_else(
        death_event == 1,
        as_num(.data[["tte_death"]]),
        NA_real_
      ),
      relapse = harmonize_binary(relapse_event == 1),
      # tte_relapse contains event or censoring time, so retain it only for
      # relapse events.
      relapse_day_rel_transplant = if_else(
        relapse_event == 1,
        as_num(.data[["tte_relapse"]]),
        NA_real_
      ),
      # censor is the planned end-of-follow-up day (relative to transplant).
      # If the patient died, the last observable day is tte_death (earlier than
      # censor). One patient has death=NA and censor=NA; both new columns stay NA.
      end_observation_reason = case_when(
        death_event == 1 ~ "death",
        !is.na(censor_day_num) ~ "EOS",
        TRUE ~ NA_character_
      ),
      end_observation_day_rel_transplant = case_when(
        death_event == 1 ~ as_num(.data[["tte_death"]]),
        !is.na(censor_day_num) ~ censor_day_num,
        TRUE ~ NA_real_
      )
    ) %>%
    to_schema()

  assert_sample_ids_preserved(df, out, study_labels[["ingham"]])
  out
}

# Liu BSI classification lookup map.
# Only `infection_duringafter_transplant` is used (decided 2026-12-03 with
# Sophie). `infection_details` describes infections in the 30 days BEFORE the
# baseline sample (filled for exactly the 29 recipients with
# infection_prior_to_transplant = yes; strings match Table S2 "Microbial
# Infection 30 Days Before Baseline"), so it is pre-transplant history and
# does not feed the post-transplant BSI outcome. Dropping it moves 5
# recipients (8582NVSS, 9D0DVCHL, BINEWAGB, FPEBR7P4, TNSJJS0H) from 1 to 0:
# 9 of 57 recipients instead of 14.
#
# Each distinct source string is listed below with its manual classification
# (1 = bloodstream infection, 0 = not a BSI). "CNS" in the free text
# ("CMV, CNS, rhinovirus"; "pneumonia, oral candida, CNS, rhinovirus") is
# coagulase-negative staphylococci, not central nervous system (the same
# column also writes "CNS bacteremia" elsewhere); both strings still stay
# BSI = 0 because no bloodstream site is named. NA source values map to "0"
# in the derivation code below. A QA table (liu_bsi_crosswalk) and a test
# (liu_bsi_unrecognized is empty) enforce that every future distinct value
# is present in the map.
liu_bsi_col1_map <- c(
  # infection_duringafter_transplant
  "adenovirus in urine; VZV/shingles"                                              = "0",
  "bacteremia, C difficile, cholecystitis"                                          = "1",
  "bacteremia, EBV viremia, C difficile"                                            = "1",
  "bacteremia: pseudomonas, E coli, VRE"                                            = "1",
  "bipolaris mold, neutropenic fever"                                                = "0",  # mold without bloodstream context
  "C difficile"                                                                      = "0",
  "C difficile recurrence"                                                           = "0",
  "C difficile, mold in sinus"                                                       = "0",
  "C difficile, pneunomia, VRE, proteus mirabilis UTI"                              = "0",
  "C difficile, rhinovirus"                                                          = "0",
  "C difficile, sepsis, Strep pneumonia, VRE UTI"                                   = "1",  # "sepsis" → BSI
  "C difficile, shingles"                                                            = "0",
  "chronic hepatitis C on INF; thigh cellulitis 8/2013"                             = "0",
  "Citrobacter UTI, otitis external, entercoccus UTI, aspergillus sinus infection 8/2014" = "0",
  "CMV colitis"                                                                      = "0",
  "CMV pneumonitis, fungal sinusitis, cystitis,"                                    = "0",
  "CMV viremia"                                                                      = "0",
  "CMV viremia, peritonitis, septic shock"                                           = "1",  # "septic shock" → BSI
  "CMV viremia, rhinovirus, influenza, candida glabrata"                             = "0",  # Candida without bloodstream site
  "CMV, CNS, rhinovirus"                                                             = "0",  # CNS = CoNS; no bloodstream site named
  "diverticulitis, neutropenic fever, oral candida"                                  = "0",
  "Enterococcus UTI"                                                                 = "0",
  "facial cellulitis"                                                                = "0",
  "human metapneumovirus, PCP pneumonia, oral candida, CMV pneumonia, rhinovirus"   = "0",
  "influenza"                                                                        = "0",
  "knee 9/2013"                                                                      = "0",  # septic joint; no bacteremia named
  "neck abscess, shingles, dental caries"                                            = "0",
  "neutropenic fever 7/2013; rhinovirus 8/2013; E coli bacteremia 12/2013"          = "1",
  "neutropenic fever, C difficile colitis, pneumatosis coli, CMV colitis"           = "0",
  "neutropenic fever, septic knee, CNS bacteremia, cellulitis"                      = "1",
  "oral candida, pneumonia"                                                          = "0",
  "oral candida, rhinovirus"                                                         = "0",
  "oral candida, VRE"                                                                = "0",  # VRE without bloodstream site
  "Pneumonia, infected wound, CMV viremia, human metapneumovirus, C difficile"      = "0",
  "pneumonia, oral candida, CNS, rhinovirus"                                         = "0",  # CNS = CoNS; no bloodstream site named
  "pneumonia, strep viridans bacteremia"                                             = "1",
  "Rhinovirus"                                                                       = "0",
  "RSV, folliculitis"                                                                = "0",
  "RSV, fungal pneumonia, neutropenic fever"                                         = "0",
  "sepsis, VRE bacteremia"                                                           = "1",
  "synovitis, influenza A"                                                           = "0",
  "UTI"                                                                              = "0",
  "VRE, C difficile, CMV viremia, BK virus, adenovirus"                             = "0",  # VRE without bloodstream site
  "VRE, fungal pneumonia, C difficile, bowel pneumatosis, CMV viremia"              = "0",
  "pneumonia"                                                                        = "0"
)

harmonize_liu <- function(df, person_crosswalk) {
  df <- ensure_sample_id(df)
  donor <- str_to_lower(clean_chr(df[["donor_or_patient"]])) == "donor"
  deceased <- as_num(df[["deceased"]])
  relapsed <- str_to_lower(clean_chr(df[["relapsed"]]))

  # Organ-list study. agvhd_organ is a comma-separated free-text list
  # ("gut", "skin, gut", "skin, upper gut", "liver, skin", "None documented").
  # Upper and lower GI involvement are combined into the single gut_gvhd
  # outcome, so "upper gut" counts as gut. The overall severity and onset day
  # are applied to every organ named in the list, exactly as for Fujimoto.
  # Organs outside the gut/skin/liver triple (Liu also records "oral") are
  # carried by agvhd but have no target column of their own.
  organ <- clean_chr(df[["agvhd_organ"]])
  agvhd_event <- if_else(donor, NA, as_num(df[["agvhd"]]) == 1)
  overall_grade <- parse_liu_agvhd_grade(df[["agvhd_severity"]])
  overall_day <- as_num(df[["time_to_agvhd"]])

  gut_event <- organ_involved(agvhd_event, organ, organ_patterns[["gut"]])
  skin_event <- organ_involved(agvhd_event, organ, organ_patterns[["skin"]])
  liver_event <- organ_involved(agvhd_event, organ, organ_patterns[["liver"]])

  gut_gvhd <- harmonize_binary(gut_event)

  # Chronic GVHD. cgvhd_severity is staged for recipients who developed cGVHD
  # and blank for those who did not, so a blank recipient row is a confirmed
  # negative; donors stay NA. time_to_cgvhd is NOT used: it duplicates
  # time_to_agvhd in 78 of 79 rows and its missingness does not track
  # cgvhd_severity, so it is not a usable chronic onset time. See the decision
  # log entry for the evidence.
  cgvhd_stage <- harmonize_cgvhd_stage(df[["cgvhd_severity"]])
  cgvhd_event <- case_when(
    donor ~ NA,
    !is.na(cgvhd_stage) ~ TRUE,
    TRUE ~ FALSE
  )

  # GVHD prophylaxis. Five one-hot columns (cyclosporine, tacrolimus,
  # methotrexate, mmf, sirolimus) are constant "no" for donors (NA stored) and
  # yes/no for recipients. Sirolimus is constant "no" in this cohort.
  # All five names exist as source columns, so locals are computed here and given
  # distinct names to avoid transmute() shadowing them.
  # Data dictionary note cites Table 1 as tac/MTX=21 and tac/MMF=13, but the
  # patient-level one-hot columns give tac/MTX=13 and tac/MMF=21. Patient-level
  # data is authoritative; the Table 1 counts appear to be a transposition error.
  cyc_yes  <- !donor & str_to_lower(clean_chr(df[["cyclosporine"]])) == "yes"
  tac_yes  <- !donor & str_to_lower(clean_chr(df[["tacrolimus"]]))   == "yes"
  mtx_yes  <- !donor & str_to_lower(clean_chr(df[["methotrexate"]])) == "yes"
  mmf_yes  <- !donor & str_to_lower(clean_chr(df[["mmf"]]))          == "yes"
  liu_prophylaxis <- case_when(
    donor    ~ NA_character_,
    mtx_yes  ~ "cni-mtx",
    mmf_yes  ~ "cni-mmf",
    TRUE     ~ NA_character_
  )
  liu_prophylaxis_cni <- case_when(
    donor   ~ NA_character_,
    cyc_yes ~ "cyclosporine",
    tac_yes ~ "tacrolimus",
    TRUE    ~ NA_character_
  )

  # donor_source: pbsc / marrow / cord+cord for recipients; donors → "none".
  # 22 donor rows have NA donor_source; donor flag handles them.
  ds <- str_to_lower(clean_chr(df[["donor_source"]]))
  transplant_type_liu <- harmonize_transplant_type(case_when(
    donor            ~ "none",
    ds == "pbsc"      ~ "peripheral blood stem cells",
    ds == "marrow"    ~ "bone marrow",
    ds == "cord+cord" ~ "umbilical cord blood",
    TRUE              ~ NA_character_
  ))

  # Engraftment. Source uses single-t spelling: anc_engrafment /
  # platelet_engrafment and days_to_anc_engrafment / days_to_platelet_engrafment.
  # Both "no" patients (QOHVF823, XI91FUC4) have NA days for both outcomes.
  anc_eng_raw <- tolower(clean_chr(df[["anc_engrafment"]]))
  plt_eng_raw <- tolower(clean_chr(df[["platelet_engrafment"]]))
  anc_eng_flag  <- if_else(donor, NA, anc_eng_raw == "yes")
  plt_eng_flag  <- if_else(donor, NA, plt_eng_raw == "yes")
  anc_eng_day   <- as_num(df[["days_to_anc_engrafment"]])
  plt_eng_day   <- as_num(df[["days_to_platelet_engrafment"]])

  # End of observation. right_censor_time is the last observed day for all
  # subjects; for deceased recipients it equals time_to_death in 16/18 cases.
  # The two exceptions:
  # - NYYC95BI has right_censor_time=365 > time_to_death=345 (apparent
  #   recording error — death day used).
  # - CCHWVERY has deceased=1 with time_to_death=NA and right_censor_time=100
  #   (the study landmark). Decided 2026-12-03 with Sophie, same rule as
  #   DAmico P6: assume the death occurred by day 100 and set
  #   death_day_rel_transplant = 100 (an upper bound). end of observation
  #   stays day 100, reason "death".
  rct_num <- as_num(df[["right_censor_time"]])
  ttd_num <- as_num(df[["time_to_death"]])
  end_obs_day_liu <- case_when(
    donor ~ NA_real_,
    deceased == 1 & !is.na(ttd_num) ~ ttd_num,
    deceased == 1 ~ rct_num,
    TRUE ~ rct_num
  )
  end_obs_reason_liu <- case_when(
    donor ~ NA_character_,
    deceased == 1 ~ "death",
    TRUE ~ "EOS"
  )
  # CCHWVERY: deceased with no time_to_death. 100 is an upper bound; see the
  # comment above.
  liu_death_day <- case_when(
    donor                              ~ NA_real_,
    deceased == 1 & !is.na(ttd_num)    ~ ttd_num,
    deceased == 1                       ~ 100,
    TRUE                                ~ NA_real_
  )

  # BSI derivation. Only `infection_duringafter_transplant` is used; see the
  # liu_bsi_col1_map block comment for the rationale and the 5 recipients
  # that flip to 0. NA source -> "0" (recipients with the field empty are
  # treated as no documented BSI). Donor rows -> NA.
  col1_val <- liu_bsi_col1_map[clean_chr(df[["infection_duringafter_transplant"]])]
  col1_bsi <- if_else(is.na(df[["infection_duringafter_transplant"]]), "0", unname(col1_val))
  liu_bsi <- case_when(
    donor               ~ NA_character_,
    col1_bsi == "1"     ~ "1",
    TRUE                ~ "0"
  )
  # mucositis, bronchiolitis_obliterans not recorded → NA.

  # Conditioning. GOTCHA: `conditioning_intensity` and `chemotherapy_regimen`
  # are source column names — locals use suffixed names to avoid transmute()
  # shadowing them.
  # Intensity: High→MAC, Intermediate→RIC, Low→NMA. The Low group's regimens
  # (Flu/TBI and Cy/ATG) are consistent with NMA despite the paper labelling
  # them "RIC" parenthetically.
  intensity_liu <- case_when(
    donor ~ NA_character_,
    str_detect(str_to_lower(clean_chr(df[["conditioning_intensity"]])), "high")         ~ "MAC",
    str_detect(str_to_lower(clean_chr(df[["conditioning_intensity"]])), "intermediate") ~ "RIC",
    str_detect(str_to_lower(clean_chr(df[["conditioning_intensity"]])), "low")          ~ "NMA",
    TRUE ~ NA_character_
  )
  # Regimen: strip dose annotations in parentheses, split on "/", separate
  # TBI and ATG into their own binary columns, map remaining tokens to
  # canonical names, sort alphabetically.
  liu_token_map <- c(Flu = "flu", Mel = "mel", Bu = "bu", Cy = "cy",
                     Thio = "thio", Treo = "treo")
  chem_raw_liu   <- clean_chr(df[["chemotherapy_regimen"]])
  chem_clean_liu <- str_remove_all(chem_raw_liu, "\\s*\\([^)]+\\)")
  liu_tbi  <- harmonize_binary(if_else(donor, NA, str_detect(str_to_upper(chem_clean_liu), "\\bTBI\\b")))
  liu_sero <- harmonize_binary(if_else(donor, NA, str_detect(str_to_upper(chem_clean_liu), "\\bATG\\b")))
  liu_regimen <- vapply(seq_along(chem_clean_liu), function(i) {
    if (is.na(chem_clean_liu[i]) || donor[i]) return(NA_character_)
    tokens <- str_split(chem_clean_liu[i], "/")[[1]]
    tokens <- tokens[!str_to_upper(str_squish(tokens)) %in% c("TBI", "ATG")]
    mapped <- liu_token_map[str_squish(tokens)]
    mapped <- mapped[!is.na(mapped)]
    if (length(mapped) == 0L) return(NA_character_)
    paste(sort(unname(mapped)), collapse = "/")
  }, character(1))

  out <- df %>%
    transmute(
      `sample-id` = as.character(.data[["sample-id"]]),
      study = study_labels[["liu"]],
      person = lookup_person(.data[["host_subject_id"]], person_crosswalk, study_labels[["liu"]]),
      # sample_source from donor_or_patient (22 donor rows, 57 patient rows).
      sample_source = if_else(donor, "donor", "patient"),
      # Study-specific override: Liu2017 sampled every subject once, before the
      # start of conditioning, and supplies no sample day or sample date. Every
      # row is therefore pre-conditioning by design rather than by day rule.
      timepoint = "pre-conditioning",
      sex = harmonize_sex(.data[["sex"]]),
      age = if_else(donor, NA_real_, as_num(.data[["age"]])),
      disease = harmonize_disease(disease_source_key_for(df, "liu"), "liu", donor = donor),
      transplant_type = transplant_type_liu,
      conditioning_intensity = intensity_liu,
      conditioning_regimen = liu_regimen,
      conditioning_tbi = liu_tbi,
      conditioning_serotherapy = liu_sero,
      bloodstream_infection = liu_bsi,
      gvhd_prophylaxis = liu_prophylaxis,
      gvhd_prophylaxis_cni = liu_prophylaxis_cni,
      agvhd = harmonize_binary(agvhd_event),
      agvhd_grade = overall_grade,
      agvhd_day_rel_transplant = overall_day,
      gut_gvhd = gut_gvhd,
      gut_gvhd_stage = if_else(gut_event, overall_grade, NA_real_),
      gut_gvhd_day_rel_transplant = if_else(gut_event, overall_day, NA_real_),
      skin_gvhd = harmonize_binary(skin_event),
      skin_gvhd_stage = if_else(skin_event, overall_grade, NA_real_),
      skin_gvhd_day_rel_transplant = if_else(skin_event, overall_day, NA_real_),
      liver_gvhd = harmonize_binary(liver_event),
      liver_gvhd_stage = if_else(liver_event, overall_grade, NA_real_),
      liver_gvhd_day_rel_transplant = if_else(liver_event, overall_day, NA_real_),
      cgvhd = harmonize_binary(cgvhd_event),
      cgvhd_stage = cgvhd_stage,
      anc_engraftment = harmonize_binary(anc_eng_flag),
      anc_engraftment_day_rel_transplant = if_else(
        !is.na(anc_eng_flag) & anc_eng_flag, anc_eng_day, NA_real_
      ),
      platelet_engraftment = harmonize_binary(plt_eng_flag),
      platelet_engraftment_day_rel_transplant = if_else(
        !is.na(plt_eng_flag) & plt_eng_flag, plt_eng_day, NA_real_
      ),
      death = harmonize_binary(case_when(
        donor ~ NA,
        deceased == 1 ~ TRUE,
        deceased == 0 ~ FALSE,
        TRUE ~ NA
      )),
      cause_of_death = if_else(
        !donor & deceased == 1,
        harmonize_liu_cause_of_death(.data[["etiology_of_death"]]),
        NA_character_
      ),
      death_day_rel_transplant = liu_death_day,
      relapse = harmonize_binary(case_when(
        donor ~ NA,
        relapsed == "yes" ~ TRUE,
        relapsed == "no" ~ FALSE,
        TRUE ~ NA
      )),
      relapse_day_rel_transplant = if_else(
        !donor & relapsed == "yes",
        as_num(.data[["days_at_relapse"]]),
        NA_real_
      ),
      end_observation_reason = end_obs_reason_liu,
      end_observation_day_rel_transplant = end_obs_day_liu
    ) %>%
    to_schema()

  assert_sample_ids_preserved(df, out, study_labels[["liu"]])
  out
}

harmonize_vallet <- function(df, person_crosswalk) {
  df <- ensure_sample_id(df)
  transplant_date <- parse_date_flexible(df[["dat.hsct"]])
  sample_date <- parse_date_flexible(df[["sample.time"]])
  conditioning_date <- parse_date_flexible(df[["dat.cond"]])
  sample_day <- as_num(df[["j.hsct"]])
  death_raw <- clean_chr(df[["dat.death"]])
  relapse_raw <- clean_chr(df[["dat.relapse"]])
  death_event <- !is.na(death_raw)
  # Suffixed: Vallet has a raw column literally named 'nutrition'; the bare name
  # inside transmute() would resolve to the source column instead of this local.
  # Nutrition is a course-level exposure (Table S2: "during the procedure"), so
  # samples drawn before transplant (j.hsct < 0, 21 samples) get NA regardless
  # of the patient-level source value; 19 of those 21 currently carry a value
  # (decided with Sophie 2026-12-03).
  nutrition_vallet <- if_else(
    !is.na(sample_day) & sample_day < 0,
    NA_character_,
    harmonize_nutrition(df[["nutrition"]])
  )
  # csh_type: PBC = peripheral blood stem cells, cord blood = umbilical cord
  # blood, bone marrow = bone marrow. No NAs.
  csh <- str_to_lower(clean_chr(df[["csh_type"]]))
  transplant_type_vallet <- harmonize_transplant_type(case_when(
    csh == "pbc"         ~ "peripheral blood stem cells",
    csh == "cord blood"  ~ "umbilical cord blood",
    csh == "bone marrow" ~ "bone marrow",
    TRUE                 ~ NA_character_
  ))
  death_date <- parse_date_flexible(death_raw)
  relapse_date <- parse_date_flexible(relapse_raw)
  relapse_event <- as_num(df[["relapse01"]])

  # GVHD prophylaxis. gvhd_proph_type has three string levels; all recorded
  # regimens use cyclosporine as the CNI backbone. "Other" leaves the CNI unknown.
  # The source spells the drug "ciclosporin" in the MTX value and "cyclosporin"
  # in the MMF value — both map to cyclosporine in gvhd_prophylaxis_cni.
  proph_src_vallet <- str_to_lower(clean_chr(df[["gvhd_proph_type"]]))
  proph_val_vallet <- case_when(
    is.na(proph_src_vallet)              ~ NA_character_,
    proph_src_vallet == "ciclosporin-mtx" ~ "cni-mtx",
    proph_src_vallet == "cyclosporin-mmf" ~ "cni-mmf",
    proph_src_vallet == "other"          ~ "other",
    TRUE                                 ~ NA_character_
  )
  proph_cni_val_vallet <- case_when(
    proph_val_vallet %in% c("cni-mtx", "cni-mmf") ~ "cyclosporine",
    TRUE                                           ~ NA_character_
  )

  # Overall-only study: aGVHD is recorded as an event, a Glucksberg/Seattle
  # grade and a calendar onset date, with no organ breakdown, so all
  # gut/skin/liver columns stay NA.
  #
  # agvhd is a three-level competing-risk code: 0 = no aGVHD, 1 = aGVHD,
  # 2 = competing event (died before developing aGVHD). Code 2 becomes 0 for
  # the binary outcome -- those patients never developed aGVHD -- but their
  # follow-up was truncated by death, so they are informatively censored. Fit a
  # competing-risks model from the raw three-level code rather than from this
  # column if that distinction matters. Three patients have agvhd = 1 with no
  # recorded date or grade; they keep agvhd = 1 with NA grade and NA day.
  agvhd_code <- as_num(df[["agvhd"]])
  agvhd_date <- parse_date_flexible(df[["dat.agvhd"]])

  # Chronic GVHD: dat_cgvhd and cgvhd_grad are present together or absent
  # together, so a missing date is a confirmed negative rather than unknown.
  cgvhd_date <- parse_date_flexible(df[["dat_cgvhd"]])
  cgvhd_event <- !is.na(cgvhd_date)

  # End of observation: earliest of last-follow-up and death; dat.endstudy
  # is NOT used (decided with Sophie 2026-12-04). dat.endstudy is filled
  # for 18 patients: for the 17 deaths it equals dat.death (and dat.lfu),
  # so dropping it never changes a death row. The only alive patient with
  # dat.endstudy is PG216 (002-2107-P-G): endstudy 2016-07-21 (day 723),
  # lfu 2016-07-29 (day 731). Under the old pmin, PG216 was censored at
  # day 723; under this rule it is censored at day 731, reason "EOS", like
  # the other 32 survivors. dat.lfu is present for all 50 patients. No
  # patient has dat.lfu < dat.death, so "lost to follow up" cannot fire;
  # the vocabulary entry is retained for schema stability.
  lfu_date <- parse_date_flexible(df[["dat.lfu"]])
  lfu_day_vallet <- if_else(
    !is.na(lfu_date) & !is.na(transplant_date),
    as.numeric(lfu_date - transplant_date), NA_real_
  )
  death_day_vallet <- if_else(
    death_event & !is.na(death_date) & !is.na(transplant_date),
    as.numeric(death_date - transplant_date), NA_real_
  )
  end_obs_day_vallet <- pmin(lfu_day_vallet, death_day_vallet, na.rm = TRUE)
  end_obs_reason_vallet <- case_when(
    !is.na(death_day_vallet) ~ "death",
    TRUE                     ~ "EOS"
  )

  # Study-specific override for the two pre-transplant phases. Vallet records
  # the actual conditioning start date (dat.cond), so pre-conditioning vs
  # conditioning is decided by whether the sample was drawn before conditioning
  # began rather than by the shared -7 day cutoff. Samples from day -1 onward
  # fall back to the shared day rule on j.hsct.
  sample_timepoint <- case_when(
    is.na(sample_day) ~ NA_character_,
    sample_day >= -1 ~ harmonize_timepoint(sample_day),
    is.na(sample_date) | is.na(conditioning_date) ~ harmonize_timepoint(sample_day),
    sample_date < conditioning_date ~ "pre-conditioning",
    TRUE ~ "conditioning"
  )

  # Conditioning. GOTCHA: `conditioning` is a source column name — use
  # src_cond_vallet to avoid transmute() shadowing it.
  # Two source levels: myeloablative (15 patients / 30 samples) -> MAC;
  # non myeloablative (35 patients / 88 samples) -> RIC (assumption
  # decided with Sophie 2026-12-04; was NMA). Vallet 2023, Table 1 / S1
  # and the parent ALLOZITHRO trial split only MAC vs non-MAC with no
  # defined RIC category, so "non myeloablative" here is "everything not
  # MAC". For a 2014-15 adult cohort (median age 55) most such patients
  # are likely RIC; RIC and NMA will probably be combined into non-MAC at
  # analysis. Regimen, TBI and serotherapy are not recorded in the source
  # and stay NA via to_schema().

  # Secondary outcomes.
  # bos: "yes" → 1; NA → 0 (data dictionary explicitly states missing = no BOS;
  # manuscript Table 1 confirms exactly 2 cases). myelosuppression, mucositis
  # and bloodstream_infection not recorded → NA via to_schema().
  bos_vallet <- case_when(
    str_to_lower(clean_chr(df[["bos"]])) == "yes" ~ "1",
    TRUE                                           ~ "0"
  )
  src_cond_vallet <- str_to_lower(clean_chr(df[["conditioning"]]))
  intensity_vallet <- case_when(
    is.na(src_cond_vallet)                  ~ NA_character_,
    src_cond_vallet == "myeloablative"      ~ "MAC",
    src_cond_vallet == "non myeloablative"  ~ "RIC",
    TRUE                                    ~ NA_character_
  )

  out <- df %>%
    transmute(
      `sample-id` = as.character(.data[["sample-id"]]),
      study = study_labels[["vallet"]],
      person = lookup_person(.data[["allozithro_id"]], person_crosswalk, study_labels[["vallet"]]),
      sample_source = "patient",
      timepoint = sample_timepoint,
      sex = harmonize_sex(.data[["gender"]]),
      age = as_num(.data[["age"]]),
      disease = harmonize_disease(disease_source_key_for(df, "vallet"), "vallet"),
      nutrition = nutrition_vallet,
      transplant_type = transplant_type_vallet,
      transplant_date = transplant_date,
      sample_date = sample_date,
      sample_day_rel_transplant = sample_day,
      conditioning_intensity = intensity_vallet,
      gvhd_prophylaxis = proph_val_vallet,
      gvhd_prophylaxis_cni = proph_cni_val_vallet,
      agvhd = harmonize_binary(agvhd_code == 1),
      agvhd_grade = as_num(.data[["grad.agvhd"]]),
      agvhd_day_rel_transplant = if_else(
        agvhd_code == 1 & !is.na(agvhd_date) & !is.na(transplant_date),
        as.numeric(agvhd_date - transplant_date),
        NA_real_
      ),
      cgvhd = harmonize_binary(cgvhd_event),
      cgvhd_stage = harmonize_cgvhd_stage(.data[["cgvhd_grad"]]),
      cgvhd_day_rel_transplant = if_else(
        cgvhd_event & !is.na(transplant_date),
        as.numeric(cgvhd_date - transplant_date),
        NA_real_
      ),
      death = harmonize_binary(death_event),
      death_date = death_date,
      death_day_rel_transplant = if_else(
        death_event & !is.na(death_date) & !is.na(transplant_date),
        as.numeric(death_date - transplant_date),
        NA_real_
      ),
      relapse = harmonize_binary(relapse_event == 1),
      relapse_day_rel_transplant = if_else(
        relapse_event == 1 & !is.na(relapse_date),
        as.numeric(relapse_date - transplant_date),
        NA_real_
      ),
      end_observation_reason = end_obs_reason_vallet,
      end_observation_day_rel_transplant = end_obs_day_vallet,
      bronchiolitis_obliterans = bos_vallet
    ) %>%
    to_schema()

  assert_sample_ids_preserved(df, out, study_labels[["vallet"]])
  out
}

# =============================================================================
# Round 2 cohorts
#
# Wired into harmonize_all() 2026-12-07 at C2 (wiring + core columns only).
# C3 variable families (outcomes, conditioning, prophylaxis, engraftment, end
# of observation, secondary outcomes, nutrition) will be filled in in later
# prompts; until then every non-core target column is left to to_schema() as
# NA.
#
# Donor rows follow the Liu / Orberg / Spindelboek donor convention: donor
# gets a person ID of its own (distinct from the recipient's), recipient
# covariates and outcomes NA, disease and transplant_type "none",
# sample_day_rel_transplant NA, timepoint "pre-conditioning".
#
# Each cohort defines a <study>_person_key() helper so the harmonize_all()
# crosswalk construction and the per-cohort transmute() stay in sync.
# =============================================================================

# -----------------------------------------------------------------------------
# Orberg (folder OrbergMO2024)
#
# person keying:
#   - DONOR samples (Timepoint == "DONOR"; ERR10966696 R-AG-0,
#     ERR10966712 R-AL-0) are stool from the recipient's stem cell donor,
#     deposited under the recipient's ID. The donor gets its own key
#     "<Recipient>-donor" so the sequential crosswalk yields a separate
#     Orberg_NN from the recipient.
#   - IDX sample ERR10966617 (M-AI-1) is the recipient M-AI's own sample
#     collected before conditioning; it keeps M-AI's Patient key.
#   - Every other row keys on Patient.
#
# The helper is factored out of harmonize_orberg so an eventual OrbergSJ
# harmonizer can reuse it unchanged.
# -----------------------------------------------------------------------------
orberg_person_key <- function(df) {
  patient    <- clean_chr(df[["Patient"]])
  timepoint  <- str_to_upper(clean_chr(df[["Timepoint"]]))
  if_else(timepoint == "DONOR", paste0(patient, "-donor"), patient)
}

harmonize_orberg <- function(df, person_crosswalk) {
  df <- ensure_sample_id(df)
  timepoint_raw <- str_to_upper(clean_chr(df[["Timepoint"]]))
  is_donor <- timepoint_raw == "DONOR"
  # Day as a character column so "35+" can round-trip. Numeric days are
  # extracted for both sample_day_rel_transplant and the timepoint bin;
  # the placeholder -50 (DONOR) and -25 (IDX) are sort keys, not days, and
  # are masked to NA. "35+" (POST, 23 samples; 15 patients; the paper's
  # d >= 35 pool) is also NA on the day.
  day_raw <- clean_chr(df[["Day"]])
  day_num <- suppressWarnings(as.numeric(day_raw))
  is_post <- day_raw == "35+"
  is_idx <- timepoint_raw == "IDX"
  sample_day_orberg <- case_when(
    is_donor | is_idx | is_post ~ NA_real_,
    TRUE                        ~ day_num
  )
  # Timepoint overrides: DONOR / IDX -> pre-conditioning (donor pre-collection
  # or baseline before COND at day -7); POST "35+" -> follow-up (per the
  # 2026-12-03 decision). Every other row goes through the shared day rule.
  sample_timepoint_orberg <- case_when(
    is_donor | is_idx ~ "pre-conditioning",
    is_post            ~ "follow-up",
    TRUE               ~ harmonize_timepoint(sample_day_orberg)
  )
  sample_source_orberg <- if_else(is_donor, "donor", "patient")
  # Male_Sex is 1 = male, 0 = female.
  sex_orberg <- case_when(
    is.na(df[["Male_Sex"]])     ~ NA_character_,
    df[["Male_Sex"]] == 1       ~ "male",
    df[["Male_Sex"]] == 0       ~ "female",
    TRUE                         ~ NA_character_
  )
  # Donor rows: NA recipient covariates and outcomes; disease "none".
  age_orberg <- if_else(is_donor, NA_real_, as_num(df[["Patient_Age"]]))
  sex_orberg <- if_else(is_donor, NA_character_, sex_orberg)

  # ---------- Gut / overall aGVHD (C3 2026-12-07) --------------------------
  # Gut triple from the paper-level columns that Parsing_metadata.qmd wrote:
  #   gut_gvhd       = GVHD   (0 = no GI-GvHD, 1 = any GI-GvHD; 34/40 patients)
  #   gut_gvhd_stage = GVHD_Grade on 0 / 1 / 3 (1 = GI grade 1,
  #                    3 = GI grades 2 to 4 — the paper's "severe GI-GvHD"
  #                    pool; the 3 is a midpoint, NOT an exact stage, so do
  #                    not read it that way when pooling with the other
  #                    grade-per-organ studies)
  #   gut_gvhd_day_rel_transplant = GVHD_onset_day, masked to gut_gvhd == 1.
  #     GVHD_onset_day is NA for every GVHD = 0 patient and for M-AV (whose
  #     only sample is POST, so its onset day 35 does not hold — the TSV
  #     already carries NA from Parsing_metadata.qmd; no explicit override
  #     needed here, the mask alone suffices). M-AN and M-AO have patient
  #     grade 1 but some samples are Current_GVHD_Grade = 2; this harmonizer
  #     does not surface Current_GVHD_Grade (see log).
  # M-AV's TSV row already carries GVHD = 1 and GVHD_Grade = 3 from the
  # paper (severe), so the data flows through this block untouched;
  # stop and ask if that ever changes.
  gut_event_src   <- as_num(df[["GVHD"]])
  gut_stage_src   <- as_num(df[["GVHD_Grade"]])
  gut_onset_day   <- as_num(df[["GVHD_onset_day"]])
  gut_event       <- !is_donor & !is.na(gut_event_src) & gut_event_src == 1
  gut_event_nodonor <- if_else(is_donor, NA, gut_event_src == 1)
  gut_stage_out   <- if_else(is_donor, NA_real_, gut_stage_src)
  gut_day_out     <- if_else(gut_event, gut_onset_day, NA_real_)

  # Overall aGVHD mirrors the gut triple exactly, including the 0s. For
  # Orberg, agvhd = 0 means "no GI-GvHD recorded" and agvhd_grade is a GI
  # stage (not a Glucksberg composite). Skin, liver and cGVHD triples:
  # not recorded -> NA via to_schema().

  # ---------- Death, relapse, cause of death (two-year paper data) --------
  # Follow-up window for Orberg is two years. All four columns come from the
  # `_2yr` columns that Parsing_metadata.qmd merged in from the paper's
  # Source Data sheet; the one-year table columns (survival_1yr_overall,
  # survival_1yr_days, Relapse, Relapse_days, TRM_1yr) are no longer used.
  death_event_src   <- as_num(df[["death_2yr"]])
  death_day_src     <- as_num(df[["death_day_2yr"]])
  relapse_event_src <- as_num(df[["relapse_2yr"]])
  relapse_day_src   <- as_num(df[["relapse_day_2yr"]])
  trm_src           <- as_num(df[["TRM_2yr"]])

  death_event   <- if_else(is_donor, NA, death_event_src == 1)
  relapse_event <- if_else(is_donor, NA, relapse_event_src == 1)
  death_day_out <- if_else(!is_donor & death_event_src == 1,
                            death_day_src, NA_real_)
  relapse_day_out <- if_else(!is_donor & relapse_event_src == 1,
                              relapse_day_src, NA_real_)
  cause_of_death_out <- case_when(
    is_donor                                  ~ NA_character_,
    !is.na(trm_src) & trm_src == 1            ~ "transplant-related mortality",
    TRUE                                      ~ NA_character_
  )

  # ---------- End of observation (two-year paper data) --------------------
  # From death_2yr / last_followup_day_2yr:
  #   death_2yr == 1                          -> "death" at death_day_2yr
  #   alive & last_followup_day_2yr >= 730    -> "EOS" at day 730
  #   alive & last_followup_day_2yr <  730    -> "lost to follow up"
  #                                              at last_followup_day_2yr
  # 25 deaths / 34 EOS / 15 LTFU (2026-12-03 decision; LTFU patient list
  # logged in Merging/CLAUDE.md). R-BP and R-CA died at exactly day 730 and
  # are kept as deaths at day 730 (log the coincidence with the window
  # end).
  lfu_day_src <- as_num(df[["last_followup_day_2yr"]])
  end_obs_reason_orberg <- case_when(
    is_donor                                       ~ NA_character_,
    !is.na(death_event_src) & death_event_src == 1 ~ "death",
    !is.na(lfu_day_src) & lfu_day_src >= 730       ~ "EOS",
    !is.na(lfu_day_src) & lfu_day_src <  730       ~ "lost to follow up",
    TRUE                                           ~ NA_character_
  )
  end_obs_day_orberg <- case_when(
    is_donor                                       ~ NA_real_,
    !is.na(death_event_src) & death_event_src == 1 ~ death_day_src,
    !is.na(lfu_day_src) & lfu_day_src >= 730       ~ 730,
    !is.na(lfu_day_src) & lfu_day_src <  730       ~ lfu_day_src,
    TRUE                                           ~ NA_real_
  )

  # ---------- Covariates --------------------------------------------------
  # transplant_type: Graft_type 0 -> peripheral blood stem cells (61
  # patients); 1 -> bone marrow (13 patients). Paper's Source Data names
  # the stem cell source per patient (2026-12-03 decision).
  graft_src <- as_num(df[["Graft_type"]])
  transplant_type_orberg <- case_when(
    is_donor         ~ "none",
    graft_src == 0   ~ "peripheral blood stem cells",
    graft_src == 1   ~ "bone marrow",
    TRUE             ~ NA_character_
  )
  transplant_type_orberg <- harmonize_transplant_type(transplant_type_orberg)

  # conditioning_intensity: Conditioning_Regimen 0 = RIC (65), 1 = MAC (9).
  # conditioning_tbi from TBI (one patient has TBI NA -> NA here).
  # conditioning_regimen, conditioning_serotherapy: not recorded -> NA.
  cond_regimen_src <- as_num(df[["Conditioning_Regimen"]])
  intensity_orberg <- case_when(
    is_donor              ~ NA_character_,
    cond_regimen_src == 0 ~ "RIC",
    cond_regimen_src == 1 ~ "MAC",
    TRUE                  ~ NA_character_
  )
  tbi_src <- as_num(df[["TBI"]])
  tbi_orberg <- case_when(
    is_donor         ~ NA,
    tbi_src == 1     ~ TRUE,
    tbi_src == 0     ~ FALSE,
    TRUE             ~ NA
  )
  # gvhd_prophylaxis / gvhd_prophylaxis_cni: not recorded -> NA.
  # Engraftment columns: not recorded -> NA.
  # Secondary outcomes (mucositis, bloodstream_infection,
  # bronchiolitis_obliterans): not recorded -> NA.
  # nutrition: not recorded -> NA.

  out <- df %>%
    transmute(
      `sample-id` = as.character(.data[["sample-id"]]),
      study = study_labels[["orberg"]],
      person = lookup_person(orberg_person_key(df), person_crosswalk,
                              study_labels[["orberg"]]),
      sample_source = sample_source_orberg,
      timepoint = sample_timepoint_orberg,
      sex = sex_orberg,
      age = age_orberg,
      disease = harmonize_disease(disease_source_key_for(df, "orberg"),
                                   "orberg", donor = is_donor),
      transplant_type = transplant_type_orberg,
      sample_day_rel_transplant = sample_day_orberg,
      conditioning_intensity = intensity_orberg,
      conditioning_tbi = harmonize_binary(tbi_orberg),
      agvhd = harmonize_binary(gut_event_nodonor),
      agvhd_grade = gut_stage_out,
      agvhd_day_rel_transplant = gut_day_out,
      gut_gvhd = harmonize_binary(gut_event_nodonor),
      gut_gvhd_stage = gut_stage_out,
      gut_gvhd_day_rel_transplant = gut_day_out,
      death = harmonize_binary(death_event),
      death_day_rel_transplant = death_day_out,
      cause_of_death = cause_of_death_out,
      relapse = harmonize_binary(relapse_event),
      relapse_day_rel_transplant = relapse_day_out,
      end_observation_reason = end_obs_reason_orberg,
      end_observation_day_rel_transplant = end_obs_day_orberg
    ) %>%
    to_schema()

  assert_sample_ids_preserved(df, out, study_labels[["orberg"]])
  out
}

# -----------------------------------------------------------------------------
# Spindelboek (folder Spindelboek2021, canonical label Spindelboeck)
#
# person keying:
#   - Recipients key on Patient (A-J).
#   - FMT stool donors (sample_type == "donor") key on the donor specimen:
#       - Linked (Patient non-NA): "<Patient>-donor-<fmt_cycle>", because one
#         patient's FMTs may come from different stool donors and the
#         duplicate runs of one specimen share a person.
#       - Unlinked (cases 40, 50; no Patient): "donor-1" / "donor-2" from the
#         sample_title.
#
# Days:
#   - Time is either an exact integer day or "<N" (86 rows, N 35-525).
#     Numeric Time -> harmonize_timepoint(day). "<N" rows keep day NA.
#   - Time_approx is an approximate day for the 37 "<N" rows taken before the
#     first FMT (pre-treatment: read off the paper's Fig. 1; pre-FMT1: the
#     first FMT day). It goes to sample_day_rel_transplant_approx and sets
#     timepoint through the shared rule. All are "follow-up" except patient
#     I's two pre-treatment runs (day 20 after the +14 correction), which are
#     "engraftment" (changed 2026-12-31).
#   - The other 49 "<N" rows (pre-FMT2 and later) have no approximate day and
#     stay "follow-up": they follow a first FMT at day 35 or later.
#   - Donor rows have no Time and get timepoint "pre-conditioning".
#   - Patient E had two allogeneic HSCTs; day 0 is the second. The TSV's
#     days are already relative to E's second HSCT (see the 2026-12-03
#     bullet in CLAUDE.md) and are used as recorded.
# -----------------------------------------------------------------------------
spindelboeck_person_key <- function(df) {
  patient    <- clean_chr(df[["Patient"]])
  stype      <- str_to_lower(clean_chr(df[["sample_type"]]))
  fmt_cycle  <- clean_chr(df[["fmt_cycle"]])
  title      <- clean_chr(df[["sample_title"]])
  is_donor   <- stype == "donor"
  unlinked   <- is_donor & is.na(patient)
  # Unlinked donors (cases 40, 50): "donor-1" / "donor-2" from the title.
  unlinked_key <- str_extract(title, "donor-[0-9]+")
  case_when(
    !is_donor            ~ patient,
    unlinked             ~ unlinked_key,
    TRUE                 ~ paste0(patient, "-donor-", fmt_cycle)
  )
}

harmonize_spindelboeck <- function(df, person_crosswalk) {
  df <- ensure_sample_id(df)
  stype <- str_to_lower(clean_chr(df[["sample_type"]]))
  is_donor <- stype == "donor"
  sample_source_spindel <- case_when(
    is_donor            ~ "donor",
    stype == "patient"  ~ "patient",
    TRUE                 ~ NA_character_
  )
  # Time: exact numeric day or "<N" upper bound.
  time_raw <- clean_chr(df[["Time"]])
  time_num <- suppressWarnings(as.numeric(time_raw))
  is_upper_bound <- !is.na(time_raw) & str_starts(time_raw, "<")
  sample_day_spindel <- if_else(is_upper_bound, NA_real_, time_num)
  # Approximate day, present only for "<N" rows taken before the first FMT.
  if (!"Time_approx" %in% names(df)) {
    stop("Spindelboeck metadata has no Time_approx column. Re-run ",
         "Spindelboek2021/Metadata/Parsing_metadata.qmd.", call. = FALSE)
  }
  sample_day_approx_spindel <- as_num(df[["Time_approx"]])
  # Donors: pre-conditioning. Approximate days go through the shared rule.
  # Remaining upper bounds are pre-FMT2 or later, so follow-up. Numeric days
  # go through the shared rule.
  sample_timepoint_spindel <- case_when(
    is_donor         ~ "pre-conditioning",
    !is.na(sample_day_approx_spindel) ~ harmonize_timepoint(sample_day_approx_spindel),
    is_upper_bound   ~ "follow-up",
    TRUE              ~ harmonize_timepoint(sample_day_spindel)
  )
  # sex is "male" / "female" strings already; harmonize_sex handles the
  # case folding. Donor rows have sex / age / diagnosis NA in the source,
  # which is what we want.
  sex_spindel <- harmonize_sex(df[["sex"]])

  # ---------- GVHD outcomes (C3 2026-12-07) --------------------------------
  # Decided with Sophie 2026-12-07: the harmonizer fills only the
  # unambiguous parts. Every recipient is a steroid-refractory intestinal
  # aGVHD case, so agvhd = 1 and gut_gvhd = 1 for every recipient, and
  # agvhd_day_rel_transplant = GVHD_Onset_Day.
  #
  # Left NA, for Sophie to handle in Merging_Metadata.qmd:
  #   - agvhd_grade: GVHD_Onset_Grade is the highest single-organ stage at
  #     onset, not an overall grade, and the only overall grade printed in
  #     Supp. Table 1 is IV at the first FMT (not at onset).
  #   - gut_gvhd_stage: gut_gvhd_grade is the lower GI stage at the FIRST
  #     FMT, not at onset, and Supp. Table 1's text calls it "aGVHD GI
  #     stage at FMT".
  #   - gut_gvhd_day_rel_transplant: lower_gut_gvhd_day ignores upper-gut
  #     onset -- e.g. patient C has upper-gut onset day 19 vs lower-gut
  #     day 22, and "gut" harmonizes upper + lower per the Liu
  #     convention.
  #   - Skin and liver triples: GVHD_Onset_Organ only names organs at
  #     onset, so absence is not a documented negative.
  # Not recorded -> NA: cgvhd triple, relapse triple.
  agvhd_sp   <- if_else(is_donor, NA_character_, "1")
  agvhd_day_sp <- if_else(is_donor, NA_real_,
                           as_num(df[["GVHD_Onset_Day"]]))
  gut_gvhd_sp <- if_else(is_donor, NA_character_, "1")

  # ---------- Death, cause_of_death, end of observation --------------------
  # Death from source `death` / `death_day` (patient-level; 8 deceased,
  # 2 survivors G and H). death_date NA (no calendar dates).
  death_src <- as_num(df[["death"]])
  death_day_src <- as_num(df[["death_day"]])
  death_event <- if_else(is_donor, NA, death_src == 1)
  death_day_out <- if_else(!is_donor & death_src == 1,
                            death_day_src, NA_real_)
  # cause_of_death values in the source (patient level): "Adenovirus MOF",
  # "cerebral infarction", "GVHD", "septicemia". Short clean clinical
  # labels; mapped to standardized forms (MOF -> multi-organ failure;
  # GVHD -> graft-versus-host disease; septicemia -> sepsis).
  cod_src <- clean_chr(df[["cause_of_death"]])
  cause_of_death_spindel <- case_when(
    is_donor                        ~ NA_character_,
    cod_src == "Adenovirus MOF"     ~ "adenovirus multi-organ failure",
    cod_src == "cerebral infarction" ~ "cerebral infarction",
    cod_src == "GVHD"               ~ "graft-versus-host disease",
    cod_src == "septicemia"         ~ "sepsis",
    TRUE                             ~ NA_character_
  )
  # End of observation (decided with Sophie 2026-12-04). Deaths: "death"
  # at death_day. Survivors G and H use their last stool sample as last
  # observation: G day 305 (aGvHD_d123-post-FMT5), H day 594
  # (aGvHD_d69-post-FMT5), reason "last observation". The earlier
  # discharge days (G 215, H 564) were a hospital discharge from the
  # Clinical response cell, not end of follow-up. True follow-up is
  # longer (Methods censoring 2019-12-31; Fig. 2a ticks at ~545 and
  # ~614 days after the first FMT, but not assignable to G or H), so
  # these are conservative lower bounds; see log.
  patient_id <- clean_chr(df[["Patient"]])
  end_obs_reason_spindel <- case_when(
    is_donor                        ~ NA_character_,
    death_src == 1                  ~ "death",
    !is_donor & patient_id %in% c("G", "H") ~ "last observation",
    TRUE                             ~ NA_character_
  )
  end_obs_day_spindel <- case_when(
    is_donor                        ~ NA_real_,
    death_src == 1                  ~ death_day_src,
    !is_donor & patient_id == "G"   ~ 305,
    !is_donor & patient_id == "H"   ~ 594,
    TRUE                             ~ NA_real_
  )

  # ---------- GVHD prophylaxis ---------------------------------------------
  # `CsA, MMF` -> cni-mmf (8 patients), CNI cyclosporine.
  # `CsA, MTX` -> cni-mtx (1 patient, G), CNI cyclosporine.
  # Patient E: source string is `Cyclo, CsA, MMF; Cyclo, Tacrolimus, MMF`
  # -- two regimens separated by ";" for E's two allogeneic HSCTs. Day 0 is
  # the second HSCT (decided 2026-12-03 with Sophie), so E's transplant-
  # specific covariates come from the second regimen (Cyclo + Tacrolimus
  # + MMF) -> cni-mmf-ptcy with CNI tacrolimus. Match on the fact that the
  # string contains "Tacrolimus" (patient E only).
  proph_src <- clean_chr(df[["GVHD prophylaxis"]])
  gvhd_prophylaxis_spindel <- case_when(
    is_donor                              ~ NA_character_,
    is.na(proph_src)                      ~ NA_character_,
    str_detect(proph_src, "Tacrolimus")   ~ "cni-mmf-ptcy",
    proph_src == "CsA, MMF"               ~ "cni-mmf",
    proph_src == "CsA, MTX"               ~ "cni-mtx",
    TRUE                                   ~ NA_character_
  )
  gvhd_prophylaxis_cni_spindel <- case_when(
    is_donor                                              ~ NA_character_,
    gvhd_prophylaxis_spindel == "cni-mmf-ptcy"            ~ "tacrolimus",
    gvhd_prophylaxis_spindel %in% c("cni-mmf", "cni-mtx") ~ "cyclosporine",
    TRUE                                                   ~ NA_character_
  )

  # ---------- Not recorded -> NA ------------------------------------------
  # The Spindelboek TSV has no stem cell source, conditioning, engraftment,
  # nutrition, mucositis, or bronchiolitis_obliterans columns, so all those
  # target columns stay NA via to_schema(). bloodstream_infection: the
  # Infection column is free text and the mapping is pending Sophie's
  # approval (2026-12-07 draft presented; not implemented until approved).

  out <- df %>%
    transmute(
      `sample-id` = as.character(.data[["sample-id"]]),
      study = study_labels[["spindelboeck"]],
      person = lookup_person(spindelboeck_person_key(df), person_crosswalk,
                              study_labels[["spindelboeck"]]),
      sample_source = sample_source_spindel,
      timepoint = sample_timepoint_spindel,
      manual_exclude = harmonize_binary(
        spindelboeck_person_key(df) %in%
          manual_exclusions$source_person[manual_exclusions$study == study_labels[["spindelboeck"]]]
      ),
      sex = sex_spindel,
      age = as_num(.data[["age"]]),
      disease = harmonize_disease(disease_source_key_for(df, "spindelboeck"),
                                   "spindelboeck", donor = is_donor),
      sample_day_rel_transplant = sample_day_spindel,
      sample_day_rel_transplant_approx = sample_day_approx_spindel,
      gvhd_prophylaxis = gvhd_prophylaxis_spindel,
      gvhd_prophylaxis_cni = gvhd_prophylaxis_cni_spindel,
      agvhd = agvhd_sp,
      agvhd_day_rel_transplant = agvhd_day_sp,
      gut_gvhd = gut_gvhd_sp,
      death = harmonize_binary(death_event),
      cause_of_death = cause_of_death_spindel,
      death_day_rel_transplant = death_day_out,
      end_observation_reason = end_obs_reason_spindel,
      end_observation_day_rel_transplant = end_obs_day_spindel
    ) %>%
    to_schema()

  assert_sample_ids_preserved(df, out, study_labels[["spindelboeck"]])
  out
}

# -----------------------------------------------------------------------------
# Jarosch (folder Jarosch2023)
#
# The TSV is built by `Jarosch2023/Metadata/Parsing_metada.qmd` from the
# authors' clinical table joined through a stool-to-run mapping. Until the
# authors supply their own mapping, the join uses a DUMMY table (fixed-seed
# random stool-to-run assignment); the `mapping_source` column carries
# "DUMMY" or "authors" and is surfaced in the `jarosch_mapping_status` QA
# table. Rows without a `stool_id` have no clinical metadata (12 of 53
# today); they stay sample_source "patient" and NA everywhere else.
# **PROVISIONAL: every Jarosch run is currently under the DUMMY mapping; do
# not use the clinical columns until an authors' mapping replaces the TSV.**
#
# sample_day_rel_transplant = `d after aHSCT` (the biopsy day). Stool was
# collected "at least in the week of biopsy, for most on the same day"
# (Methods), so the biopsy day is an upper-bounded approximate day. sample_date
# is NA because `collection_date` is a year only ("2020" / "2021").
# age = age_years (the band midpoint already computed in the qmd).
# -----------------------------------------------------------------------------
jarosch_person_key <- function(df) {
  clean_chr(df[["Patient"]])
}

# Jarosch conditioning regimen tokenizer.
#
# Source `Conditioning` is a free-text slash-separated regimen; some tokens
# are three-letter group abbreviations from Jarosch Table S1 that expand to
# multiple drugs. Rule:
#   1. Strip dose annotations in parentheses (e.g. "TBI (8 Gy)" -> "TBI").
#   2. Split on "/".
#   3. Expand FBM, FTM and FLAMSA into their canonical token sets.
#   4. Strip TBI (goes to `conditioning_tbi`).
#   5. Map remaining tokens through `jarosch_token_map` (per-token lookup,
#      case-insensitive). Unmapped tokens are left for the surrounding QA
#      (`conditioning_regimen_by_study`) to catch.
#   6. Dedupe, sort alphabetically, join with "/".
#
# Table S1 legend (decided 2026-12-03 with Sophie):
#   FBM    = flu + carmustine (BCNU) + mel  -> bcnu / flu / mel
#   FTM    = flu + thiotepa + mel          -> flu / mel / thio
#   FLAMSA = flu + Ara-C + amsacrine        -> amsa / arac / flu
# Per-token map: Flud / Flu -> flu; Treo -> treo; Thio -> thio; Bu -> bu;
# any CY / CY2 (dose suffix) -> cy; VP16 -> eto.
jarosch_token_map <- c(
  flu  = "flu",
  flud = "flu",
  treo = "treo",
  thio = "thio",
  bu   = "bu",
  cy   = "cy",
  cy2  = "cy",
  vp16 = "eto",
  bcnu = "bcnu",
  mel  = "mel",
  amsa = "amsa",
  arac = "arac",
  eto  = "eto"
)
jarosch_group_expansion <- list(
  fbm    = c("bcnu", "flu", "mel"),
  ftm    = c("flu", "mel", "thio"),
  flamsa = c("amsa", "arac", "flu")
)

jarosch_tokenize_regimen <- function(x) {
  key <- clean_chr(x)
  # Strip "(... Gy)" / "(... dose)" annotations.
  key <- str_remove_all(key, "\\s*\\([^)]+\\)")
  vapply(key, function(s) {
    if (is.na(s) || s == "") return(NA_character_)
    tokens <- str_to_lower(str_squish(str_split(s, "/")[[1]]))
    tokens <- tokens[tokens != ""]
    # Drop TBI (kept in conditioning_tbi).
    tokens <- tokens[tokens != "tbi"]
    # Expand group abbreviations.
    expanded <- unlist(lapply(tokens, function(t) {
      if (t %in% names(jarosch_group_expansion)) jarosch_group_expansion[[t]]
      else t
    }), use.names = FALSE)
    # Map remaining single tokens through the token map; unknown tokens stay
    # as-is so the conditioning_regimen_by_study QA table surfaces them.
    mapped <- unname(jarosch_token_map[expanded])
    mapped[is.na(mapped)] <- expanded[is.na(mapped)]
    if (length(mapped) == 0L) return(NA_character_)
    paste(sort(unique(mapped)), collapse = "/")
  }, character(1), USE.NAMES = FALSE)
}

harmonize_jarosch <- function(df, person_crosswalk) {
  df <- ensure_sample_id(df)
  sample_day <- as_num(df[["d after aHSCT"]])
  # Unmapped rows: no Patient, no stool_id, no clinical columns. sample_source
  # stays "patient" (no donors in Jarosch) but the person lookup returns NA
  # and every other column stays NA via to_schema(). These are flagged by
  # the harmonize_* clinical column logic because every clinical input
  # (clinical_GvHD_GI_max, etc.) is NA for these rows.
  is_mapped <- !is.na(clean_chr(df[["stool_id"]]))

  # ---------- Gut / overall aGVHD (C3 2026-12-07) --------------------------
  # Jarosch has no sample-level GVHD or onset date; every value is status at
  # a biopsy, aggregated to patient level by Parsing_metadata.qmd into:
  #   clinical_GvHD_GI_max    0-4 GI stage at biopsy (Patient 57: 4)
  #   clinical_GvHD_total_max 0-4 overall Glucksberg grade at biopsy
  #                            (Patient 57: 4)
  #   first_onset_bx_day      earliest `Bx Timepoint == "Onset"` biopsy day
  #                            (NA for Course-only / Screening-only patients;
  #                            an upper bound on true onset, since Onset
  #                            biopsies are within 7 days of first symptoms).
  # NOT harmonized: `GvHD (Lerner) max` (histologic scale, no schema column)
  # and the binary `GvHD`, which equals `Bx Timepoint` exactly (Onset or
  # Course = 1, Screening = 0) and so labels the biopsy context, not a
  # finding. Logged conflicts: 6 Screening-only patients have clinical GI
  # stage 1-4 at biopsy (e.g. Patient 58, 4/4 on steroids), and 4 patients
  # with source `GvHD` = 1 have clinical GI 0 (e.g. Patient 14, Onset,
  # Lerner 3). Patient 56 (Onset / Course both on day 154) and Patient 60
  # (Onset / Screening both on day 14) have label inconsistencies within
  # one day; see decision log.
  gi_src    <- as_num(df[["clinical_GvHD_GI_max"]])
  total_src <- as_num(df[["clinical_GvHD_total_max"]])
  onset_src <- as_num(df[["first_onset_bx_day"]])

  gut_event   <- if_else(is.na(gi_src),    NA, gi_src    > 0)
  agvhd_event <- if_else(is.na(total_src), NA, total_src > 0)
  gut_day     <- if_else(!is.na(gut_event)   & gut_event,   onset_src, NA_real_)
  agvhd_day   <- if_else(!is.na(agvhd_event) & agvhd_event, onset_src, NA_real_)

  # ---------- Covariates --------------------------------------------------
  # transplant_type: Stem cell source. PBSC -> peripheral blood stem cells
  # (33 patients); BM -> bone marrow (6). Unmapped rows: NA.
  tx_src <- str_to_upper(clean_chr(df[["Stem cell source"]]))
  transplant_type_jarosch <- harmonize_transplant_type(case_when(
    tx_src == "PBSC"   ~ "peripheral blood stem cells",
    tx_src == "BM"     ~ "bone marrow",
    TRUE               ~ NA_character_
  ))
  # conditioning_intensity: RIC -> RIC (32); "Standard" -> MAC (7; undefined
  # in the Table S1 legend, but all are TBI-based).
  intensity_src <- clean_chr(df[["Intensity"]])
  intensity_jarosch <- case_when(
    is.na(intensity_src)            ~ NA_character_,
    intensity_src == "RIC"          ~ "RIC",
    intensity_src == "Standard"     ~ "MAC",
    TRUE                            ~ NA_character_
  )
  # conditioning_regimen / conditioning_tbi: tokenize Conditioning; TBI
  # stripped from the token list and carried in conditioning_tbi.
  cond_src_raw <- clean_chr(df[["Conditioning"]])
  cond_src_clean <- str_remove_all(cond_src_raw, "\\s*\\([^)]+\\)")
  conditioning_regimen_jarosch <- jarosch_tokenize_regimen(df[["Conditioning"]])
  conditioning_tbi_jarosch <- harmonize_binary(
    str_detect(str_to_upper(cond_src_clean), "\\bTBI\\b")
  )
  # conditioning_serotherapy: no ATG or anti-thymocyte agent recorded ->
  # NA (not "0", because absence of a column is distinguished from
  # documented absence).

  # gvhd_prophylaxis / gvhd_prophylaxis_cni (decided 2026-12-03). PTCy /
  # Tacro / MMF -> cni-mmf-ptcy with CNI tacrolimus (10 patients). CyA /
  # MTX -> cni-mtx (25). CyA / MMF -> cni-mmf (3). CyA / Bortezomib ->
  # other (1). CNI cyclosporine for every CyA-based row; tacrolimus for
  # the PTCy row; NA for "other" (regimen does not name a CNI backbone in
  # the harmonization sense).
  proph_src <- clean_chr(df[["GvHD prophylaxis"]])
  gvhd_prophylaxis_jarosch <- case_when(
    is.na(proph_src)                     ~ NA_character_,
    proph_src == "PTCy/Tacro/MMF"        ~ "cni-mmf-ptcy",
    proph_src == "CyA/MTX"               ~ "cni-mtx",
    proph_src == "CyA/MMF"               ~ "cni-mmf",
    proph_src == "CyA/Bortezomib"        ~ "other",
    TRUE                                  ~ NA_character_
  )
  gvhd_prophylaxis_cni_jarosch <- case_when(
    is.na(gvhd_prophylaxis_jarosch)         ~ NA_character_,
    gvhd_prophylaxis_jarosch == "cni-mmf-ptcy" ~ "tacrolimus",
    str_starts(proph_src, "CyA/")           ~ "cyclosporine",
    TRUE                                     ~ NA_character_
  )
  # Not recorded -> NA via to_schema(): skin/liver/cGVHD triples, death /
  # death_date / cause_of_death / death_day_rel_transplant, relapse /
  # relapse_day_rel_transplant, end_observation_reason /
  # end_observation_day_rel_transplant, anc / platelet engraftment columns,
  # mucositis, bloodstream_infection, bronchiolitis_obliterans, nutrition.

  out <- df %>%
    transmute(
      `sample-id` = as.character(.data[["sample-id"]]),
      study = study_labels[["jarosch"]],
      person = lookup_person(jarosch_person_key(df), person_crosswalk,
                              study_labels[["jarosch"]]),
      sample_source = "patient",
      timepoint = harmonize_timepoint(sample_day),
      sex = harmonize_sex(.data[["gender"]]),
      age = as_num(.data[["age_years"]]),
      disease = harmonize_disease(disease_source_key_for(df, "jarosch"),
                                   "jarosch"),
      transplant_type = transplant_type_jarosch,
      sample_day_rel_transplant = sample_day,
      conditioning_intensity = intensity_jarosch,
      conditioning_regimen = conditioning_regimen_jarosch,
      conditioning_tbi = conditioning_tbi_jarosch,
      gvhd_prophylaxis = gvhd_prophylaxis_jarosch,
      gvhd_prophylaxis_cni = gvhd_prophylaxis_cni_jarosch,
      agvhd = harmonize_binary(agvhd_event),
      agvhd_grade = total_src,
      agvhd_day_rel_transplant = agvhd_day,
      gut_gvhd = harmonize_binary(gut_event),
      gut_gvhd_stage = gi_src,
      gut_gvhd_day_rel_transplant = gut_day
    ) %>%
    to_schema()

  assert_sample_ids_preserved(df, out, study_labels[["jarosch"]])
  out
}

# Every harmonized disease value: the spelled-out labels plus "none" (donors).
canonical_disease_values <- c("none", unique(disease_labels$disease))

build_qa <- function(metadata, raw = list()) {
  duplicate_sample_ids <- metadata %>%
    filter(!is.na(.data[["sample-id"]])) %>%
    count(`sample-id`, name = "n") %>%
    filter(n > 1)

  missing_sample_ids <- metadata %>%
    filter(is.na(.data[["sample-id"]]) | .data[["sample-id"]] == "")

  missing_person_samples <- metadata %>%
    filter(is.na(person) | person == "") %>%
    select(`sample-id`, study, person)

  person_level_fields <- c(
    "sex", "age", "disease", "nutrition", "transplant_type", "transplant_date",
    "conditioning_intensity", "conditioning_regimen",
    "conditioning_tbi", "conditioning_serotherapy",
    "gvhd_prophylaxis", "gvhd_prophylaxis_cni",
    "agvhd", "agvhd_grade", "agvhd_day_rel_transplant",
    "gut_gvhd", "gut_gvhd_stage", "gut_gvhd_day_rel_transplant",
    "skin_gvhd", "skin_gvhd_stage", "skin_gvhd_day_rel_transplant",
    "liver_gvhd", "liver_gvhd_stage", "liver_gvhd_day_rel_transplant",
    "cgvhd", "cgvhd_stage", "cgvhd_day_rel_transplant",
    "anc_engraftment", "anc_engraftment_day_rel_transplant",
    "platelet_engraftment", "platelet_engraftment_day_rel_transplant",
    "death", "death_date", "cause_of_death", "death_day_rel_transplant",
    "relapse", "relapse_day_rel_transplant",
    "end_observation_reason", "end_observation_day_rel_transplant",
    "mucositis", "bloodstream_infection", "bronchiolitis_obliterans"
  )

  person_conflicts <- map_dfr(person_level_fields, function(field) {
    metadata %>%
      filter(!is.na(person), !is.na(.data[[field]])) %>%
      group_by(study, person) %>%
      summarise(
        n_values = n_distinct(.data[[field]]),
        values = paste(sort(unique(.data[[field]])), collapse = " | "),
        .groups = "drop"
      ) %>%
      filter(n_values > 1) %>%
      mutate(column = field, .before = n_values)
  })

  # (b) Non-canonical intensity values — empty when correct.
  noncanonical_conditioning_intensity_values <- metadata %>%
    distinct(study, conditioning_intensity) %>%
    filter(!is.na(conditioning_intensity),
           !conditioning_intensity %in% conditioning_intensity_levels) %>%
    arrange(study, conditioning_intensity)

  # (c) Every distinct conditioning_regimen string by study, so shared strings
  # are visible by scanning for the same regimen in multiple rows.
  conditioning_regimen_by_study <- metadata %>%
    filter(!is.na(conditioning_regimen)) %>%
    count(conditioning_regimen, study, name = "n_samples") %>%
    arrange(conditioning_regimen, study)

  # (d) Regimen strings must not contain "tbi" or "atg" as tokens — those
  # belong in conditioning_tbi / conditioning_serotherapy.
  conditioning_regimen_forbidden_tokens <- metadata %>%
    filter(!is.na(conditioning_regimen),
           str_detect(conditioning_regimen, "\\btbi\\b|\\batg\\b")) %>%
    select(`sample-id`, study, conditioning_regimen)

  # (a) Coverage for all four new columns.
  conditioning_coverage <- metadata %>%
    group_by(study) %>%
    summarise(
      n_samples      = n(),
      n_intensity    = sum(!is.na(conditioning_intensity)),
      n_regimen      = sum(!is.na(conditioning_regimen)),
      n_tbi          = sum(!is.na(conditioning_tbi)),
      n_serotherapy  = sum(!is.na(conditioning_serotherapy)),
      .groups = "drop"
    )

  # (e) Ingham dose-vs-intensity cross-check. Flags the three patients (P23,
  # P25, P27) with 200 cGy single-fraction TBI — below the 500 cGy threshold
  # for myeloablative single-fraction TBI — who are nonetheless Myeloabl = 1.
  # Requires raw Ingham data; returns an empty tibble if not supplied.
  ingham_mac_tbi_dose_check <- if (!is.null(raw[["ingham"]])) {
    src <- raw[["ingham"]]
    src %>%
      filter(!is.na(.data[["Myeloabl"]]),
             !is.na(.data[["TBI"]]),
             as.integer(.data[["TBI"]]) == 1L) %>%
      distinct(.data[["patient"]], .keep_all = TRUE) %>%
      transmute(
        patient         = .data[["patient"]],
        tbi_dose_cgy    = as.numeric(.data[["Total.dose.of.TBI.in.cGy"]]),
        fractionated    = as.integer(.data[["FracTBI"]]),
        dose_per_frac   = as.numeric(.data[["Dose.frac"]]),
        drug_cy         = as.integer(.data[["X270Cyclo"]]),
        drug_bu         = as.integer(.data[["X233Bu"]]),
        drug_flu        = as.integer(.data[["X284.2Fludarab"]]),
        sub_mac_tbi_flag = tbi_dose_cgy < 500 & fractionated == 0L
      ) %>%
      arrange(tbi_dose_cgy)
  } else {
    tibble(
      patient = character(), tbi_dose_cgy = numeric(),
      fractionated = integer(), dose_per_frac = numeric(),
      drug_cy = integer(), drug_bu = integer(), drug_flu = integer(),
      sub_mac_tbi_flag = logical()
    )
  }

  noncanonical_gvhd_prophylaxis_values <- metadata %>%
    distinct(study, gvhd_prophylaxis) %>%
    filter(!is.na(gvhd_prophylaxis),
           !gvhd_prophylaxis %in% gvhd_prophylaxis_levels) %>%
    arrange(study, gvhd_prophylaxis)

  noncanonical_gvhd_prophylaxis_cni_values <- metadata %>%
    distinct(study, gvhd_prophylaxis_cni) %>%
    filter(!is.na(gvhd_prophylaxis_cni),
           !gvhd_prophylaxis_cni %in% gvhd_prophylaxis_cni_levels) %>%
    arrange(study, gvhd_prophylaxis_cni)

  gvhd_prophylaxis_coverage <- metadata %>%
    group_by(study) %>%
    summarise(
      n_samples = n(),
      n_prophylaxis_present = sum(!is.na(gvhd_prophylaxis)),
      n_prophylaxis_missing = sum(is.na(gvhd_prophylaxis)),
      n_cni_present = sum(!is.na(gvhd_prophylaxis_cni)),
      n_cni_missing = sum(is.na(gvhd_prophylaxis_cni)),
      .groups = "drop"
    )

  # Source labels with no row in disease_labels (harmonized to NA). Empty when
  # every label in the data is mapped.
  unmapped_disease_values <- imap_dfr(raw, function(src, study_key) {
    if (is.null(src) || !study_key %in% names(disease_source_columns)) return(NULL)
    keys <- disease_source_key_for(src, study_key)
    known <- disease_labels$source[disease_labels$study == study_key]
    tibble(study = study_labels[[study_key]], source = keys) %>%
      filter(!is.na(source), !source %in% known) %>%
      count(study, source, name = "n_samples")
  })
  if (nrow(unmapped_disease_values) == 0) {
    unmapped_disease_values <- tibble(study = character(), source = character(),
                                      n_samples = integer())
  }

  noncanonical_disease_values <- metadata %>%
    distinct(study, disease) %>%
    filter(!is.na(disease), !disease %in% canonical_disease_values) %>%
    arrange(study, disease)

  noncanonical_nutrition_values <- metadata %>%
    distinct(study, nutrition) %>%
    filter(!is.na(nutrition), !nutrition %in% nutrition_levels) %>%
    arrange(study, nutrition)

  noncanonical_transplant_type_values <- metadata %>%
    distinct(study, transplant_type) %>%
    filter(!is.na(transplant_type), !transplant_type %in% transplant_type_levels) %>%
    arrange(study, transplant_type)

  # sample_source validity: any value outside the canonical vocabulary, and the
  # NA count. Empty-when-correct.
  noncanonical_sample_source_values <- metadata %>%
    distinct(study, sample_source) %>%
    filter(is.na(sample_source) | !sample_source %in% sample_source_levels) %>%
    arrange(study, sample_source)

  # sample_date consistency: wherever sample_date, transplant_date and
  # sample_day_rel_transplant are all non-NA, (sample_date - transplant_date)
  # must equal sample_day_rel_transplant. Empty-when-correct; today it should
  # contain exactly Ingham P24's 3 samples, each off by 1 day.
  sample_date_mismatches <- metadata %>%
    filter(!is.na(sample_date), !is.na(transplant_date),
           !is.na(sample_day_rel_transplant)) %>%
    mutate(
      sample_date_parsed      = parse_date_flexible(sample_date),
      transplant_date_parsed  = parse_date_flexible(transplant_date),
      sample_day_num          = suppressWarnings(as.numeric(sample_day_rel_transplant)),
      diff_days               = as.numeric(sample_date_parsed - transplant_date_parsed)
    ) %>%
    filter(!is.na(diff_days), !is.na(sample_day_num),
           diff_days != sample_day_num) %>%
    transmute(
      `sample-id`,
      study,
      person,
      sample_date,
      transplant_date,
      sample_day_rel_transplant,
      diff_days
    )

  invalid_binary_values <- map_dfr(binary_outcome_cols, function(field) {
    metadata %>%
      distinct(study, value = .data[[field]]) %>%
      mutate(column = field)
  }) %>%
    filter(!is.na(value), !value %in% c("0", "1")) %>%
    select(study, column, value)

  # An event day without its event is a masking failure: a censoring or
  # diagnosis time has leaked into a column that must hold event times only.
  event_day_cols <- c(
    agvhd = "agvhd_day_rel_transplant",
    gut_gvhd = "gut_gvhd_day_rel_transplant",
    skin_gvhd = "skin_gvhd_day_rel_transplant",
    liver_gvhd = "liver_gvhd_day_rel_transplant",
    cgvhd = "cgvhd_day_rel_transplant",
    anc_engraftment = "anc_engraftment_day_rel_transplant",
    platelet_engraftment = "platelet_engraftment_day_rel_transplant",
    death = "death_day_rel_transplant",
    relapse = "relapse_day_rel_transplant"
  )

  unmasked_event_days <- map_dfr(names(event_day_cols), function(event) {
    day_col <- event_day_cols[[event]]
    metadata %>%
      filter(!is.na(.data[[day_col]]), is.na(.data[[event]]) | .data[[event]] != "1") %>%
      transmute(
        `sample-id`,
        study,
        column = day_col,
        event_value = .data[[event]],
        day_value = .data[[day_col]]
      )
  })

  # A non-zero organ outcome with no overall aGVHD is internally inconsistent.
  organ_without_agvhd <- metadata %>%
    filter(
      !is.na(agvhd), agvhd == "0",
      (!is.na(gut_gvhd) & gut_gvhd == "1") |
        (!is.na(skin_gvhd) & skin_gvhd == "1") |
        (!is.na(liver_gvhd) & liver_gvhd == "1")
    ) %>%
    select(`sample-id`, study, agvhd, gut_gvhd, skin_gvhd, liver_gvhd)

  outcome_coverage <- map_dfr(binary_outcome_cols, function(field) {
    metadata %>%
      group_by(study) %>%
      summarise(
        column = field,
        n = n(),
        n_event = sum(.data[[field]] == "1", na.rm = TRUE),
        n_nonevent = sum(.data[[field]] == "0", na.rm = TRUE),
        n_missing = sum(is.na(.data[[field]])),
        .groups = "drop"
      )
  }) %>%
    select(study, column, n, n_event, n_nonevent, n_missing) %>%
    arrange(study, match(column, binary_outcome_cols))

  invalid_timepoint_values <- metadata %>%
    distinct(study, timepoint) %>%
    filter(!is.na(timepoint), !timepoint %in% timepoint_levels) %>%
    arrange(study, timepoint)

  # An approximate day must never sit beside an exact one. Empty when correct.
  approx_day_conflicts <- metadata %>%
    filter(!is.na(sample_day_rel_transplant),
           !is.na(sample_day_rel_transplant_approx)) %>%
    select(`sample-id`, study, sample_day_rel_transplant,
           sample_day_rel_transplant_approx)

  missing_timepoint_samples <- metadata %>%
    filter(is.na(timepoint)) %>%
    select(`sample-id`, study, sample_day_rel_transplant)

  timepoint_by_study <- metadata %>%
    count(study, timepoint, name = "n") %>%
    arrange(study, match(timepoint, timepoint_levels))

  end_obs_reason_levels <- c(
    "EOS", "administrative", "death", "last observation", "lost to follow up"
  )

  noncanonical_end_reason_values <- metadata %>%
    distinct(study, end_observation_reason) %>%
    filter(
      !is.na(end_observation_reason),
      !end_observation_reason %in% end_obs_reason_levels
    ) %>%
    arrange(study, end_observation_reason)

  end_observation_coverage <- metadata %>%
    group_by(study) %>%
    summarise(
      n_samples = n(),
      n_day_present = sum(!is.na(end_observation_day_rel_transplant)),
      n_day_missing = sum(is.na(end_observation_day_rel_transplant)),
      reasons = paste(sort(unique(na.omit(end_observation_reason))), collapse = ", "),
      .groups = "drop"
    )

  # Secondary outcomes coverage.
  secondary_outcomes_coverage <- metadata %>%
    group_by(study) %>%
    summarise(
      n_samples               = n(),
      n_mucositis             = sum(!is.na(mucositis)),
      n_bloodstream_infection = sum(!is.na(bloodstream_infection)),
      n_bronchiolitis_obliterans = sum(!is.na(bronchiolitis_obliterans)),
      .groups = "drop"
    )

  # Liu BSI crosswalk audit table. Reproduces every source string, its column,
  # its classification, and the number of recipient rows with that value.
  # Requires raw Liu data; returns an empty tibble if not supplied.
  make_bsi_cw <- function(col_vals, map, col_name) {
    n_tbl <- table(col_vals, useNA = "ifany")
    tibble(
      column       = col_name,
      source_value = names(n_tbl),
      bsi          = if_else(
        is.na(names(n_tbl)), "0",
        unname(map[names(n_tbl)])
      ),
      n_recipients = as.integer(n_tbl)
    )
  }

  liu_bsi_crosswalk <- if (!is.null(raw[["liu"]])) {
    src <- raw[["liu"]]
    rec <- src[str_to_lower(clean_chr(src[["donor_or_patient"]])) == "patient", ]
    make_bsi_cw(clean_chr(rec[["infection_duringafter_transplant"]]),
                liu_bsi_col1_map, "infection_duringafter_transplant")
  } else {
    tibble(column = character(), source_value = character(),
           bsi = character(), n_recipients = integer())
  }

  # Jarosch mapping status. Flags whether each run came through the authors'
  # stool-to-run table or the DUMMY (random, fixed-seed) fallback, and
  # whether a stool_id was assigned. Empty when the Jarosch raw is not
  # supplied. While any row is DUMMY the Jarosch clinical columns are
  # provisional and merged_metadata.tsv should not be written downstream.
  jarosch_mapping_status <- if (!is.null(raw[["jarosch"]])) {
    src <- raw[["jarosch"]]
    tibble(
      mapping_source = clean_chr(src[["mapping_source"]]),
      mapped         = !is.na(clean_chr(src[["stool_id"]]))
    ) %>%
      count(mapping_source, mapped, name = "n")
  } else {
    tibble(mapping_source = character(), mapped = logical(), n = integer())
  }

  # Liu BSI unrecognized: any distinct source value in
  # infection_duringafter_transplant not present in liu_bsi_col1_map. Must be
  # empty; a non-zero row count means the source file has new values that
  # have not been manually classified. infection_details is NOT a BSI source
  # (see the liu_bsi_col1_map block comment), so it is not checked here.
  liu_bsi_unrecognized <- if (!is.null(raw[["liu"]])) {
    src <- raw[["liu"]]
    rec <- src[str_to_lower(clean_chr(src[["donor_or_patient"]])) == "patient", ]
    tibble(
      column = "infection_duringafter_transplant",
      source_value = setdiff(
        unique(na.omit(clean_chr(rec[["infection_duringafter_transplant"]]))),
        names(liu_bsi_col1_map)
      )
    )
  } else {
    tibble(column = character(), source_value = character())
  }

  list(
    duplicate_sample_ids = duplicate_sample_ids,
    missing_sample_ids = missing_sample_ids,
    missing_person_samples = missing_person_samples,
    person_conflicts = person_conflicts,
    noncanonical_conditioning_intensity_values = noncanonical_conditioning_intensity_values,
    conditioning_regimen_by_study = conditioning_regimen_by_study,
    conditioning_regimen_forbidden_tokens = conditioning_regimen_forbidden_tokens,
    conditioning_coverage = conditioning_coverage,
    ingham_mac_tbi_dose_check = ingham_mac_tbi_dose_check,
    noncanonical_gvhd_prophylaxis_values = noncanonical_gvhd_prophylaxis_values,
    noncanonical_gvhd_prophylaxis_cni_values = noncanonical_gvhd_prophylaxis_cni_values,
    gvhd_prophylaxis_coverage = gvhd_prophylaxis_coverage,
    noncanonical_disease_values = noncanonical_disease_values,
    unmapped_disease_values = unmapped_disease_values,
    noncanonical_nutrition_values = noncanonical_nutrition_values,
    noncanonical_transplant_type_values = noncanonical_transplant_type_values,
    noncanonical_sample_source_values = noncanonical_sample_source_values,
    sample_date_mismatches = sample_date_mismatches,
    invalid_binary_values = invalid_binary_values,
    invalid_timepoint_values = invalid_timepoint_values,
    approx_day_conflicts = approx_day_conflicts,
    missing_timepoint_samples = missing_timepoint_samples,
    timepoint_by_study = timepoint_by_study,
    unmasked_event_days = unmasked_event_days,
    organ_without_agvhd = organ_without_agvhd,
    outcome_coverage = outcome_coverage,
    noncanonical_end_reason_values = noncanonical_end_reason_values,
    end_observation_coverage = end_observation_coverage,
    secondary_outcomes_coverage = secondary_outcomes_coverage,
    liu_bsi_crosswalk = liu_bsi_crosswalk,
    liu_bsi_unrecognized = liu_bsi_unrecognized,
    jarosch_mapping_status = jarosch_mapping_status
  )
}

harmonize_all <- function(
  artacho_raw,
  damico_raw,
  fujimoto_raw,
  ingham_raw,
  liu_raw,
  vallet_raw,
  jarosch_raw      = NULL,
  orberg_raw       = NULL,
  spindelboeck_raw = NULL
) {
  artacho_raw <- ensure_sample_id(artacho_raw)
  damico_raw <- ensure_sample_id(damico_raw)
  fujimoto_raw <- ensure_sample_id(fujimoto_raw)
  ingham_raw <- ensure_sample_id(ingham_raw)
  liu_raw <- ensure_sample_id(liu_raw)
  vallet_raw <- ensure_sample_id(vallet_raw)
  if (!is.null(jarosch_raw))      jarosch_raw      <- ensure_sample_id(jarosch_raw)
  if (!is.null(orberg_raw))       orberg_raw       <- ensure_sample_id(orberg_raw)
  if (!is.null(spindelboeck_raw)) spindelboeck_raw <- ensure_sample_id(spindelboeck_raw)

  round2_crosswalks <- list(
    if (!is.null(jarosch_raw))
      make_person_crosswalk(
        jarosch_person_key(jarosch_raw), study_labels[["jarosch"]],
        person_prefixes[["jarosch"]], "Patient"
      ),
    if (!is.null(orberg_raw))
      make_person_crosswalk(
        orberg_person_key(orberg_raw), study_labels[["orberg"]],
        person_prefixes[["orberg"]], "Patient (+ donor suffix for DONOR rows)"
      ),
    if (!is.null(spindelboeck_raw))
      make_person_crosswalk(
        spindelboeck_person_key(spindelboeck_raw),
        study_labels[["spindelboeck"]],
        person_prefixes[["spindelboeck"]],
        "Patient (+ donor-FMT<n> or donor-N for FMT stool donors)"
      )
  )
  round2_crosswalks <- round2_crosswalks[!vapply(round2_crosswalks, is.null, logical(1))]

  person_crosswalk <- bind_rows(
    make_person_crosswalk(
      artacho_raw[["Patient"]], study_labels[["artacho"]],
      person_prefixes[["artacho"]], "Patient"
    ),
    make_person_crosswalk(
      damico_raw[["Patient"]], study_labels[["damico"]],
      person_prefixes[["damico"]], "Patient"
    ),
    make_person_crosswalk(
      fujimoto_raw[["Patient"]], study_labels[["fujimoto"]],
      person_prefixes[["fujimoto"]], "Patient"
    ),
    make_person_crosswalk(
      ingham_raw[["patient"]], study_labels[["ingham"]],
      person_prefixes[["ingham"]], "patient"
    ),
    make_person_crosswalk(
      liu_raw[["host_subject_id"]], study_labels[["liu"]],
      person_prefixes[["liu"]], "host_subject_id"
    ),
    make_person_crosswalk(
      vallet_raw[["allozithro_id"]], study_labels[["vallet"]],
      person_prefixes[["vallet"]], "allozithro_id"
    ),
    !!!round2_crosswalks
  )

  round2_frames <- list(
    if (!is.null(jarosch_raw))      harmonize_jarosch(jarosch_raw, person_crosswalk),
    if (!is.null(orberg_raw))       harmonize_orberg(orberg_raw, person_crosswalk),
    if (!is.null(spindelboeck_raw)) harmonize_spindelboeck(spindelboeck_raw,
                                                           person_crosswalk)
  )
  round2_frames <- round2_frames[!vapply(round2_frames, is.null, logical(1))]

  metadata <- bind_rows(
    harmonize_artacho(artacho_raw, person_crosswalk),
    harmonize_damico(damico_raw, person_crosswalk),
    harmonize_fujimoto(fujimoto_raw, person_crosswalk),
    harmonize_ingham(ingham_raw, person_crosswalk),
    harmonize_liu(liu_raw, person_crosswalk),
    harmonize_vallet(vallet_raw, person_crosswalk),
    !!!round2_frames
  ) %>%
    # Studies with no manual exclusion: "0", not NA.
    mutate(manual_exclude = coalesce(manual_exclude, "0")) %>%
    select(all_of(target_cols))

  qa <- build_qa(metadata, raw = list(
    artacho = artacho_raw, damico = damico_raw, fujimoto = fujimoto_raw,
    ingham = ingham_raw, liu = liu_raw, vallet = vallet_raw,
    jarosch = jarosch_raw, orberg = orberg_raw,
    spindelboeck = spindelboeck_raw
  ))

  if (nrow(qa$duplicate_sample_ids) > 0) {
    stop("Duplicate sample-id values found after harmonization.", call. = FALSE)
  }
  if (nrow(qa$missing_sample_ids) > 0) {
    stop("Missing sample-id values found after harmonization.", call. = FALSE)
  }

  list(
    metadata = metadata,
    person_crosswalk = person_crosswalk,
    qa = qa
  )
}

# -----------------------------------------------------------------------------
# Example usage. Replace paths with the actual metadata files. name_repair =
# "minimal" preserves source headers exactly, including spaces and punctuation.
# -----------------------------------------------------------------------------
# artacho_raw <- read_tsv("PATH/Artacho_metadata.tsv", show_col_types = FALSE,
#                         name_repair = "minimal")
# damico_raw <- read_tsv("PATH/DAmico_metadata.tsv", show_col_types = FALSE,
#                        name_repair = "minimal")
# fujimoto_raw <- read_tsv("PATH/Fujimoto_metadata.tsv", show_col_types = FALSE,
#                          name_repair = "minimal")
# ingham_raw <- read_tsv("PATH/Ingham_metadata.tsv", show_col_types = FALSE,
#                        name_repair = "minimal")
# liu_raw <- read_tsv("~/Documents/ODSi/ODSiData/Liu2017/Metadata/liu_meta_qiime.tsv",
#                     show_col_types = FALSE, name_repair = "minimal")
# vallet_raw <- read_tsv("PATH/Vallet_metadata.tsv", show_col_types = FALSE,
#                        name_repair = "minimal")
#
# result <- harmonize_all(
#   artacho_raw = artacho_raw,
#   damico_raw = damico_raw,
#   fujimoto_raw = fujimoto_raw,
#   ingham_raw = ingham_raw,
#   liu_raw = liu_raw,
#   vallet_raw = vallet_raw
# )
#
# harmonized_metadata <- result$metadata
# person_crosswalk <- result$person_crosswalk
#
# write_tsv(harmonized_metadata, "harmonized_gvhd_metadata.tsv", na = "NA")
# write_tsv(person_crosswalk, "person_crosswalk.tsv", na = "NA")
# walk2(result$qa, names(result$qa), ~ write_tsv(.x, paste0("qa_", .y, ".tsv"), na = "NA"))
