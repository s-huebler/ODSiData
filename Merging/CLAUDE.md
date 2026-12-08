# Merging/ — Harmonization Round 2 (Jarosch, OrbergMO, Spindelboek)

Working notes for adding three cohorts to the harmonized GVHD metadata. Written
2026-10-16 so the work can resume in a fresh session. The repo-root `CLAUDE.md`
still governs everything here, especially **"Harmonization Variable Additions"**
(coding contract, transmute() shadowing, QA, tests, decision-log shape,
stop-and-ask triggers) and **"Prompt Requests"**. This file does not restate
those rules; it records the plan, the state, and the per-study facts.

Update the **Status** table as each step finishes.

---

## Folder layout

```
Merging/
  CLAUDE.md                         this file
  merged_metadata.tsv               final harmonized metadata (all studies, all columns)
  merged_minimal_metadata.tsv       reserved — 6-column working file (sample-id, study,
                                    person, timepoint, age, agvhd); not created yet
  Samples/                          microbiome data
    full_cohort/                    QIIME2 merged artifacts (table, seqs, taxonomy, tree)
    ReadCounts/                     per-study read-attrition TSVs from extract_read_counts.py
    output_figures/                 figures written by Merging.qmd and Read_Attrition.qmd
    Merging.qmd                     phyloseq assembly, harmonization provenance, batch correction
    Read_Attrition.qmd              read-attrition barplots
  Metadata/                         clinical metadata
    Merging_Metadata.qmd            builds merged_metadata.tsv from harmonize_gvhd_metadata.R
    output_figures/                 figures written by Merging_Metadata.qmd
    Harmonization/                  harmonizer, tests, decision log, provenance
    Data_Dictionaries/              per-study raw dictionaries and builder scripts
```

Work is driven by **Claude Code prompts** Sophie pastes into the Positron
terminal (root CLAUDE.md "Prompt Requests"). Phase A prompts are saved in
`Merging/Metadata/Data_Dictionaries/Data_Dictionary_Scripts/` as `Round2_01_scaffold.txt`,
`Round2_02_first_pass.txt`, `Jarosch_parsing.txt`, `OrbergMO_parsing.txt`,
`Spindelboek_parsing.txt`. They all write `data_dictionaries.xlsx`, so run them
one at a time, never in parallel.

---

## Status

| Step | Jarosch | OrbergMO | Spindelboek |
|---|---|---|---|
| 0. Pre-flight (commit pending work, back up xlsx) | shared: todo (folded into prompt 01) | | |
| A1. Dictionary-ready source table | done (`jarosch_clinical_16s.tsv` written 10-16) | ready (`"missing"` -> NA done 10-16) | ready (`sample-id` added 10-16) |
| A2. Scaffold rows via `build_data_dictionary.R` | done (10-16) | done (rebuilt 10-16) | done (10-16) |
| A3. Technical / ID / constant meanings pass | done (10-16) | done (rebuilt 10-16) | done (10-16) |
| A4. Study meanings pass (`<Study>_parsing.txt`) | done (10-16) | done (10-16) | done (10-16) |
| A5. Sophie reviews UNCERTAIN queue | done (12-03) | done (12-03) | done (12-03) |
| B. Jarosch mapping contract + dummy mapping | qmd written 12-04, Sophie to run | n/a | n/a |
| C1. Labels, prefixes, palette, crosswalk wiring | done (12-07) | done (12-07) | done (12-07) |
| C2. Core identity + timing columns | done (12-07) | done (12-07) | done (12-07) |
| C3. Variable families (see list below) | done (12-07) | done (12-07) | done (12-07; BSI mapping drafted, pending Sophie approval) |
| C4. Tests extended to nine cohorts, passing | done (12-07) | done (12-07) | done (12-07) |
| C5. End-of-round workbook batch + clear log | shared: todo | | |
| C6. Re-run `Merging_Metadata.qmd` | shared: blocked on real Jarosch mapping | | |

---

## Round 1 decisions (Artacho, DAmico, Fujimoto, Ingham, Liu, Vallet)

Round 1 decisions are NOT restated in this file. They live in three places;
read them before changing anything that touches a round 1 study, and treat
them as the precedents round 2 cites ("Liu donor rule" etc.).

| Where | What it holds | How it is organized |
|---|---|---|
| `Merging/Metadata/Harmonization/to_log/harmonization_decisions.md` | Every round 1 decision with its evidence, per-study rule tables, judgement calls, verification counts, and an `## Open questions` section | By VARIABLE, not by study: dated entries 2026-08-17 to 08-19 (binary 1/0 recoding; `timepoint`; aGVHD / organ / cGVHD outcome blocks; nutrition; engraftment; end of observation; transplant_type; gvhd_prophylaxis; conditioning; secondary outcomes; Liu label). To find one study's rules, read the per-study table in each entry |
| `Merging/Metadata/Harmonization/data_dictionaries_harmonized.xlsx` | `Canonical_Schema` (column definitions), `Harmonization_Summary` (study x target column: source columns, rule, caveat), `Value_Map` (source value -> harmonized value), `Coverage`, and one raw dictionary sheet per round 1 study | By study and target column |
| `Merging/Metadata/Harmonization/harmonize_gvhd_metadata.R` | The rules as code, with a comment at the point of use inside each `harmonize_<study>()` | By study |

If these three disagree, the code is what runs; flag the disagreement rather
than silently picking one.

---

## Decisions taken with Sophie (2026-10-16)

- **Workbook batch.** Round 1 "still owed" edits and round 2 go into ONE
  combined update of `data_dictionaries_harmonized.xlsx` at C5. Do not fold
  round 1 separately.
- **Jarosch is not clean, accepted.** Join key is `Biopsy`. 53 runs vs 52
  biopsy rows with 16S, and some runs will not map; expected outcome is roughly
  8 biopsies/runs whose clinical metadata is entirely NA. That is not an error.
- **Jarosch / OrbergMO subject overlap** (both Regensburg): Sophie will check
  later. Not a blocker.
- **New schema column `sample_source`** = `patient` / `donor` (+ `control`
  for Ingham's blank, added 2026-12-03). Spindelboek:
  from `sample_type`. Liu: from `donor_or_patient` (Liu donors already get
  `disease = "none"`; keep that). Every other study: `patient`. Place it
  next to `person` in `target_cols`; categorical covariate with a
  `sample_source_levels` vector and a validity QA table.
- **Spindelboek timing.** Design makes nearly every sample Follow-Up.
  `sample_day_rel_transplant` is filled only where `Time` is an exact day; the
  `<FMT day` upper bounds (86 rows) become NA. Timepoint still assigned.
- **Gut GVHD.** Upper and lower gut combine into `gut_gvhd` (same rule as Liu).
- **OrbergMO.** Sophie replaced the literal `"missing"` with NA in the source
  TSV, so `clean_chr()` is unchanged.
- **OrbergMO rebuilt (2026-10-16)** with the patient-level outcomes table
  `meta_clinical4.csv`. Dictionary sheet restarted from scratch
  (`Data_Dictionary_Scripts/OrbergMO_reset.txt`, then `OrbergMO_parsing.txt`).
- **Study labels (2026-10-28).** Canonical `study` values are `Orberg` (folder
  `OrbergMO2024`) and `Spindelboeck` (folder `Spindelboek2021` misspells the
  author). `Functions/study_colors.R` maps the folder spellings through
  `study_aliases`, so `study_key("OrbergMO2024")` gives `Orberg` and
  `study_key("Spindelboek2021")` gives `Spindelboeck`. Colors: Orberg `#882255`,
  Spindelboeck `#999933` (Tol muted); the original 7 Okabe-Ito hues unchanged;
  `#332288` held for OrbergSJ, which will need a label distinct from `Orberg`.
- **OrbergMO GVHD columns.** `Current_GVHD_Grade` (source `GVHD_012`) is GVHD
  status at the time of the sample, sample-level. `GVHD_Grade` (source `GvHD`)
  and `GVHD` (0 if `GVHD_Grade == 0`, else 1) are the patient-level outcome the
  authors use in the paper, and are the harmonization source for the GVHD
  outcome. `Onset_days` = 365 for 32/34 no-GVHD patients (censoring, mask it).

### OrbergMO outcome and covariate coding (reviewed with Sophie 2026-11-02, closed 2026-12-03)

**PARTLY SUPERSEDED 2026-12-03 (paper audit, issue 1): field-by-field merge of
two patient tables.** `meta_clinical4.csv` is the authors' 2022-11-15 ONE-YEAR
table (byte-identical to `patient_characteristics_cleaned.csv` in GitHub
`rujinlong/gvhd_MOFA`). The paper's Source Data sheet "Fig. 5, ED Fig. 6"
(now `Raw_metadata/orberg2024_source_data_fig5_edfig6.csv`; TWO-YEAR, times =
days after day +21, `Time1` = 0 means GvHD on or before day 21) is what the
paper analysed and matches the authors' `OS_TRM_Relapse_2022-11-15.csv` for all
78 patients. `Parsing_metadata.qmd` now merges them (rules, provenance and the
full conflict list are written in the qmd) and adds columns `GvHD_1yr_table`,
`GVHD_onset_day`, `death_2yr`, `death_day_2yr`, `last_followup_day_2yr`,
`relapse_2yr`, `relapse_day_2yr`, `TRM_2yr`, `TRM_day_2yr`; the original 33
columns keep their names. Harmonization sources from now on:
GI-GvHD grade = paper (fallback one-year); onset day = one-year `Onset_days`
(exact) with paper fallback; death, relapse, TRM and their days = paper;
covariates = one-year table with paper filling gaps (M-AV). Effects on the
bullets below: M-AR is severe (paper), so stage 3; death / relapse /
cause of death come from the `_2yr` columns, so the code-0/1/2 rule, M-AS
day 365, M-AG relapse day 74, M-AI/M-AQ "lost to follow up" and the M-AO
caveat are replaced by the paper values (M-AS died 316, relapse 256; M-AG
relapse 31; M-AI alive to 623; M-AQ relapse 360, died 434; M-AO TRM);
`cause_of_death` "transplant-related mortality" for the 13 `TRM_2yr` = 1
patients. Follow-up for Orberg is two years. Later audit decisions
(bone marrow, end of observation, POST) are in the bullets below; remaining
audit items are in `to_log/paper_audit_2026-12-03/`.

Resolves the OrbergMO UNCERTAIN queue (A5). Counts are patients (74) in
`orbergMO_meta_qiime.tsv` as rebuilt 2026-10-16, unless stated as samples.

- **Severe = 3, the midpoint of grades 2-4 (decided 2026-12-03; replaces the
  earlier `"2+"` level).** OrbergMO severe GI-GvHD is coded 3 in
  `gut_gvhd_stage` and `agvhd_grade`, so both columns STAY NUMERIC 0-4 for all
  studies; the earlier cross-study categorical change is dropped. The per-study
  comment and the log must say that OrbergMO's 3 stands for "grade 2 to 4"
  and its 1 for grade 1; do not read OrbergMO's 3 as an exact stage when
  pooling. `Parsing_metadata.qmd` already writes `GVHD_Grade` on 0 / 1 / 3
  (`GvHD_1yr_table` keeps the source 0 / 1 / 2).
- **GI-GvHD key.** Source code 1 = GI grade 1; 2 = GI grades 2 to 4 (now 3 in
  `GVHD_Grade`, see above). Source:
  paper Methods, "severe GI-GvHD, defined as GI-GvHD grade 2 to 4". This clears
  the UNCERTAIN on that dictionary row.
- **Gut triple.** `gut_gvhd` = `GVHD` (grade 1 or 2 -> 1, 39 patients; grade 0
  -> 0, 34). `gut_gvhd_stage` = 0 / 1 / 3 from `GVHD_Grade`.
  `gut_gvhd_day_rel_transplant` = `Onset_days`, masked to `gut_gvhd == 1`
  (the 365 / 170 / 305 values of grade 0 patients are censoring times).
- **M-AV override.** `GVHD_Grade` is NA in `meta_clinical4.csv`; its only
  sample (day 35) has `Current_GVHD_Grade` = 2. Set `gut_gvhd` = 1,
  `gut_gvhd_stage` = 3 (paper: severe), gut day = 35 (REPLACED: NA, see POST bullet). Sophie reads Munich's code 2 as a
  severity, not just "active". Day 35 is the sample day, an upper bound on
  onset. Log that M-AN and M-AO (patient grade 1) also have samples coded 2.
  Totals after override: `gut_gvhd` 40 yes, 34 no.
- **Overall aGVHD mirrors the gut triple.** `agvhd` = `gut_gvhd` including the
  0s, `agvhd_grade` = the gut stage, `agvhd_day_rel_transplant` = the gut day.
  For this study `agvhd` = 0 means "no GI-GvHD recorded" and `agvhd_grade` is
  a GI stage, not a composite grade; say so in the per-study comment. Skin,
  liver and cGVHD triples: not recorded -> NA.
- **`Current_GVHD_Grade` is not harmonized** (no sample-level GVHD column in
  the schema). Log only: Munich codes 0/2, never 1; Regensburg codes 0/1/2;
  6 Munich samples of grade 2 patients are coded 2 more than 3 days before
  `Onset_days`.
- **Death and end of observation** from `survival_1yr_overall` /
  `survival_1yr_days`. Code 0 (59): `death` 0, end `"EOS"` at 365. Code 1 (13):
  `death` 1, death day = `survival_1yr_days`, end `"death"` the same day.
  Code 2 (M-AI 335, M-AQ 305): `death` 0, end `"lost to follow up"` at that
  day; both have `Relapse_days` equal to the same day, i.e. last contact.
  M-AS: `death` 1 with day 365 kept as recorded; flag it in the log.
  `death_date` NA (no calendar dates).
- **Relapse.** `relapse` = `Relapse` (9 yes, 65 no; M-AV 0 as in source).
  Day = `Relapse_days`, masked to `relapse == 1`; for non-relapse patients it
  is a censoring time. M-AD keeps day 60, logged as approximate
  (`Relapse_days_only_approx` = 1). M-AG has `Relapse_days` NA: use 74, its
  death day, logged as an upper bound.
- **`cause_of_death`** = `"transplant-related mortality"` where `TRM_1yr` = 1
  (10 patients); NA for every other patient, including deaths M-AO, M-AG, M-AD.
  TRM is not defined in the paper beyond the expansion; it is modelled as the
  competing risk to relapse over 2 years, while this file is 1-year. M-AO
  (died day 88, TRM 0, Relapse 0) is the only death outside the relapse/TRM
  split; log it, and add an UNCERTAIN to the `TRM_1yr` dictionary row at C5.
- **POST samples are day 35 or later (decided 2026-12-03).** The authors'
  `meta_clinical1.xlsx` labels all 23 POST samples (15 patients) "≥ Day +35"
  in `Timepoint2` and `Day`; `Time.num` (35) is only a sort key, and the paper
  pools "time-points after day 35" ("d ≥35"). `Parsing_metadata.qmd` now
  writes `Day` = "35+" for POST (so `Day` is character). At harmonization
  "35+" -> `sample_day_rel_transplant` NA; `timepoint` stays "follow-up".
  M-AV's only sample is POST, so its gut / aGVHD day 35 no longer holds:
  `gut_gvhd_day_rel_transplant` and `agvhd_day_rel_transplant` NA for M-AV
  (`gut_gvhd` 1 and stage 3 unchanged). Also explains most "active before
  onset" POST samples (10 of 19 belong to patients with onset after day 38).
- **End of observation (decided 2026-12-03, two-year paper data).** From
  `death_2yr` / `last_followup_day_2yr`: deaths (25) `"death"` at the death
  day; alive at day 730 (34) `"EOS"` at 730; alive but followed for less than
  730 days (15: M-AE, M-AI, M-AK, M-AL, M-AM, M-AN, R-AV, R-AW, R-AX, R-AY,
  R-BB, R-BC, R-BD, R-BE, R-BF; days 580-702) `"lost to follow up"` at their
  last follow-up day. R-BP and R-CA died at exactly day 730: kept as deaths on
  that day; log the coincidence with the window end.
- **Placeholder days.** In `meta_clinical1.xlsx`, `Time.num` -50 (DONOR) and
  -25 (IDX) are sort keys, not sampling days.
  - DONOR samples ERR10966696 (R-AG-0) and ERR10966712 (R-AL-0) are stool from
    the stem cell donor but carry the recipient's ID. `sample_source` =
    `"donor"`; `person` = a donor ID of its own (e.g. `R-AL-donor`), never the
    recipient's; recipient covariates and all outcomes NA; `disease` =
    `"none"` and `transplant_type` = `"none"` (Liu precedent);
    `sample_day_rel_transplant` NA; `timepoint` = `"pre-conditioning"`.
  - IDX sample ERR10966617 (M-AI-1) is M-AI's own: keeps M-AI's `person` and
    outcomes; `sample_day_rel_transplant` NA; `timepoint` =
    `"pre-conditioning"` (ordered before COND at day -7).
- **Covariates.** `Conditioning_Regimen` 0 = RIC, 1 = MAC ->
  `conditioning_intensity`. `TBI` -> `conditioning_tbi`. `Graft_type` 0 ->
  PBSC; 1 -> bone marrow (decided 2026-12-03: the paper's Source Data names
  the stem cell source per patient, BM 14/14 = code 1 and PBSC 63/63 = code 0;
  Supp. Table 1 totals agree). OrbergMO: 13 bone marrow, 61 PBSC (M-AV from
  the paper). `Male_Sex` -> `sex`; `Patient_Age` -> `age`.
  `Disease` through `harmonize_disease()`: `Myelom` and `MM` are both multiple
  myeloma; MDS/MPN -> "myelodysplastic/myeloproliferative neoplasm" (new
  value, see Jarosch covariates); translate the German spellings (Myelosarkom, Myelofibrose, OMF,
  OMF nach ET). Not recorded -> NA: `conditioning_regimen`,
  `conditioning_serotherapy`, `gvhd_prophylaxis`, `gvhd_prophylaxis_cni`,
  engraftment, secondary outcomes, `nutrition`. No schema column, so not
  harmonized: `Donor_type`, `Steroidrefractory`, `HCT_CI`, `Prophylaxe`, the
  antibiotic / antifungal / antiviral columns.

### Spindelboek outcome and covariate coding (review with Sophie started 2026-12-03)

Sources: `spindelboek_meta_qiime.tsv`, the paper, and Supplementary Table 1 /
Supplementary Fig. 2 (in `Manuscript/sj-doc-2-...doc`, also via the
`spindelboeck2021-paper` skill). Items still open are listed under
"Stop-and-ask candidates".

- **Patient E had two allogeneic HSCTs, and day 0 is the second.**
  Supp. Table 1 lists two stem cell donors ("1. female HID; 2. male HID",
  HID = haploidentical donor) and two GVHD prophylaxis regimens ("1. Cyclo,
  CsA, MMF; 2. Cyclo, Tacrolimus, MMF"). These are not FMTs: E had 3 FMTs,
  and HLA categories and prophylaxis only apply to stem cell grafts. In Supp.
  Fig. 2, E's tacrolimus and MMF start about day +5 with no cyclosporine,
  which is the second regimen's post-transplant cyclophosphamide schedule.
  So every E day is relative to the second HSCT; use E's days as recorded.
  Transplant-specific covariates for E come from the second HSCT (donor
  male HID; prophylaxis Cyclo + Tacrolimus + MMF, so CNI = tacrolimus).
  The paper never states this in words; log the evidence.
- **Dictionary corrections (done 2026-12-03 in `data_dictionaries.xlsx`).**
  `GVHD_Onset_Grade` is the highest single-organ stage at aGVHD onset, not an
  overall grade. `gut_gvhd_grade` is the lower GI stage at the FIRST FMT, not
  at onset. `Donor sex` is the stem cell donor's sex, not the FMT donor's.
  Patient C's onset stage (1) is not printed in Supp. Table 1 (UNCERTAIN).
  Every patient was overall grade IV at the first FMT.
- **End of observation (revised with Sophie 2026-12-04).** Deaths:
  `"death"` at `death_day`. The two survivors use their last stool sample as
  last observation: G day +305 (`aGvHD_d123-post-FMT5`), H day +594
  (`aGvHD_d69-post-FMT5`), reason `"last observation"`. The earlier discharge
  days (G +215, H +564) were a hospital discharge from the "Clinical
  response" cell, not end of follow-up, and both have later samples. Log
  that true follow-up is longer (Methods: censoring on 31 December 2019;
  Fig. 2a censoring ticks about 545 and 614 days after the first FMT, which
  cannot be assigned to G or H), so these are conservative lower bounds.
- **FMT days (decided 2026-12-03).** Supplementary Table 1 wins wherever it
  prints a day; Supp. Fig. 2 only for intermediate FMTs the table omits.
  `patient_fmts` in `Spindelboek2021/Metadata/Parsing_metadata.qmd` corrected:
  E FMT2 60 -> 66; H FMT5 518 -> 525; J FMT2 111 -> 109; I whole series +14
  (35/42/49/55/65). The table's "days after the preceding FMT" infection
  entries confirm I's 35 and 65 and J's 109. Affects 34 patient samples
  (I 20, H 8, E 4, J 2). The qmd also reads the deposit typo "donor-FTM1"
  (K5175-36) as FMT1. Sophie re-runs the qmd to regenerate the TSV; until
  then the TSV holds the old days.
- **FMT donor stool rows (decided 2026-12-03; count corrected 2026-12-04).**
  There are 28 donor runs (14 specimens in duplicate, matching the
  supplement's "donors (n=14)"), not 26: K4389-26/27 (case 2,
  `aGvHD_donor-FMT1`) are typed `patient` in the ENA deposit and the qmd now
  retypes every title containing "donor" as `"donor"`, so they become
  `B-donor-FMT1` instead of carrying Patient B's clinical data. All 28 are FMT stool
  donors (not stem cell donors, not negative controls). `sample_source` =
  `"donor"`. `person`: linked rows = `<Patient>-donor-FMT<n>` (e.g.
  `A-donor-FMT2`), because one patient's FMTs may come from different
  stool donors; the duplicate runs of one specimen share a person. Cases 40
  and 50 (no patient; probably banked donors, used after the fourth
  patient) = `donor-1` and `donor-2`, matching their titles. Everything else
  follows the Liu / Orberg donor rule: recipient covariates and outcomes NA,
  `disease` and `transplant_type` `"none"`, `sample_day_rel_transplant` NA,
  `timepoint` `"pre-conditioning"`.
- **`bloodstream_infection`** is derived from the free-text `Infection`
  column (rules to be set at C3 family 8; Liu's mapping is the precedent).
  `Infection` is Supp. Table 1 "Infectious events after first FMT": the
  window starts at the first FMT, not at HSCT, so infections between HSCT
  and FMT are not captured; log this. Patient G ("-" in the source) is now
  `"none"` in the TSV (qmd fix 2026-12-04), so G's BSI = 0, not NA.
- **GVHD outcomes (decided with Sophie 2026-12-07).** The harmonizer
  fills only the unambiguous parts. `agvhd = 1` and `gut_gvhd = 1` for
  every patient (steroid-refractory intestinal aGVHD case series);
  `agvhd_day_rel_transplant = GVHD_Onset_Day`. Left NA for Sophie to
  handle in `Merging_Metadata.qmd`: `agvhd_grade` (`GVHD_Onset_Grade`
  is the highest single-organ stage at onset, and the only overall
  grade is IV at the first FMT), `gut_gvhd_stage` (`gut_gvhd_grade`
  is the lower GI stage at the first FMT), `gut_gvhd_day_rel_transplant`
  (`lower_gut_gvhd_day` ignores upper-gut onset, e.g. patient C upper
  gut day 19 vs lower gut 22), and the skin and liver triples
  (`GVHD_Onset_Organ` only names organs at onset, so absence is not a
  documented negative). `cgvhd` and `relapse` are not recorded -> NA.

### Jarosch outcome and covariate coding (review with Sophie started 2026-12-03)

Sources: `jarosch_clinical_16s.tsv` (52 biopsies, 39 patients), the paper
and Table S1 (via the `jarosch2023-paper` skill). 16S is from biopsy-matched
STOOL ("taken at least in the week of biopsy, for most... on the same day").
No death, relapse or follow-up data exist; every value is status at a biopsy.

- **GVHD event and severity come from the clinical Glucksberg columns**
  (decided 2026-12-03). `gut_gvhd` = 1 if `clinical GvHD GI` > 0 (28 patients),
  else 0 (11); `gut_gvhd_stage` = the GI stage 0-4. `agvhd` = 1 if
  `clinical GvHD total` > 0 (31), else 0 (8); `agvhd_grade` = the total 0-4.
  Matches how the other studies grade GVHD and the paper's own severity split
  (GI score 0-1 mild, 2-4 severe). Not harmonized: `GvHD (Lerner)` (histologic
  scale) and the binary `GvHD`, which equals `Bx Timepoint` exactly (Onset or
  Course = 1, Screening = 0) and so labels the biopsy context, not a finding.
  Log the conflict: 6 Screening-only patients have clinical GI stage 1-4 at
  biopsy (e.g. Patient 58, 4/4 on steroids), and 4 patients with `GvHD` = 1
  have clinical GI 0 (e.g. Patient 14, Onset, Lerner 3).

- **Outcome level is the patient** (max across that patient's biopsies).
  Clinical grades are constant within patient except Patient 57 (4/4 on day
  21, 3/3 on day 22), which takes 4/4.
- **Event days (decided 2026-12-03).** `gut_gvhd_day_rel_transplant` = the
  earliest `Bx Timepoint == "Onset"` biopsy day for the 15 `gut_gvhd` = 1
  patients with one; `agvhd_day_rel_transplant` the same for the 17 `agvhd`
  = 1 patients with one. Onset biopsies are within 7 days of first GvHD
  symptoms (any organ), so the day is an upper bound on onset. All other
  patients (Course-only, Screening-only): NA. Log label inconsistencies:
  Patient 56 has Onset (sigmoid) and Course (pars descendens) biopsies on
  the same day 154, and Patient 60 has Onset and Screening (both sigmoid) on
  day 14; each pair is one scRNA-seq and one ChipCytometry biopsy with
  different 16S profiles. (Patient 64's Screening biopsy, cited earlier, is
  not in the 16S set; corrected 2026-12-04.) All Jarosch biopsies are GI (no skin).

- **Age (decided 2026-12-03).** `age` = midpoint of the printed band
  (55-60 -> 57.5, 50-54 -> 52), about +/-2.5 years; no `age_band` column.
  Patient 56 = 55 (band transition; updated 2026-12-04, was 52): its bands
  conflict on the same day (154: 55-60 and 50-54; 350: 50-54). Midpoint strategy and the erratum are noted on the Jarosch
  `age of patient` dictionary row.

- **Join is one-to-many (paper audit 2026-12-03).** The 52 biopsy rows hold
  only 46 distinct alpha-diversity profiles: same-day biopsies of Patients 61
  (4 rows), 59 (3) and 65 (2) share one stool profile, so one 16S run can match
  several biopsy rows. Patient-level outcomes are unaffected (patient max),
  but sample-level fields can disagree between the matched biopsies (Patient
  56 day 154: Onset vs Course, steroids yes vs no, age band 55-60 vs 50-54).
  The mapping step needs a rule for runs matching several biopsies. Stool was
  collected "at least in the week of biopsy", so the biopsy day is only an
  approximate `sample_day_rel_transplant`.
- **Covariates (decided 2026-12-03).** `sex` from `gender` (m/f).
  `transplant_type`: PBSC -> peripheral blood stem cells (33 patients), BM ->
  bone marrow (6). `conditioning_tbi` = 1 if the regimen contains TBI.
  `conditioning_regimen` = sorted tokens without TBI, using the Table S1
  legend: FBM = flu + carmustine (BCNU) + mel -> `bcnu/flu/mel`; FTM = flu +
  thiotepa + mel -> `flu/mel/thio`; new tokens `bcnu`, `eto` (VP16), `amsa`
  and `arac` (FLAMSA = flu + Ara-C + amsacrine). `conditioning_serotherapy` NA
  (no ATG recorded). `conditioning_intensity`: RIC -> RIC (32 patients);
  "Standard" -> MAC (7; undefined in the legend, all TBI-based). `disease`:
  "Hdogkin" -> Hodgkin lymphoma; B-NHL and T-NHL -> non-Hodgkin lymphoma;
  MDS/MPN -> NEW canonical value "myelodysplastic/myeloproliferative
  neoplasm" (also used for OrbergMO's MDS/MPN). Not harmonized (no schema
  column): donor type, HLA, donor age/sex, steroid columns, ABX, biomarkers,
  alpha metrics.
- **GVHD prophylaxis, NEW level `cni-mmf-ptcy` (cross-study, decided
  2026-12-03).** Add to `gvhd_prophylaxis_levels` for post-transplant
  cyclophosphamide + CNI + MMF. Jarosch: PTCy/Tacro/MMF -> `cni-mmf-ptcy`,
  CNI tacrolimus (10 patients); CyA/MTX -> `cni-mtx` (25); CyA/MMF ->
  `cni-mmf` (3); CyA/Bortezomib -> `other` (1); CNI cyclosporine for the
  CyA rows. Spindelboek: Patient E's second regimen (Cyclo, Tacrolimus, MMF)
  -> `cni-mmf-ptcy` / tacrolimus; "CsA, MMF" -> `cni-mmf`, "CsA, MTX" ->
  `cni-mtx`, CNI cyclosporine.

### Round 1 corrections from the paper audit (2026-12-03)

Decided with Sophie while working through
`Merging/Metadata/Harmonization/to_log/paper_audit_2026-12-03/README.md`.
These change existing round 1 code; the harmonizer prompts must apply them
and log each one in the decision log.

- **`disease` for ALL studies = each study's own label spelled out, no grouping
  (decided 2026-12-04; DONE in the harmonizer).** Implemented as the
  `disease_labels` crosswalk in `harmonize_gvhd_metadata.R` (rows for all nine
  studies, including Jarosch, OrbergMO and Spindelboeck for when they are
  wired in), QA table `unmapped_disease_values`, tests passing (229 checks),
  decision-log entry 2026-12-04. This supersedes the disease bullets in the
  Jarosch and OrbergMO subsections above (no "myelodysplastic/myeloproliferative
  neoplasm" grouping value, no German-to-category mapping): use the
  `disease_labels` rows instead.

- **Artacho `Myelosuppression` is conditioning intensity (DONE 2026-12-07 in
  the harmonizer).** Table S1 footnote
  (e) "0 = complete; 1 = reduced"; a second footnote calls the groups
  "reduced" vs "intense myelosuppression treatment"; Methods list
  "conditioning intensity, either reduced or complete" (citing Bacigalupo
  2009). Code 1 patients are older (mean 54.6 vs 39.1). New rule:
  `conditioning_intensity` 0 -> MAC (60 patients, 98 samples), 1 -> RIC (45,
  74). Log that "reduced" may include NMA, which cannot be separated. Remove
  the code comment calling it a toxicity outcome. Artacho was the only source
  of `myelosuppression`, so DROP `myelosuppression` from `target_cols`,
  `binary_outcome_cols` and the secondary-outcome QA (it would be all NA).
- **Artacho nutrition (DONE 2026-12-07 in the harmonizer).**
  `Parenteral.Nutrition` Yes -> `parenteral`, No ->
  `oral` (was `enteral`, which nothing in the paper supports; "No" means no
  PN, and oral intake is the reasonable assumption, decided with Sophie). The
  flag describes the transplant course, so it is kept only for the 68
  post-transplant samples (Artacho's post samples, days 11-17); the 104
  pre-transplant samples (days -12 to 0) get `nutrition` NA. Log both choices.
- **Nutrition is "support during the transplant course" for every study
  (decided 2026-12-03; DONE 2026-12-07 in the harmonizer).** Samples taken
  before transplant (day < 0 for
  DAmico and Vallet; Artacho's pre samples, which include day 0) get
  `nutrition` NA. DAmico: the 20 PRE samples (days -15 to 0 after the
  Figure 1 correction below) lose their feeding-group label; identify them by
  the PRE label in `HostID`, not by day < 0, because P7's PRE sample now
  reads as day 0. Vallet: 19 samples with `j.hsct` < 0 become NA.
  State the definition in the `nutrition` block comment and in
  Canonical_Schema at C5.
- **Fujimoto organ stages come from Supplementary Table 2 (DONE 2026-12-07
  in the harmonizer).** The paper gives
  the maximum skin, liver and gut stage (0-4) for each of the 21 aGVHD
  patients; the harmonizer copied the overall grade instead (wrong for 11/14
  gut and 11/14 skin patients). `Fujimoto2024/Metadata/Parsing_metadata.qmd`
  now reads the table (`Raw_metadata/fujimoto2024_supp_table2_p15.csv`,
  `_p16.csv`) and adds `AGVHD_Skin_MaxStage`, `AGVHD_Liver_MaxStage`,
  `AGVHD_Gut_MaxStage` (blank for patients without aGVHD). New rule:
  `<organ>_gvhd_stage` = that column; 0 for AGVHD = 0 patients (no aGVHD, a
  documented negative). Organ yes/no unchanged (stage > 0 reproduces
  `AGVHD_Organ` exactly). Fujimoto moves to the grade-per-organ family with
  Artacho and DAmico; update the family comment and `gvhd_stage_note` (only
  Liu still holds an overall grade in `_stage`). Log: these are MAXIMUM
  stages over the aGVHD course; organ onset days stay the overall onset day
  (earliest possible day for each organ); patient 045 is max grade II with
  gut stage 3 in the source (authors' inconsistency, kept as published).
- **Fujimoto patients 011 and 032 are one person, two transplants (DONE
  2026-12-07 in the harmonizer; TSV rename already in place).**
  Supplementary Table 2 footnote: "Patient #32 was the same patient as #11,
  who was re-transplanted after underlying disease relapsed"; the Results say
  one patient was enrolled twice. Decided with Sophie: keep two patient IDs,
  renamed in `Fujimoto2024/Metadata/Parsing_metadata.qmd` to `011a` (first
  transplant, 8 samples) and `011b` (second, 7 samples), so they stay two
  `person` values; no new schema column. Sophie will decide later what to do
  (probably exclude one). Log it in the decision log and the per-study
  comment. Note: the natural-sort crosswalk now places 011a/011b where 011
  was, so the numeric `Fujimoto_NN` IDs of patients 012-031 shift by one.
- **Liu `bloodstream_infection` from `infection_duringafter_transplant` only
  (DONE 2026-12-07 in the harmonizer).**
  `infection_details` describes the infections in the 30 days before the
  baseline stool sample: it is filled for exactly the 29 recipients with
  `infection_prior_to_transplant` = yes, and Table S2 ("Microbial Infection 30
  Days Before Baseline" 29; bacteremia 5, sinusitis 2, C. difficile 2,
  neutropenia 3) matches its strings. Dropping it removes BSI from 8582NVSS,
  9D0DVCHL, BINEWAGB, FPEBR7P4, TNSJJS0H: 9 of 57 recipients instead of 14.
  "CNS" in "CMV, CNS, rhinovirus" and "pneumonia, oral candida, CNS,
  rhinovirus" means coagulase-negative staphylococci (the source also writes
  "CNS bacteremia"); both stay BSI 0 because no bloodstream site is named
  (decided with Sophie). Fix the log's old rationale ("central nervous
  system").
- **Liu CCHWVERY death day = 100 (assumption; DONE 2026-12-07 in the harmonizer).** `deceased` = 1 with no
  `time_to_death` or cause; `right_censor_time` = 100. For the other deaths
  `right_censor_time` equals the death day (16 of 17), while 17 survivors are
  also censored at exactly day 100 (the study landmark), so the source is
  ambiguous. Decided with Sophie: assume the death occurred by day 100 and set
  `death_day_rel_transplant` = 100 (an upper bound); end of observation stays
  day 100, reason `"death"`. Log it as an assumption.
- **Liu blank `cgvhd_severity` stays 0 for every recipient** (reviewed
  2026-12-03; DONE 2026-12-07 in the harmonizer — values unchanged, log
  framing softened), including the three who died before day 100 (follow-up 61, 69,
  87 days). Log that the paper never describes cGVHD, so these negatives are
  unverified and follow-up is short.
- **Ingham `cgvhd` triple = NA for every patient (decided with Sophie;
  DONE 2026-12-07 in the harmonizer).** The
  source `cgvhd` is 0 for all 30 patients, but Table S1 reports "Chronic GvHD
  within 24 months" in 5 of the 30 subcohort patients and the Fig. 6 legend
  says P24 developed chronic GvHD on day +187 (P24 is 0 in the source). The
  source flag is therefore unreliable; Ingham contributes no cGVHD
  information. Replace the log bullet "Ingham cGVHD is a real all-negative".
- **Ingham ERR2666947 is the blank extraction control (DONE 2026-12-07 in
  the harmonizer; workbook still owed).** `sample_title`
  `negative_control`, no patient; Methods: "DNA from fecal samples and a blank
  control were isolated". Decided with Sophie: keep it, with a NEW
  `sample_source` level `"control"` (levels now `patient`, `donor`,
  `control`), so it can be filtered out or used for decontamination. All
  clinical columns NA; `person` NA. Add a test that it is the only
  `control` row. Correct the "metadata-less row" wording in the code
  comments, log and workbook.
- **Ingham `cause_of_death` decoded (decided with Sophie; DONE 2026-12-07
  in the harmonizer).** The legend is in
  the dictionary row (from the authors' Explanation_of_data.docx) and fits
  the paper: 10 -> "graft rejection or failure" (P24; Fig. 6 "died ... due to
  graft rejection after re-transplantation"), 22 -> "fungal infection" (P02,
  the only non-relapse death), 70 -> "relapse" (P09, P10, P30, all relapsed),
  900 -> "other"; 60 = chronic GvHD exists in the legend but not in the data.
  6 deaths, 19 sample rows. Replace the `EBMT_code_<n>` output and the
  "legend is absent" text; delete the workbook note that guessed 70 = GVHD,
  10 = relapse.
- **Ingham `conditioning_serotherapy` from `X197ATGmm` only (decided with
  Sophie; DONE 2026-12-07 in the harmonizer).** 23 patients, matching Table S1 "Anti-thymocyte globulin
  treatment" (23 of 30). `X10Ab` is unidentified in the paper and the authors'
  docx; dropping it moves P17 and P22 (6 samples) from 1 to 0. Remove
  "anti-CD10" from the log.
- **Ingham P29 transplant date corrected to 20-03-2012 (assumption,
  decided with Sophie 2026-12-04; DONE 2026-12-07 — TSV correction in
  place, harmonizer picks up onset = 34 directly).** `timepoint` is 14 days larger than
  `sampling_date` - `transplant_date` on all three P29 samples; 28 of 30
  patients agree exactly (P24 off by 1 day, left alone). Assumed: the
  registry transplant date (03-04-2012) is wrong and `timepoint` is right,
  since day after transplant drives the analysis and the w4/w5 titles fit
  it. `Ingham2019/Metadata/Parsing_metadata.qmd` now sets P29's
  `transplant_date` to 20-03-2012 and adds 14 days to its `tte_death`,
  `tte_tx_death`, `tte_relapse` and `censor` (alive, no relapse: follow-up
  1647.7 -> 1661.7). P29's aGVHD onset day becomes 34 (was 20), so its day-31
  sample is now before onset. Log it as an assumption.
- **DAmico PRE-sample days corrected to Figure 1 (decided with Sophie
  2026-12-04; TSV correction in Parsing_metadata.qmd, harmonizer pin DONE
  2026-12-07).** The paper gives no exact day for the pre-HSCT sample and does
  not say whether it was taken before or during conditioning ("pre-HSCT fecal
  sample", "baseline (PRE)"); Figure 1, the per-patient sampling timeline, is
  the only timing source. Seven hand-coded entries in `pre_hsct_estimates`
  (`DAmico2019/Metadata/Parsing_metadata.qmd`) were misread and are now
  E6 -5 (was -12), P8 -5 (-12), P4 -5 (-8), P6 -7 (-8), P3 -15 (-18),
  P2 -4 (-7), P7 0 (-1.5); readings are to within about half a day. Five
  samples change timepoint bin: E6, P8, P4, P6 pre-conditioning ->
  conditioning; P7 conditioning -> transplant. Log that the seven PRE samples
  at exactly -7 (E9, E5, E3, E2, E1, P6, P1) sit on the
  pre-conditioning/conditioning boundary, so their bin rests on the exact
  figure reading. Dictionary `Timepoint` row updated (PRE days read from
  Figure 1, not "derived from study design").
- **DAmico mucositis unchanged: "/" (E2) and blank (E5) stay 0 (decided with
  Sophie 2026-12-04; DONE 2026-12-07 in the harmonizer).** Both are read as "none" ("/" is a conventional mark
  for none; blank means none elsewhere in Table S2). Only fix the code comment
  and log text: drop the "documents mucositis only as a graded adverse event"
  rationale, and the counts are 1 patient / 5 samples each, not 5 patients.
- **DAmico P6 death day = 100 (assumption, decided with Sophie 2026-12-04;
  DONE 2026-12-07 in the harmonizer; same rule as Liu CCHWVERY).** Table S2 gives P6 "Outcome at +100 = d" with
  no death day (last sample day 36). Set `death_day_rel_transplant` = 100 (an
  upper bound) and end of observation day 100, reason `"death"` (was
  `"administrative"`); the other 19 patients stay `"administrative"` at 100.
  Log it as an assumption. Also log that DAmico's end of observation refers
  to clinical follow-up, not sampling: P8 has a sample at day 120.
- **DAmico `conditioning_intensity` = MAC for all 20 stays (decided with
  Sophie 2026-12-04; DONE 2026-12-07 in the harmonizer); only the rationale changes.** The paper never says
  "myeloablative" (Table S2 header is just "Conditioning regimen"), so the
  old "manuscript asserts MAC" rationale is false. New rationale: the EN
  group's regimens (Bu/TT/Flu, Bu/TT/Cy, Treo/TT/Flu) are conventionally
  myeloablative, and the Methods state that PN patients "were chosen based on
  matching the ones in the EN group in terms of age, source of stem cell,
  type of disease and conditioning regimen", so the PN group is labelled the
  same. Log as an inference; note that P7 (Cy/Flu/TBI, dose not reported) has
  no EN regimen counterpart and is the weakest case. Fix the code comment,
  log entry and dictionary `Conditioning_regimen` row.
- **DAmico `nutrition` = the paper's study group (decided with Sophie
  2026-12-04; DONE 2026-12-07 in the harmonizer).** E prefix -> `enteral`, P prefix -> `parenteral`, replacing
  the EN/PN token rule. Section 2.1 assigns groups by rule (EN > 7 days
  post-HSCT = EN group; total PN or EN < 7 days = PN group), and every result
  uses those groups. Changes: E10 (EN +1/+10 then PN +10/+13) mixed ->
  enteral; P6 (EN +1/+4 then PN) and P9 (EN +2/+4 then PN) mixed ->
  parenteral. No study now produces `mixed`; keep the level in
  `nutrition_levels` but note it is unused. PRE samples stay NA (rule above).
  The study is NOT randomized (PN patients were matched to EN patients):
  remove any RCT, randomisation or crossover wording from the code comments
  and log.
- **Vallet "non myeloablative" -> RIC (assumption, decided with Sophie
  2026-12-04; DONE 2026-12-07 in the harmonizer; was NMA).** The source, Vallet Table 1/S1 and the parent
  ALLOZITHRO trial split only myeloablative vs nonmyeloablative, with no RIC
  category or definition, so the second level is "everything not MAC". For an
  adult 2014-2015 cohort (median age 55) most are likely RIC. 35 patients, 88
  samples. Log it as an assumption that may include true NMA regimens; RIC and
  NMA are likely to be combined into non-MAC at analysis. Remove the "No RIC
  patients present" comment and the log's "non myeloablative -> NMA; no RIC
  patients".
- **Vallet end of observation from `dat.lfu` and death only (decided with
  Sophie 2026-12-04; DONE 2026-12-07 in the harmonizer).** `dat.endstudy` is filled for 18 patients: for 17 it
  equals the death date, and the only other is PG216 (002-2107-P-G, relapsed,
  alive), endstudy 2016-07-21 (day 723) vs lfu 2016-07-29 (day 731). Censor
  PG216 at lfu, day 731, reason `"EOS"`, like the other 32 survivors; drop
  `dat.endstudy` from the end-of-observation `pmin` (it never changes a death
  row). Rewrite the code comment and the dictionary `dat.endstudy` note with
  the 17 + 1 pattern. The granulocytic sarcoma finding is already handled by
  the disease change (Vallet sarcoma -> "myeloid sarcoma").
- **Dictionary pass done (2026-12-04).** Scaffold rebuilt from the re-run
  TSVs (backup `Backups/data_dictionaries_backup_pre_scaffold_rebuild_20261204.xlsx`),
  then every dictionary item in the nine audit findings files applied to
  `data_dictionaries.xlsx` (meaning/notes only; 131 rows). Jarosch's 16 new
  columns are described and the dropped biopsy-level rows (Biopsy, Origin,
  Dataset, Type, GvHD, GvHD (Lerner), age of patient, 16S data) are carried
  into biopsies, origins, datasets, GvHD (Lerner) max, age_band/age_years and
  Bx Timepoint. Spindelboek #8 (K5175-34 probably pre-FMT1) and #9 (A's FMT5
  possibly day 90) are recorded as UNCERTAIN notes only; check #8 against the
  feature table after QIIME2. Still owed for the harmonizer chat: the
  decision-log text fixes listed in each findings file, and the
  `data_dictionaries_harmonized.xlsx` batch at C5.
- **New QA check, all studies (DONE 2026-12-07 in the harmonizer).**
  `sample_date` - `transplant_date` must equal
  `sample_day_rel_transplant` wherever all three exist; expected non-empty
  rows today: Ingham P24 (3 samples, 1 day). Implemented as
  `sample_date_mismatches` in `build_qa()`; contains exactly the three P24
  rows (ERR2666922/23/24), diff_days vs recorded sample_day_rel_transplant
  -20/-19, 20/21, 33/34.

---

## Files in play

| Role | Path |
|---|---|
| Per-study raw dictionaries (scaffold + meanings) | `Merging/Metadata/Data_Dictionaries/data_dictionaries.xlsx` |
| Scaffold builder | `Merging/Metadata/Data_Dictionaries/build_data_dictionary.R` |
| Dictionary prompts from round 1 (reuse as templates) | `Merging/Metadata/Data_Dictionaries/Data_Dictionary_Scripts/First_pass.txt`, `*_parsing.txt` |
| Harmonized workbook (Canonical_Schema, Value_Map, Coverage, Harmonization_Summary + study sheets) | `Merging/Metadata/Harmonization/data_dictionaries_harmonized.xlsx` |
| Harmonizer / tests / decision log | `Merging/Metadata/Harmonization/harmonize_gvhd_metadata.R`, `test_harmonize_gvhd_metadata.R`, `to_log/harmonization_decisions.md` |
| Variable-addition prompt template | `Merging/Metadata/Harmonization/PROMPT_TEMPLATE.md` |
| Writes `Merging/merged_metadata.tsv` | `Merging/Metadata/Merging_Metadata.qmd` (currently has a Jarosch stub: sample-id + study only) |
| Palette / study labels | `Functions/study_colors.R` |

Source metadata for the new cohorts:

| Cohort | Sample table | Clinical / supporting sources |
|---|---|---|
| Jarosch | `Jarosch2023/Metadata/Raw_metadata/meta_samples.csv` (53 ENA runs) | `Raw_metadata/meta_clinical.csv` (83 biopsy rows), `jarosch_metadata_mapping.xlsx`, `Manuscript/manuscript.pdf`, `Manuscript/Supplement 1.pdf` |
| OrbergMO | `OrbergMO2024/Metadata/orbergMO_meta_qiime.tsv` (269 x 33, rebuilt 2026-10-16) | `Metadata/Parsing_metadata.qmd`, `Raw_metadata/meta_clinical1.xlsx` (sample-level), `Raw_metadata/meta_clinical4.csv` (patient outcomes; `meta_clinical3.xlsx` is the xlsx copy), `meta_clinical2.xlsx`, `Orberg2024/Manuscript/` (paper PDF + supplementary `mapping_wsm.xlsx`). `Raw_metadata/processing.Rmd` and `processed.rds` are NOT useful (downstream metabolomics code and the authors' phyloseq, same unlabelled codes); leave them in place, do not use them. |
| Spindelboek | `Spindelboek2021/Metadata/spindelboek_meta_qiime.tsv` (206 x 31) | `Metadata/Parsing_metadata.qmd` (hand-entered `patient_fmts` FMT-day table), `Raw_metadata/meta_clinical.xlsx`, `Manuscript/` PDF + `sj-doc-2-...doc` supplement |

---

## Step 0 — Pre-flight

1. **Commit the placeholder sheets.** `Merging/Metadata/Data_Dictionaries/data_dictionaries.xlsx` is modified
   and uncommitted (empty `Jarosch`, `OrbergMO`, `Spindelboek` sheets added).
   `Spindelboek2021/Metadata/Parsing_metadata.qmd` and its `Raw_metadata/`
   inputs are untracked. Commit both before anything rewrites them.
2. **Round 1 workbook batch is still owed.** `data_dictionaries_harmonized.xlsx`
   was last written 2026-08-17, but the decision log has entries through
   2026-08-19, each ending in "Workbook edits still owed", and the log was
   never cleared. Decide with Sophie: fold round 1 into the workbook first
   (cleanest), or let it ride and do one combined batch at C5.
3. **Back up `data_dictionaries.xlsx`** before running `build_data_dictionary.R`.
   The script rewrites the whole workbook from its `studies` list with
   `write_xlsx()`; manual columns are carried forward only for sheets in that
   list.
4. **R is not on the PATH in the computer-side shell** used by cloud sessions.
   Follow the root CLAUDE.md fallback (apt-install R in the container, stage
   the TSVs, run there). In Positron locally, run normally.

---

## Phase A — Data dictionary (same process as round 1)

**A1. Dictionary-ready source table**, one row per sample (or per clinical unit
for Jarosch), with a `sample-id` column.
- OrbergMO: already ready.
- Spindelboek: the ID column is `Run`. Rename to `sample-id` in
  `Parsing_metadata.qmd` and re-export (preferred over teaching
  `ensure_sample_id()` another alias).
- Jarosch: there is no sample to clinical link yet, so the dictionary is built
  from the **clinical** side: `meta_clinical.csv` filtered to `16S data == "yes"`
  (52 biopsy rows, 39 patients), written to
  `Jarosch2023/Metadata/jarosch_clinical_16s.tsv`. The ENA run fields are
  boilerplate and can be documented in A3 from `meta_samples.csv` in a second
  block on the same sheet, or skipped.

**A2. Scaffold.** Add the three cohorts to `studies` in
`build_data_dictionary.R`:
- `OrbergMO`: `patient_key = "Patient"`
- `Spindelboek`: `patient_key = "Patient"`. Note 4 donor rows (cases 40, 50)
  have no `Patient`; `classify_variation()` drops NA keys, so check their
  columns are not misclassified. `case` is an alternative key.
- `Jarosch`: `patient_key = "Patient"` on `jarosch_meta_qiime.tsv` (switched
  from `jarosch_clinical_16s.tsv` on 2026-12-04; the sheet now describes the
  53-run TSV, and its row counts depend on the DUMMY stool-to-run mapping).
Run, confirm all nine sheets survive with round 1 annotations intact, compare
variation counts printed to console.

**A3. Technical pass.** Adapt `First_pass.txt` to the three new sheets only:
fill `meaning` + `notes` for CONSTANT / UNIQUE_ID / ALL_MISSING rows, with the
"UNCERTAIN: constant in this study but analytically meaningful" flag.

**A4. Meanings pass, one prompt per study,** modeled on
`Merging/Metadata/Data_Dictionaries/Data_Dictionary_Scripts/Vallet_parsing.txt`
(meaning + units + value key; UNCERTAIN prefix with basis; flag redundant columns
and one-hot groups; print the UNCERTAIN queue at the end). Save each as
`Merging/Metadata/Data_Dictionaries/Data_Dictionary_Scripts/<Study>_parsing.txt`.
Study-specific hints to include:
- **Jarosch**: German center (Regensburg). `GvHD (Lerner)` is the histologic
  Lerner grade of the biopsy; `clinical GvHD total` / `clinical GvHD GI` are the
  clinical overall grade and GI stage; `d after aHSCT` is the biopsy day;
  `Bx Timepoint` is Screening / Onset / Course (one row is misspelled
  `Sceening`). Age and donor age are 5-year bands, not numbers.
- **OrbergMO**: rebuilt 2026-10-16 (33 columns). Integer codes with no key in
  the TSV; the paper and supplement (incl. `mapping_wsm.xlsx`) are the only
  real key. See Decisions for the `Current_GVHD_Grade` vs `GVHD` /
  `GVHD_Grade` distinction. Full hint list lives in `OrbergMO_parsing.txt`.
- **Spindelboek**: FMT case series for steroid-refractory aGVHD (so
  `gut_gvhd` is constant 1 by design). `Time` is the sample day; "pre" samples
  are stored as `<FMT day` (86 rows) and are upper bounds, not days.
  `fmt_cycle_day` comes from the hand-entered `patient_fmts` table in
  `Parsing_metadata.qmd`; verify it against the paper. Semicolon-joined values
  (`Donor sex` "female; male", `Donor match` "HID; HID", two prophylaxis
  regimens) suggest second transplants. Infection fields are parallel
  semicolon lists with days from HSCT and from FMT.

**Note tags in `notes` (rule added 2026-10-16 after the OrbergMO `Center` error).**
The meanings pass on OrbergMO copied the first-pass flag "UNCERTAIN: constant
in this study but analytically meaningful" onto `Center`, which is
PATIENT_LEVEL with two values (MUC 90 samples, REG 179). The flag came from
the `batch` row directly above it, and was used to mean "matters at merge".
To stop that:
- `UNCERTAIN:` means only "the meaning is inferred, not confirmed by a source".
- `CONSTANT-BUT-MEANINGFUL:` replaces the first-pass flag, and is allowed only
  on rows whose `variation` is CONSTANT.
- `MERGE NOTE:` is for anything that matters at pooling (site, batch, cohort
  design) and makes no claim about variation or certainty.
- The `n_unique` / `variation` columns are computed from the data. Never
  write a note that contradicts them.
- Every meanings prompt ends with a consistency check before commit (see the
  `*_parsing.txt` files): no "constant" wording on non-CONSTANT rows, and
  every `CONSTANT-BUT-MEANINGFUL:` row is CONSTANT.

**A5. Review.** Sophie clears the UNCERTAIN queue for each study before its
harmonization starts. Commit each study's dictionary as
`[<Study>] data dictionary meanings`.

---

## Phase B — Jarosch mapping scaffolding

**Rebuilt 2026-12-04 with Sophie (supersedes the earlier biopsy-keyed contract).**
`Jarosch2023/Metadata/Parsing_metada.qmd` builds, from `meta_clinical.csv` (52
biopsies with 16S) and `meta_samples.csv` (53 runs):

1. **Patient table** (39 patients): covariates (`gender` ... `Stem cell
   source`), `age_band` (printed band(s)) and `age_years` (band midpoint;
   Patient 56 = 55, the band transition), `n_biopsies_16s`,
   `clinical_GvHD_total_max`, `clinical_GvHD_GI_max` (patient max),
   `first_onset_bx_day` (earliest Onset biopsy).
2. **Stool table** (46 rows, one per distinct authors' alpha-diversity profile;
   `stool_id` e.g. `P56_d154_a`): sample-level fields collapsed over the stool
   sample's biopsies (they must agree; the qmd stops otherwise), `GvHD (Lerner)
   max`, and the biopsies / origins / assays listed.
3. **Stool-to-run mapping**: authors' `jarosch_stool_to_run.tsv` if present,
   else `jarosch_stool_to_run_DUMMY.tsv` (fixed seed 20261204; 40 stools get a
   random run, one gets a second run, 12 runs unmapped; NOT built from the
   alpha matching). Contract: `sample-id`, `stool_id` (blank allowed),
   `mapping_source` ("authors" / "DUMMY"). Big red warning in the qmd.
4. **`jarosch_meta_qiime.tsv`** (53 runs x 41 columns): runs joined to mapping,
   stool and patient tables; unmapped runs keep empty covariates. Sophie
   expects some runs to be other individuals and excluded later.

Biopsy-level corrections in the qmd (decided 2026-12-04): Patient 56 day 154
(two stool samples, Onset vs Course, steroids yes vs no) -> both Onset,
steroid treatment and steroid refractory NA; Patient 60 day 14 (Onset vs
Screening, all else equal) -> both Onset; "Sceening" -> "Screening". These are
the only conflicts: within a stool profile no sample-level field disagrees
(Patients 59, 61, 65), and only Patient 56's age varies within patient.

**Harmonizer behavior (to build next).** `harmonize_jarosch()` reads
`jarosch_meta_qiime.tsv`; rows without `stool_id` get NA clinical columns;
`mapping_source` is carried to a QA table and `Merging_Metadata.qmd` refuses
to write `merged_metadata.tsv` while any Jarosch row is "DUMMY". Tests keep
mapping-agnostic checks separate from a clearly marked mapping-dependent
block.

---

## Phase C — Harmonization

**C1. Wiring.** Add to `study_labels`, `person_prefixes`, `harmonize_all()`
(arguments, `ensure_sample_id`, crosswalk, `bind_rows`), and
`Functions/study_colors.R` (Jarosch already exists there; OrbergMO and
Spindelboek need hues, and `study_key()` must accept them). Labels decided
2026-10-28: `Jarosch`, `Orberg`, `Spindelboeck` (see Decisions). The palette
and `study_key()` part of this step is done; `study_labels` / `person_prefixes`
in the harmonizer are not. Write any
Orberg helper so OrbergSJ can reuse it.

**C2. Core columns** for each study: `sample-id`, `study`, `person`,
`sample_source` (new, all nine studies; see Decisions), `sex`, `age`,
`disease`, `sample_date`, `sample_day_rel_transplant`, `timepoint`.

**C3. Variable families**, one prompt per family across all three cohorts,
filled in from `Merging/Metadata/Harmonization/PROMPT_TEMPLATE.md`, in round 1 order:
1. aGVHD triple + organ triples (gut, skin, liver), cGVHD triple
2. death (+ `death_date`, `cause_of_death`), relapse
3. transplant_type
4. conditioning (intensity, regimen, TBI, serotherapy)
5. gvhd_prophylaxis, gvhd_prophylaxis_cni
6. anc / platelet engraftment
7. end_observation reason + day
8. secondary outcomes (myelosuppression, mucositis, bloodstream_infection, bronchiolitis_obliterans)
9. nutrition
Columns a study does not record are logged as "not recorded -> NA", not omitted.

**C4. Tests.** Extend Part 2 of `test_harmonize_gvhd_metadata.R` to nine
cohorts; add per-study cross-tabs; run against the real TSVs and paste the
output into the decision-log entry.

**C5. End-of-round workbook batch** (its own prompt, starts with the
`~$data_dictionaries_harmonized.xlsx` lock check): copy the three study sheets
into the harmonized workbook, add Canonical_Schema / Value_Map / Coverage /
Harmonization_Summary rows, then clear the "still owed" items from the log.

**C6. Re-run `Merging_Metadata.qmd`**, replacing the Jarosch stub. Blocked on the
real Jarosch mapping. This also clears the stale `Liu2017` rows noted in round 1.

---

## Stop-and-ask candidates still open

Resolved items moved to Decisions above. Still to raise when reached:

- None open as of 2026-12-03 (A5 review finished for all three cohorts).
- **Paper audit of all nine studies (2026-12-03)**, pending review with Sophie
  one item at a time: `Merging/Metadata/Harmonization/to_log/paper_audit_2026-12-03/README.md`
  (21 value-changing findings; per-study files alongside). Several touch
  decisions recorded above (OrbergMO outcomes and POST days, Spindelboek
  donor rows and last observation, Jarosch join).

---

## Commit messages

`[Merging] ...` for shared scaffolding and the workbook; `[Jarosch2023] ...`,
`[OrbergMO2024] ...`, `[Spindelboek2021] ...` for study-specific changes.
