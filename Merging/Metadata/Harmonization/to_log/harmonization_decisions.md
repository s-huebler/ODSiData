# Harmonization decision log

> **Path note (2026-10-28):** entries dated before 2026-10-28 use the old flat `Merging/` layout. New locations: `Merging/Harmonization/` → `Merging/Metadata/Harmonization/`; `Merging/data_dictionaries.xlsx` → `Merging/Metadata/Data_Dictionaries/data_dictionaries.xlsx`; `Merging/ReadCounts/` → `Merging/Samples/ReadCounts/`; `Merging/full_cohort/` → `Merging/Samples/full_cohort/`.

Running record of harmonization changes made after the first pass. Each entry
notes what changed, why, and what still needs to be reflected in
`data_dictionaries_harmonized.xlsx`. At the end of this round these decisions
get folded into the workbook (`Canonical_Schema`, `Value_Map`,
`Harmonization_Summary`, and the per-study sheets) and the log is cleared.

Code: `Merging/Harmonization/harmonize_gvhd_metadata.R`

---

## 2026-08-17 — Binary outcomes recoded yes/no -> 1/0

**Decision.** `gut_gvhd`, `death` and `relapse` are now coded `1` (event
occurred) / `0` (event did not occur). `NA` continues to mean unknown or not
applicable. `sex` is unchanged (still `male` / `female`) and disease labels are
unchanged.

**Why.** Numeric event coding drops straight into the modelling code without a
recode step, and matches how the source studies (Ingham `death`/`relapse`,
Fujimoto `AGVHD`, Vallet `relapse01`) already store their event indicators.

**Implementation.** New shared helper `harmonize_binary(event)` takes a logical
vector and returns `"1"` / `"0"` / `NA`. Every study's event logic now produces
a logical and is passed through it, so the coding lives in exactly one place.
Downstream masks that previously tested `== "yes"` now test `== "1"`
(Fujimoto and Liu `gut_gvhd_day_rel_transplant`).

**QA.** `build_qa()$invalid_binary_values` now flags anything that is not
`"0"` or `"1"`.

**Workbook edits still owed.**

- `Canonical_Schema`: rows 10 (`gut_gvhd`), 13 (`death`), 17 (`relapse`) —
  change `canonical_format_or_values` from `yes | no` to `1 | 0`.
- `Value_Map`: update every yes/no target mapping.
- Per-study sheets, `harmonized_values` column: Artacho `gut_gvhd_grade`,
  DAmico `gut_gvhd_grade` / `Outcome_at_100`, Fujimoto `AGVHD` /
  `AGVHD_Organ`, Ingham `death` / `relapse`, Liu `agvhd_gut` / `deceased` /
  `relapsed`, Vallet `dat.death` / `relapse01`.

---

## 2026-08-17 — New target column `timepoint`

**Decision.** Added `timepoint` to `target_cols`, positioned immediately after
`person`. It is a sample-level ordered phase label with six canonical values:

| value | shared day rule (day relative to transplant, day 0 = graft infusion) |
|---|---|
| `pre-conditioning` | day < -7 |
| `conditioning` | -7 <= day < -1 |
| `transplant` | -1 <= day <= 1 |
| `pre-engraftment` | 1 < day < 14 |
| `engraftment` | 14 <= day < 21 |
| `follow-up` | day >= 21 |

Hyphenated spelling is canonical throughout (`pre-conditioning`, not
`preconditioning`). Values are exported as an exported vector
`timepoint_levels` in the stated order, so downstream code can factor on it.

**Why.** Sample day relative to transplant is not comparable across studies
that sample on different schedules, and two studies (Liu, and the Fujimoto
`pre` label) have no numeric day at all. A coarse phase label gives a common
grouping variable for cross-study comparison while
`sample_day_rel_transplant` is retained unchanged for anything that needs the
exact day.

**Implementation.** New shared function `harmonize_timepoint(day)` implements
the table above. Studies with a usable numeric day call it directly; studies
without one override inside their own `harmonize_*` function.

### Per-study rules

| study | rule | source columns |
|---|---|---|
| Artacho | shared day rule on the numeric `Timepoint` | `Timepoint` |
| DAmico | shared day rule on the numeric `Timepoint` | `Timepoint` |
| Fujimoto | `pre` -> `pre-conditioning`; otherwise pull the integer following `day` from `Timepoint` and apply the shared rule | `Timepoint` |
| Ingham | shared day rule on the numeric `timepoint` | `timepoint` |
| Liu2017 | every row -> `pre-conditioning` | none (fixed) |
| Vallet | day >= -1: shared rule on `j.hsct`. day < -1: `sample.time` < `dat.cond` -> `pre-conditioning`, else `conditioning` | `j.hsct`, `sample.time`, `dat.cond`, `dat.hsct` |

**Decisions taken along the way.**

- *Artacho pre/post.* Artacho carries both `Timepoint_Class` (pre/post) and a
  numeric `Timepoint`. The numeric day wins: it is more precise and correctly
  splits `post` (days 11-15) into `pre-engraftment` and `engraftment`, and day-0
  `pre` samples into `transplant`. `Timepoint_Class` is not used.
- *Liu2017.* All samples are single pre-transplant draws with no day or date in
  the source, so the label is assigned by study design rather than derived.
  This includes donor rows.
- *Fujimoto `pre`.* Corresponds to the `Baseline1` preconditioning baseline
  flag. `sample_day_rel_transplant` stays `NA` for these rows — the timepoint
  label is asserted, not derived, so no fake day is manufactured.
- *Vallet.* Vallet is the only study recording an actual conditioning start
  date (`dat.cond`), so its pre-transplant split uses the real regimen start
  instead of the shared -7 day cutoff. Post-transplant samples fall back to the
  shared rule on `j.hsct`. If either date is missing the shared rule is used.

**QA.** `build_qa()` gains three tables: `invalid_timepoint_values` (anything
outside `timepoint_levels`), `missing_timepoint_samples` (rows where
`timepoint` is `NA`, with the sample day for context), and
`timepoint_by_study` (counts per study, ordered by phase — the sanity check on
whether a study's samples landed in plausible phases).

**Workbook edits still owed.**

- `Canonical_Schema`: insert `timepoint` as order 4 and renumber 4-18 to 5-19.
  `semantic_type` = ordinal/categorical; `canonical_format_or_values` = the six
  values in order; `key_rule` = derived from day relative to transplant, with
  the Liu / Fujimoto-`pre` / Vallet overrides noted.
- `Harmonization_Summary` and `Coverage`: add a `timepoint` row.
- `Value_Map`: add the day-bin table and the three study overrides.
- Per-study sheets, `harmonized_name` column: add `timepoint` to Artacho
  `Timepoint`, DAmico `Timepoint`, Fujimoto `Timepoint`, Ingham `timepoint`,
  Vallet `j.hsct` (plus note `sample.time` and `dat.cond` as inputs). Liu has
  no source column to annotate — record the fixed assignment in the sheet
  notes.
- Artacho `Timepoint_Class`: note explicitly that it is *not* used for
  `timepoint`, so the choice is not silently re-litigated later.

---

## 2026-08-17 — Time-to-event outcome blocks for skin, liver, overall aGVHD and cGVHD

**Decision.** Every time-to-event outcome now uses the same shape: an
`<outcome>` column coded 1/0, an `<outcome>_day_rel_transplant` column, and a
severity column where the source supports one. The outcome set is:

| outcome | severity column | meaning |
|---|---|---|
| `agvhd` | `agvhd_grade` | overall acute GVHD, composite Glucksberg/IBMTR grade 0-4 |
| `gut_gvhd` | `gut_gvhd_stage` | gut involvement |
| `skin_gvhd` | `skin_gvhd_stage` | skin involvement |
| `liver_gvhd` | `liver_gvhd_stage` | liver involvement |
| `cgvhd` | `cgvhd_stage` | chronic GVHD, 1 mild / 2 moderate / 3 severe |
| `death` | (none) | all-cause death |
| `relapse` | (none) | disease relapse |

Column order in `target_cols` groups them: overall aGVHD triple, then gut, skin,
liver, then cGVHD, then death and relapse. Harmonized output is 885 samples x 31
columns.

**Grade 0 codes as 0, not NA.** An organ stage of 0 is a confirmed negative, so
it becomes `0`. This preserves the denominators — Artacho alone has 91 confirmed
skin-negative and 156 liver-negative samples that would have been thrown away as
unknown.

**Event days are masked by their own event.** A day is retained only where that
outcome equals 1, so censoring and diagnosis times can never be mistaken for
event times. QA table `unmasked_event_days` enforces this across all seven
outcomes.

### Two families of source encoding

- **Grade-per-organ** (Artacho, DAmico): a separate 0-4 stage per organ.
  Involvement is stage > 0, and `_stage` holds a true organ stage.
- **Organ-list** (Fujimoto, Liu): one overall grade plus a list of involved
  organs. Involvement is membership in the list, and the overall grade and
  overall onset day are applied to every organ named.
- **Overall-only** (Ingham, Vallet): no organ breakdown at all. Organ columns
  stay NA; only the `agvhd` triple is populated.

Shared helpers: `organ_involved()`, `organ_patterns`, `parse_liu_agvhd_grade()`,
`harmonize_cgvhd_stage()`.

### Per-study rules

| study | agvhd | organ outcomes | cgvhd |
|---|---|---|---|
| Artacho | `GVHD_grade` > 0; grade = `GVHD_grade`; day NA | gut/skin/liver from their own 0-4 grades; all days NA (source records no onset date) | not recorded -> NA |
| DAmico | any organ grade > 0; grade NA (no composite in source); day = `gvhd_day` | gut/skin/liver from their own grades; each involved organ gets `gvhd_day` | not recorded -> NA |
| Fujimoto | `AGVHD`; grade = `AGVHD_Severity`; day = `AGVHD_TTE` | `AGVHD_Organ` split on Gut/Skin/Liver; involved organs inherit `AGVHD_Severity` and `AGVHD_TTE` | not recorded -> NA |
| Ingham | `agvhd`; grade = `agvhd_grade`; day = `agvhd_date` − `transplant_date` | none in source -> NA | `cgvhd` (constant 0 in this cohort); stage and day NA |
| Liu2017 | `agvhd`; grade parsed from `agvhd_severity`; day = `time_to_agvhd` | `agvhd_organ` split; gut and upper gut combined; involved organs inherit severity and onset day | `cgvhd_severity` present -> 1; stage 1-3; **day NA** |
| Vallet | `agvhd` == 1; grade = `grad.agvhd`; day = `dat.agvhd` − `dat.hsct` | none in source -> NA | `dat_cgvhd` present -> 1; stage from `cgvhd_grad`; day = `dat_cgvhd` − `dat.hsct` |

### Decisions taken along the way

- <a name="gvhd-stage-note"></a>**`_stage` mixes two scales (gvhd_stage_note).**
  Artacho, DAmico and Fujimoto put a genuine per-organ stage in the
  `_stage` columns (Fujimoto added 2026-12-07 from Supplementary Table 2
  max stages; AGVHD = 0 patients coded 0 as a documented negative). Liu
  has no organ stage, only an overall composite grade, so the Liu
  overall grade is copied into each involved organ's `_stage`.
  `gut_gvhd_stage` therefore contains organ stages for
  Artacho / DAmico / Fujimoto and overall grades for Liu only. **These
  are not the same quantity and should not be pooled without a
  study-level covariate.** The binary `gut_gvhd` column is unaffected
  and is safe to pool. See open questions — a `gvhd_stage_source` flag
  would make this filterable.
- **DAmico onset day is shared across organs.** `gvhd_day` is the day of first
  clinical aGVHD diagnosis in any organ. A patient with both gut and skin
  involvement therefore carries the same onset day on both. That is the
  source's resolution; it does not say which organ presented first.
- **Liu gut combines upper and lower GI.** "upper gut" counts as gut. Verified:
  the derived `gut_gvhd` reproduces the source `agvhd_gut` flag exactly (19
  positive, 38 negative, 22 donor NA), so this changes nothing versus the
  previous rule while also yielding skin and liver.
- **Liu ungraded aGVHD.** `agvhd_severity` values `yes` (n=8) and `suspected`
  (n=1) mean aGVHD occurred but was never assigned an IBMTR grade. These get
  `agvhd = 1` with `agvhd_grade = NA` rather than being forced onto the scale.
  `no` maps to grade 0.
- **Liu `time_to_cgvhd` is not used.** It equals `time_to_agvhd` in 78 of 79
  rows, and its missingness does not track `cgvhd_severity` at all: 19 rows with
  no cGVHD stage carry a time, while 4 rows staged Stage 2 carry none. It is a
  copy of the acute onset time, not a chronic one. Liu therefore contributes
  `cgvhd` and `cgvhd_stage` but `cgvhd_day_rel_transplant` is NA.
- **Liu blank `cgvhd_severity` is a confirmed negative.** All 57 recipients have
  either a stage (19) or a blank (38), so blank means no chronic GVHD rather
  than not recorded. Donors stay NA. SUPERSEDED 2026-12-07 — reframed as
  an *unverified* negative: the paper never describes cGVHD, and 3 blank
  recipients died before day 100 (follow-up 61 / 69 / 87 days). Values
  unchanged; see the 2026-12-07 entry.
- **Vallet competing-risk code 2 maps to 0.** `agvhd` is three-level: 0 = no
  aGVHD (n=21), 1 = aGVHD (n=72), 2 = died before developing aGVHD (n=25). The
  25 never developed aGVHD, so the binary outcome is 0 — but their follow-up
  was truncated by death and they are informatively censored. Fit a
  competing-risks model from the raw three-level code, not from this column.
- **Vallet: 3 patients have `agvhd` = 1 with no date and no grade.** They keep
  `agvhd = 1` with NA grade and NA day.
- **cGVHD severity aligns two different instruments.** Liu reports Shulman-style
  "Stage 1/2/3"; Vallet reports NIH consensus "mild/moderate/severe". Both are
  mapped onto 1/2/3 so `cgvhd_stage` is usable across studies. They share an
  ordinal structure but are not the same instrument — treat cross-study
  severity comparisons with the same caution as `gvhd_stage_note` above.
- **Ingham cGVHD is a real all-negative.** SUPERSEDED 2026-12-07 — the
  source flag is unreliable (Table S1 reports cGVHD in 5 of 30 subcohort
  patients and Fig. 6 says P24 developed cGVHD on day +187, both
  contradicting the source 0 for every patient). The entire cGVHD triple is
  now NA for every Ingham row; see the 2026-12-07 entry.

### Bug found and fixed

`transmute()` resolves bare names against the source data frame before the
calling environment. Three locals were being silently shadowed by raw columns of
the same name: DAmico's `gvhd_day`, and Ingham's `transplant_date` and
`agvhd_date`. The Ingham ones were a hard error (unparsed `dd-mm-yyyy` character
minus a Date); DAmico's worked only by luck, because readr happened to parse
`gvhd_day` as numeric, which bypassed the `as_num()` cleaning. All three are now
suffixed (`gvhd_day_num`, `transplant_date_parsed`, `agvhd_date_parsed`) with a
comment explaining why. **Watch for this whenever a local shares a name with a
source column.**

### New QA tables

- `unmasked_event_days` — an event day present without its event equal to 1.
- `organ_without_agvhd` — an organ outcome of 1 while overall `agvhd` is 0.
- `outcome_coverage` — per study and outcome: n, n_event, n_nonevent, n_missing.
  This is the table to read first when judging what a study can contribute.
- `invalid_binary_values` now loops over `binary_outcome_cols` instead of naming
  three columns, so new outcomes are validated automatically.

### Verification

`Merging/Harmonization/test_harmonize_gvhd_metadata.R` — 12 helper unit tests
plus 24 end-to-end assertions run against the six real `*_meta_qiime.tsv` files.
All pass. Run with `Rscript Merging/Harmonization/test_harmonize_gvhd_metadata.R`
from the repository root, or set `ODSI_ROOT`.

Observed event counts (n_event / n_nonevent / n_missing):

| study | agvhd | gut | skin | liver | cgvhd |
|---|---|---|---|---|---|
| Artacho (172) | 93/79/0 | 58/114/0 | 81/91/0 | 16/156/0 | 0/0/172 |
| DAmico (104) | 59/45/0 | 46/58/0 | 39/65/0 | 21/83/0 | 0/0/104 |
| Fujimoto (315) | 151/164/0 | 105/210/0 | 94/221/0 | 11/304/0 | 0/0/315 |
| Ingham (97) | 55/41/1 | 0/0/97 | 0/0/97 | 0/0/97 | 0/96/1 |
| Liu2017 (79) | 30/27/22 | 19/38/22 | 13/44/22 | 3/54/22 | 19/38/22 |
| Vallet (118) | 72/46/0 | 0/0/118 | 0/0/118 | 0/0/118 | 65/53/0 |

**Workbook edits still owed.**

- `Canonical_Schema`: insert the 12 new rows (`agvhd`, `agvhd_grade`,
  `agvhd_day_rel_transplant`, the skin and liver triples, the cGVHD triple) in
  the order above and renumber. Record the `gvhd_stage_note` caveat in
  `key_rule` for all four `_stage` columns.
- `Value_Map`: add the organ-list splitting rules, the Liu severity parse, the
  cGVHD 1-3 mapping for both vocabularies, and the Vallet competing-risk
  collapse.
- `Coverage` and `Harmonization_Summary`: add rows for the new outcomes; the
  event-count table above can be pasted in directly.
- Per-study sheets, `harmonized_name` column: Artacho `GVHD_grade`,
  `skin_gvhd_grade`, `liver_GVHD_grade`; DAmico `Skin_gvhd_grade`,
  `liver_gvhd_grade`, and extend `gvhd_day` to all four day columns; Fujimoto
  `AGVHD`, `AGVHD_Severity`, `AGVHD_TTE`, `AGVHD_Organ`; Ingham `agvhd`,
  `agvhd_grade`, `agvhd_date`, `cgvhd`; Liu `agvhd`, `agvhd_organ`,
  `agvhd_severity`, `cgvhd_severity`; Vallet `agvhd`, `grad.agvhd`,
  `dat.agvhd`, `dat_cgvhd`, `cgvhd_grad`.
- Liu `time_to_cgvhd`: mark explicitly as unused with the duplication evidence,
  so it is not picked up in a later pass.
- Liu `agvhd_gut`: mark as superseded by `agvhd_organ` (kept as a cross-check).

---

## 2026-08-18 — nutrition

**Decision.** One new column `nutrition` added after `disease`. Canonical vocabulary: `parenteral`, `enteral`, `mixed`, `oral`. Shared helper `harmonize_nutrition()` with `nutrition_levels` vector handles all source spellings including Vallet's French "parenterale".

**Why.** Nutritional support type is a covariate of interest for microbiome composition analysis in the transplant setting.

### Per-study rules

| Study | Source column | Construction |
|---|---|---|
| Artacho | `Parenteral.Nutrition` | SUPERSEDED 2026-12-07 — Yes -> parenteral, No -> oral (was enteral); PRE samples (Timepoint <= 0) NA. See 2026-12-07 entry. |
| DAmico | `Nutritional_Regimen` | SUPERSEDED 2026-12-07 — replaced by the Patient-prefix group rule (E -> enteral, P -> parenteral); PRE samples (HostID ~ PRE) NA. See 2026-12-07 entry. |
| Fujimoto | — | Not recorded; NA |
| Ingham | — | Not recorded; NA |
| Liu2017 | — | Not recorded; NA |
| Vallet | `nutrition` | "parenterale" -> parenteral; "enteral" -> enteral; "oral" -> oral; NA stays NA. SUPERSEDED 2026-12-07 for pre-transplant samples (j.hsct < 0 -> NA). See 2026-12-07 entry. |

### Decisions taken along the way

- **Artacho**: Column is `Parenteral.Nutrition` (mixed case, not `parenteral.nutrition`). Values are `Yes`/`No` with no NAs: Yes=30 patients (parenteral), No=75 patients. SUPERSEDED 2026-12-07 — "No" now maps to `oral`, not `enteral`; the 104 pre-transplant samples get NA. See the 2026-12-07 entry.
- **DAmico**: `Nutritional_Regimen` encodes time-windows per modality (e.g. `EN (+0/+12)`, `PN (+0/+16)`, `EN (+1/+10); PN (+10/+13)`). SUPERSEDED 2026-12-07 — the EN/PN-token rule is replaced by the Patient-prefix group assignment (Methods 2.1: E -> enteral, P -> parenteral), PRE samples get NA, and no study now emits `mixed`. The study is NOT randomised; any earlier RCT/randomisation/crossover wording is withdrawn. See the 2026-12-07 entry.
- **Vallet**: Source column is literally named `nutrition`, creating a transmute() shadowing risk. Pre-computed as `nutrition_vallet` before the transmute call. Values: enteral=8, oral=29, parenterale=11, NA=2 patients. The `oral` category appears here (and nowhere else across the six studies).
- **transmute() shadowing**: Artacho pre-computes `pn_flag` and `nutrition_artacho`; DAmico `reg` and `nutrition_damico`; Vallet `nutrition_vallet`. None of these names collide with source columns.

### Verification

Ran `Rscript Merging/Harmonization/test_harmonize_gvhd_metadata.R`. All 86 tests passed (14 new tests added for nutrition).

`noncanonical_nutrition_values` QA table is empty. Per-study nutrition distribution:

| Study | parenteral | enteral | mixed | oral | NA |
|---|---|---|---|---|---|
| Artacho | 46 samples | 126 samples | — | — | 0 |
| DAmico | 25 samples | 47 samples | 13 samples | — | 0 |
| Fujimoto | — | — | — | — | all 315 |
| Ingham | — | — | — | — | all 97 |
| Liu2017 | — | — | — | — | all 79 |
| Vallet | 28 samples | 19 samples | — | 68 samples | 3 |

**Workbook edits still owed.**
- `Canonical_Schema`: add row for `nutrition` (type: categorical, vocabulary: parenteral | enteral | mixed | oral).
- `Value_Map`: add mappings for each study (Artacho Yes/No, DAmico EN/PN tokens, Vallet parenterale).
- `Coverage`: add row for `nutrition` showing per-study availability.
- `Harmonization_Summary`: note that only four of six studies record nutrition type.

---

## 2026-08-18 — anc_engraftment and platelet_engraftment

**Decision.** Four new columns added immediately after the cGVHD block, before death:
- `anc_engraftment` (1/0): ANC ≥ 500/µL sustained
- `anc_engraftment_day_rel_transplant`: day relative to transplant
- `platelet_engraftment` (1/0): platelets ≥ 20,000/µL untransfused
- `platelet_engraftment_day_rel_transplant`: day relative to transplant

**Why.** These are the recovery landmarks the pre-engraftment and engraftment timepoint bins are named for. Having them as explicit outcomes lets us validate the timepoint bins against observed recovery data.

### Per-study rules

| Study | Source columns | Construction |
|---|---|---|
| Artacho | — | Not recorded; all four columns NA |
| DAmico | `PMN_day`, `PLT_over_20000_day` | Day present → event 1; day absent → event 0, NA day |
| Fujimoto | — | Not recorded; all four columns NA |
| Ingham | `Engraphment` (binary flag, no day) | `anc_engraftment` reflects the flag; day and platelet columns NA |
| Liu2017 | `anc_engrafment`, `days_to_anc_engrafment`, `platelet_engrafment`, `days_to_platelet_engrafment` | yes → 1 + day; no → 0 + NA day; donors NA |
| Vallet | — | Not recorded; all four columns NA |

### Decisions taken along the way

- **DAmico — no separate event flag**: The spec requires treating a present day as event=1 and an absent day as event=0. All 20 unique patients have `PMN_day`, so `anc_engraftment` is 1 for all DAmico patients. One patient (E10, `Outcome_at_100 = "a"`, alive at day +100) has `PLT_over_20000_day = NA`, so `platelet_engraftment = 0` for that patient. **Caveat logged here:** a missing PLT day in this study cannot be distinguished from a patient who failed to achieve platelet recovery — the source records no separate flag. E10 survived to day +100, so delayed engraftment after the observation window cannot be ruled out.
- **Liu — source spelling is single-t**: Column names are `anc_engrafment`, `platelet_engrafment`, `days_to_anc_engrafment`, `days_to_platelet_engrafment` (one 't'). Two patient recipients (QOHVF823, XI91FUC4) have event = "no" and NA days for both outcomes — confirmed clean by cross-tabulation.
- **Ingham — flag present, day absent**: Ingham's `Engraphment` column is a binary 0/1 flag (92 engrafted, 4 not, 1 NA across 97 samples). No day column exists, so `anc_engraftment_day_rel_transplant` stays NA (filled by `to_schema()`). Platelet engraftment columns also remain NA — no source data for them. Updated after initial implementation to reflect the flag rather than leaving `anc_engraftment` NA.
- **transmute() shadowing**: DAmico pre-computes `pmn_day_num` and `plt_day_num` (suffixed) to avoid the bare names `PMN_day` / `PLT_over_20000_day` resolving against the source data frame inside transmute(). Liu pre-computes `anc_eng_flag`, `plt_eng_flag`, `anc_eng_day`, `plt_eng_day` — none collide with source column names.

### Verification

Ran `Rscript Merging/Harmonization/test_harmonize_gvhd_metadata.R`. All 69 tests passed (12 new tests added for engraftment).

Cross-check from `invalid_binary_values` QA: no non-0/1 values in `anc_engraftment` or `platelet_engraftment`. Cross-check from `unmasked_event_days` QA: no day present when event ≠ 1.

**Workbook edits still owed.**
- `Canonical_Schema`: add rows for `anc_engraftment`, `anc_engraftment_day_rel_transplant`, `platelet_engraftment`, `platelet_engraftment_day_rel_transplant`.
- `Value_Map`: DAmico — note the inferred-flag caveat for both engraftment events.
- `Coverage`: add rows for all four new columns showing per-study availability.
- `Harmonization_Summary`: note that Ingham has a binary engraftment flag but no day, and that DAmico's platelet event is inferred from day presence.

---

## 2026-08-18 — end_observation_day_rel_transplant and end_observation_reason

**Decision.** Two new columns added after `relapse_day_rel_transplant`:
- `end_observation_reason`: one of `EOS`, `administrative`, `death`, `last observation`, `lost to follow up`.
- `end_observation_day_rel_transplant`: day relative to transplant of the last day outcomes could be observed. Serves as the censoring time for subjects who do not experience a given event. Not masked by a binary event column (unlike the other day columns) because every followed subject has an end-observation time.

**Why.** A competing-risks or survival analysis requires a common censoring horizon. This column supplies it directly rather than requiring downstream code to reconstruct it from outcome columns.

### Per-study rules

| Study | end_observation_day_rel_transplant | end_observation_reason | Source columns |
|---|---|---|---|
| Artacho | NA | NA | Not recorded |
| DAmico | 100 (constant) | SUPERSEDED 2026-12-07 — "death" for P6, "administrative" for the other 19 | No per-patient follow-up; entire study censored at day +100 (see 2026-12-07 entry) |
| Fujimoto | NA | NA | Not recorded |
| Ingham | `tte_death` if `death == 1`, else `censor` | `death` or `EOS` | `death`, `tte_death`, `censor` |
| Liu2017 | `time_to_death` if `deceased == 1` and non-NA, else `right_censor_time` | `death` or `EOS` | `deceased`, `time_to_death`, `right_censor_time` |
| Vallet | SUPERSEDED 2026-12-07 — now `min(lfu_day, death_day)`; `dat.endstudy` dropped from the pmin | `death`, `lost to follow up`, or `EOS` | `dat.lfu`, `dat.death`, `dat.hsct` (see 2026-12-07 entry) |

### Decisions taken along the way

- **Ingham `censor`**: Values range 1561–2286 days (4–6 years post-transplant), confirming they are end-of-study administrative censoring dates, not death times. Six dead patients have `tte_death` values of 9–784 days with `censor` values all above 1500 days. One patient has both `death = NA` and `censor = NA`; both new columns are NA for that patient. Suffixed local `censor_day_num` to avoid transmute() shadowing the raw `censor` column.
- **Liu `right_censor_time` vs `time_to_death`**: For 16 of 18 deceased patients these are equal. Patient NYYC95BI has `time_to_death = 345` and `right_censor_time = 365` (diff = +20 days). A `right_censor_time` later than the death day is logically impossible for an end-of-observation column; used `time_to_death = 345` (confirmed by Sophie). Patient CCHWVERY has `deceased = 1` but `time_to_death = NA`; `right_censor_time = 100` used, reason = `death`. SUPERSEDED 2026-12-07 for the death-day column only — CCHWVERY now also gets `death_day_rel_transplant = 100` as an upper bound (assumption; same rule as DAmico P6). End-observation is unchanged. See the 2026-12-07 entry.
- **Vallet `dat.endstudy`**: SUPERSEDED 2026-12-07. 18 patients carry a `dat.endstudy`; for all 17 deaths it equals `dat.death` (and `dat.lfu`), so dropping it never changes a death row. The one alive patient with `dat.endstudy` (002-2107-P-G = PG216) now censors at `dat.lfu` (day 731, reason `EOS`), not at `dat.endstudy` (day 723). `dat.endstudy` is no longer used. See the 2026-12-07 entry.
- **Vallet death day**: Pre-computed `death_day_vallet` outside `transmute()` to feed `pmin()` for `end_obs_day_vallet`. This duplicates the formula already used for `death_day_rel_transplant` inside `transmute()`, but avoids transmute() shadowing.
- **`lost to follow up` never fires in Vallet data**: Confirmed by cross-tabulation (0 patients with `dat.lfu < dat.death` after the 2026-12-07 `dat.endstudy` drop). The vocabulary entry is retained in `end_obs_reason_levels` for schema stability.

### Verification

Ran `Rscript Merging/Harmonization/test_harmonize_gvhd_metadata.R`. All 46 tests passed.

End-observation coverage:
| Study | n_samples | n_day_present | n_day_missing | reasons |
|---|---|---|---|---|
| Artacho | 172 | 0 | 172 | — |
| DAmico | 104 | 104 | 0 | administrative |
| Fujimoto | 315 | 0 | 315 | — |
| Ingham | 97 | 96 | 1 | death, EOS |
| Liu2017 | 79 | 57 | 22 | death, EOS |
| Vallet | 118 | 118 | 0 | death, EOS |

Liu2017's 22 missing days are the donor rows (NA by design).
Ingham's 1 missing day is the patient with `death = NA` and `censor = NA`.

**Workbook edits still owed.**
- `Canonical_Schema`: add rows for `end_observation_reason` (type: categorical, vocabulary: EOS | administrative | death | last observation | lost to follow up) and `end_observation_day_rel_transplant` (type: numeric, units: days relative to transplant day 0).
- `Value_Map`: add mappings for `end_observation_reason` values per study.
- `Coverage`: add rows for `end_observation_day_rel_transplant` and `end_observation_reason` showing per-study availability.
- `Harmonization_Summary`: note that Artacho and Fujimoto do not record follow-up time; DAmico is administratively censored at day +100.

---

## 2026-08-18 — transplant_type

**Decision.** Categorical covariate recording the stem cell source used for transplant. Canonical vocabulary: `none` (donor-only rows in Liu), `bone marrow`, `umbilical cord blood`, `peripheral blood stem cells`, `bone marrow and umbilical cord blood`. Coded via `harmonize_transplant_type()`. Placed in `target_cols` after `nutrition`.

**Why.** Stem cell source is a core transplant characteristic and a known predictor of engraftment speed, GVHD risk profile, and immune reconstitution kinetics. Required for any model that conditions on transplant characteristics.

### Per-study rules

| Study | Rule | Source columns |
|---|---|---|
| Artacho2024 | Numeric code: 1 = bone marrow, 2 = umbilical cord blood, 3 = peripheral blood stem cells | `Transplant.source` |
| DAmico2019 | Free-text uppercased: BM = bone marrow, PBSC = peripheral blood stem cells | `Stem_cell_source` |
| Fujimoto2024 | Free-text uppercased: BM = bone marrow, PB = peripheral blood stem cells, CB = umbilical cord blood | `Graft_Type` |
| Ingham2019 | Free-text uppercased: BM = bone marrow, PBSC = peripheral blood stem cells, UC = umbilical cord blood, BM_UC = bone marrow and umbilical cord blood; local suffixed `tt_ingham` to avoid transmute() shadowing the raw `transplant_type` column | `transplant_type` |
| Liu2017 | Donor-only rows (where `donor == TRUE`) mapped to `none`; `pbsc` = peripheral blood stem cells, `marrow` = bone marrow, `cord+cord` = umbilical cord blood | `donor_source`, `donor` |
| Vallet2023 | Free-text lowercased: `pbc` = peripheral blood stem cells, `cord blood` = umbilical cord blood, `bone marrow` = bone marrow | `csh_type` |

### Decisions taken along the way

- **Ingham transmute() shadowing**: Ingham's source metadata has a column literally named `transplant_type`. The pre-computation local was suffixed to `tt_ingham` (for the uppercased/cleaned intermediate) and `transplant_type_ingham` (for the harmonized result) to avoid the raw source column silently shadowing the local inside `transmute()`.
- **Liu donor rows**: Liu includes 22 bone marrow donor samples alongside 57 recipient samples. Donor rows have no transplant of their own; mapped to `none` via the `donor` flag rather than leaving them NA, which would be ambiguous (NA means "not recorded" elsewhere). The `none` level exists solely for this case.
- **Vallet `csh_type` = "PBC"**: The abbreviation expands to peripheral blood cells (stem cells implied by context). Cross-tabulation shows all 118 Vallet patients have non-NA `csh_type`; no unrecognized values remain after mapping.
- **Source value cross-tabulation** (pre-implementation):
  - Artacho: codes 1/2/3 only, no NAs, 172 rows — clean.
  - DAmico: BM (n=61), PBSC (n=43) — clean.
  - Fujimoto: BM (n=106), PB (n=141), CB (n=68) — clean.
  - Ingham: BM (n=56), PBSC (n=28), UC (n=9), BM_UC (n=3), NA (n=1) — the NA row is the blank extraction control ERR2666947 (see 2026-12-07 entry; `sample_source = "control"`).
  - Liu: pbsc (n=38), marrow (n=14), cord+cord (n=3), plus 22 donor rows → `none`.
  - Vallet: PBC (n=115), cord blood (n=2), bone marrow (n=1) — clean.

### Verification

Ran `Rscript Merging/Harmonization/test_harmonize_gvhd_metadata.R`. All 111 tests passed (25 new transplant_type checks added).

QA `noncanonical_transplant_type_values` is empty. All non-NA `transplant_type` values are members of `transplant_type_levels`.

**Workbook edits still owed.**
- `Canonical_Schema`: add row for `transplant_type` (type: categorical, vocabulary: none | bone marrow | umbilical cord blood | peripheral blood stem cells | bone marrow and umbilical cord blood).
- `Value_Map`: add per-study mappings for `transplant_type` (source column → canonical value).
- `Coverage`: add row for `transplant_type` showing per-study availability (Ingham has 1 NA; Liu donor rows have `none`).
- `Harmonization_Summary`: note that `none` is exclusive to Liu donor rows and should be excluded from any clinical modelling that restricts to recipients.

---

## Open questions

- Should `chpc/lib/extract_read_counts.py` emit the bare study surname instead
  of `StudyYYYY`, so the `study_key()` normalization in `Read_Attrition.qmd`
  becomes unnecessary? (Raised 2026-08-19 with the Liu label change.)
- Should `timepoint` be exported as an ordered factor in any downstream R
  object, or is the character column plus `timepoint_levels` enough?
- Liu donor rows currently get `pre-conditioning` like the recipients. If donor
  rows should be excluded from phase-based analyses, that is a filtering
  decision downstream rather than a change to the label.
- **`gvhd_stage_source` flag.** The `_stage` columns currently mix per-organ
  stages with overall composite grades (see `gvhd_stage_note`). A companion
  column recording which one a row holds would make this filterable instead of
  relying on the analyst remembering which studies are which. Worth adding
  before any modelling that uses stage as a covariate.
- **Severity when the outcome is 0 is inconsistent across studies.** Artacho,
  Ingham and Liu record an explicit grade 0 for aGVHD-negative patients;
  Fujimoto, DAmico and Vallet leave it NA. Nothing was manufactured — each study
  keeps what its source says. If a shared convention is wanted, the natural one
  is "outcome 0 implies grade 0", since Glucksberg grade 0 is by definition no
  aGVHD. Decide before computing any mean-severity summary, because the
  denominators differ today.
- DAmico has no overall aGVHD grade, so `agvhd_grade` is NA for the whole study
  even though 59 samples have `agvhd` = 1. Deriving it from the organ stages
  would require applying the Glucksberg composite table; not attempted.
- **Disease groupings (2026-12-04).** `disease` is ungrouped by design; the
  analysis grouping (and the judgement calls listed in the 2026-12-04 disease
  entry) is to be decided later with clinical input.

---

## 2026-08-18 — gvhd_prophylaxis and gvhd_prophylaxis_cni

**Decision.** Two new categorical covariate columns placed immediately after `sample_day_rel_transplant` and before the agvhd block:

- `gvhd_prophylaxis`: partner-agent category. Vocabulary: `cni-mtx` | `cni-mmf` | `cni-steroid` | `cni-alone` | `other`.
- `gvhd_prophylaxis_cni`: calcineurin inhibitor backbone identity. Vocabulary: `cyclosporine` | `tacrolimus`. NA where the backbone is unspecified (Vallet "Other"; rows with no recorded prophylaxis).

**Why.** The prophylaxis regimen is a pre-transplant treatment variable with a direct biological rationale for gut microbiome effects: methotrexate causes mucositis and gut epithelial damage; mycophenolate is enterohepatically recycled. Separating partner agent (the primary microbiome axis) from backbone identity (a weaker direct effect) preserves both for modelling while keeping the variable compact.

### Per-study rules

| Study | Rule | Source columns |
|---|---|---|
| Artacho2024 | Not recorded (no prophylaxis column in source) → NA for both | — |
| DAmico2019 | Not recorded → NA for both. `Conditioning_regimen` (EDX/cyclophosphamide etc.) is the preparative regimen, not prophylaxis — not mapped | — |
| Fujimoto2024 | Not recorded → NA for both. `AGVHD_Treatment` (mPSL, ATG, MSC) is rescue therapy after aGVHD diagnosis, not prophylaxis — not mapped | — |
| Ingham2019 | `gvhd_prophylaxis` (3 levels): "Cyclosporine A + Methotrexate" → cni-mtx; "Cyclosporine + Corticosteroids" → cni-steroid; "Cyclosporine A" → cni-alone. CNI = cyclosporine for all three | `gvhd_prophylaxis` |
| Liu2017 | One-hot collapse of `cyclosporine`/`tacrolimus` → `gvhd_prophylaxis_cni`; `methotrexate`/`mmf` → `gvhd_prophylaxis` (sirolimus constant "no"). Donor rows → NA | `cyclosporine`, `tacrolimus`, `methotrexate`, `mmf`, `sirolimus` |
| Vallet2023 | `gvhd_proph_type`: "ciclosporin-MTX" → cni-mtx / cyclosporine; "cyclosporin-MMF" → cni-mmf / cyclosporine; "Other" → other / NA | `gvhd_proph_type` |

### Decisions taken along the way

- **Liu label swap (resolved — use patient-level data).** The data dictionary note on Liu's `cyclosporine` column cites Table 1 from the paper as tacrolimus/MTX N=21 and tacrolimus/MMF N=13. The one-hot columns give tacrolimus/MTX N=13 and tacrolimus/MMF N=21 — the same multiset {2, 21, 21, 13} but with the two tacrolimus sub-labels transposed. Patient-level encoded data takes precedence over a published summary table: the one-hot columns were derived from the source file and their totals (cyclosporine=23, tacrolimus=34) are internally consistent. The Table 1 counts appear to be a transposition error. Mapping used: tacrolimus/MTX=13, tacrolimus/MMF=21.

- **Ingham ATG — held back.** `X197ATGmm` (n=72 samples with ATG) is described in the data dictionary as "Anti-thymocyte globulin treatment as part of the conditioning (or not)." Including it in `gvhd_prophylaxis` would make the variable mean something different for Ingham than for the other two contributing studies (Liu and Vallet record only the calcineurin inhibitor + partner regimen). ATG belongs in a future conditioning variable alongside the other Ingham conditioning fields. `Was.graft.manipulated.for.GVHD.prophylaxis` is constant 0 and excluded on the same grounds.

- **Ingham "Cyclosporine A" alone → `cni-alone`.** The EBMT registry code 1 is a distinct category ("Cyclosporine A") that explicitly distinguishes monotherapy from combination. Coded as `cni-alone` on the basis that the registry does distinguish these by code, not because we can independently verify from the source that no partner was used. Eight samples (n≈4 patients). Documented here so the decision can be revisited.

- **Vallet ciclosporin/cyclosporin spelling.** The source uses "ciclosporin-MTX" in one value and "cyclosporin-MMF" in the other. Both are matched by exact lower-cased string comparison (no regex needed) and mapped to `cyclosporine` in `gvhd_prophylaxis_cni`.

- **Coverage: 3 of 6 studies, 271 of 885 samples.** Artacho, DAmico, and Fujimoto do not record GVHD prophylaxis. The NAs in those three studies are a logged decision, not an oversight.

- **DAmico: Conditioning_regimen explicitly excluded.** Values (EDX = cyclophosphamide, BU, TT, FLUDARA, L-PAM, TREO) are all preparative conditioning drugs — the cyclophosphamide is conditioning cyclophosphamide, not post-transplant cyclophosphamide prophylaxis.

- **Fujimoto: AGVHD_Treatment explicitly excluded.** Values (mPSL, ATG, MSC) are rescue therapy given after aGVHD was diagnosed, not prophylaxis started at transplant.

- **transmute() shadowing: Ingham.** Ingham's source metadata has a column literally named `gvhd_prophylaxis`. Pre-computed as `src_proph_ingham` (cleaned source) and `proph_val_ingham` / `proph_cni_val_ingham` (harmonized values) before the transmute call.

- **transmute() shadowing: Liu.** The five one-hot columns (`cyclosporine`, `tacrolimus`, `methotrexate`, `mmf`, `sirolimus`) all exist as source column names. All intermediate logicals (`cyc_yes`, `tac_yes`, `mtx_yes`, `mmf_yes`) and derived columns (`liu_prophylaxis`, `liu_prophylaxis_cni`) are computed before the transmute call with names that do not collide with any source column.

### Verification

Ran `Rscript Merging/Harmonization/test_harmonize_gvhd_metadata.R`. All 105 tests passed (19 new tests added: 4 unit, 15 end-to-end).

Coverage:

| Study | n_samples | n_prophylaxis_present | n_prophylaxis_missing | n_cni_present | n_cni_missing |
|---|---|---|---|---|---|
| Artacho | 172 | 0 | 172 | 0 | 172 |
| DAmico | 104 | 0 | 104 | 0 | 104 |
| Fujimoto | 315 | 0 | 315 | 0 | 315 |
| Ingham | 97 | 96 | 1 | 96 | 1 |
| Liu2017 | 79 | 57 | 22 | 57 | 22 |
| Vallet | 118 | 118 | 0 | 112 | 6 |

Ingham's 1 NA row is the single sample with no clinical metadata. Liu's 22 NAs are the donor rows. Vallet's 6 NA CNI rows are the "Other" regimen patients (n=6 samples) where backbone identity is unspecified.

`noncanonical_gvhd_prophylaxis_values` and `noncanonical_gvhd_prophylaxis_cni_values` QA tables are both empty. `person_conflicts` QA table remains empty (prophylaxis is constant within person as expected).

**Workbook edits still owed.**
- `Canonical_Schema`: add rows for `gvhd_prophylaxis` (type: categorical, vocabulary: cni-mtx | cni-mmf | cni-steroid | cni-alone | other) and `gvhd_prophylaxis_cni` (type: categorical, vocabulary: cyclosporine | tacrolimus).
- `Value_Map`: add per-study mappings for both columns.
- `Coverage`: add rows for both columns showing per-study availability.
- `Harmonization_Summary`: note 3-of-6 coverage; note that Ingham's cni-alone is an EBMT registry code and that Liu's Table 1 counts differ from the patient-level data (Table 1 appears to have a transposition error for the tacrolimus sub-groups).
- Per-study sheets (`Ingham`, `Liu`, `Vallet`): update `harmonized_name` and `harmonized_values` for the relevant source columns.

---

## 2026-08-18 — Conditioning variables

**Decision.** Four new columns added, placed immediately after `sample_day_rel_transplant` and before the prophylaxis block:

- `conditioning_intensity` — categorical: `MAC` | `RIC` | `NMA`
- `conditioning_regimen` — canonical drug token string, alphabetically sorted and joined by `/`. Token vocabulary: `bu` (busulfan), `cy` (cyclophosphamide), `flu` (fludarabine), `mel` (melphalan), `thio` (thiotepa), `treo` (treosulfan), `vp16` (etoposide). TBI and serotherapy agents are not tokens — they are captured in the binary columns below.
- `conditioning_tbi` — binary `1`/`0`/`NA`, added to `binary_outcome_cols`
- `conditioning_serotherapy` — binary `1`/`0`/`NA` (ATG; "anti-CD10 antibody" rationale SUPERSEDED 2026-12-07, Ingham X10Ab is unidentified and dropped), added to `binary_outcome_cols`

**Why.** Conditioning intensity is an established predictor of GVHD and engraftment and a required covariate in competing-risks analyses. TBI and serotherapy are independent predictors with separate biological mechanisms; separating them from the drug-token regimen string prevents confounding during modelling.

### Per-study rules

| Study | Rule | Source columns |
|---|---|---|
| Artacho2024 | SUPERSEDED 2026-12-07 — `Myelosuppression` is now mapped to `conditioning_intensity` (0 -> MAC, 60 patients / 98 samples; 1 -> RIC, 45 / 74) per Table S1 footnote (e) and Methods (Bacigalupo 2009). `conditioning_regimen`, `conditioning_tbi`, `conditioning_serotherapy` remain NA (not recorded). See 2026-12-07 entry. | `Myelosuppression` |
| DAmico2019 | `conditioning_intensity` = MAC for all 104 samples (rationale SUPERSEDED 2026-12-07 — the paper does not label the regimens "myeloablative"; MAC is inferred from the drug combinations, with the PN group matched to the EN group on conditioning regimen. P7's Cy/Flu/TBI without dose is the weakest case). `conditioning_regimen` from free-text `Conditioning_regimen`: strip/tokenise 6 distinct values. TBI extracted to `conditioning_tbi`. `conditioning_serotherapy` NA — no ATG in source. See 2026-12-07 entry. | `Conditioning_regimen` |
| Fujimoto2024 | `conditioning_intensity` direct 3-level mapping from `Conditioning_Intensity` (MAC/RIC/NMA). `conditioning_tbi` from `Conditioning_TBI` (yes/no). `conditioning_regimen` and `conditioning_serotherapy` not recorded → NA. | `Conditioning_Intensity`, `Conditioning_TBI` |
| Ingham2019 | `conditioning_intensity` = MAC for all 96 documented patients (`Myeloabl` non-NA). `conditioning_regimen` assembled from drug-presence flags (binary or dose columns). `conditioning_tbi` from `TBI` column; 7 patients (28 samples) with TBI=NA but Irrad=0 recovered to TBI=0. `conditioning_serotherapy` from `X197ATGmm` only (SUPERSEDED 2026-12-07; was `X197ATGmm` OR `X10Ab`). 23 patients (72 samples); P17 and P22 (6 samples) flip from 1 to 0. The 1 row with `Myeloabl` NA is the blank extraction control ERR2666947 (sample_source = "control"); stays NA across all conditioning columns. | `Myeloabl`, `X233Bu`, `X270Cyclo`, `X284.2Fludarab`, `Total.dose.melphalan..mg.`, `Total.dose.VP16..mg.`, `Total.dose.thiotepa..mg.`, `TBI`, `Irrad`, `X197ATGmm` |
| Liu2017 | `conditioning_intensity`: High → MAC, Intermediate → RIC, Low → NMA. `conditioning_regimen` from `chemotherapy_regimen`: strip parenthetical dose annotations, split on `/`, remove TBI and ATG tokens, map to canonical names, sort. `conditioning_tbi` and `conditioning_serotherapy` extracted from the same parsed regimen string. Donors NA on all four columns. | `conditioning_intensity`, `chemotherapy_regimen` |
| Vallet2023 | `conditioning_intensity` from `conditioning`: myeloablative -> MAC. SUPERSEDED 2026-12-07 — non myeloablative now -> RIC (assumption; was NMA), because the source and the parent ALLOZITHRO trial split only MAC vs non-MAC with no defined RIC category. `conditioning_regimen`, `conditioning_tbi`, `conditioning_serotherapy` all NA — not recorded in source. See 2026-12-07 entry. | `conditioning` |

### Decisions taken along the way

- **DAmico all MAC**: SUPERSEDED 2026-12-07. The paper never labels the regimens "myeloablative"; the earlier "data dictionary explicitly labels Conditioning_regimen as myeloablative" rationale was false. MAC is now an inference from the drug combinations and from the PN-matched-to-EN design. See the 2026-12-07 entry and the open question about P7. The `ingham_mac_tbi_dose_check` QA table (noting P23, P25, P27 at sub-MAC TBI doses) is unaffected and still runs.
- **Liu Low → NMA**: The paper's Table 1 labels this group "RIC (low)" parenthetically, but the regimens (Flu/TBI and Cy/ATG) are physiologically non-myeloablative. We map Low → NMA, overriding the parenthetical label.
- **Liu donor rows**: donors are NA for all four conditioning columns because `conditioning_intensity`, `chemotherapy_regimen`, and all derived columns are patient-specific. `if_else(donor, NA, ...)` is used for TBI and serotherapy to avoid `!donor & str_detect(...)` returning `"0"` instead of NA for donor rows.
- **Artacho Myelosuppression**: SUPERSEDED 2026-12-07. See 2026-12-07 entry — the column is now mapped to `conditioning_intensity` (0 -> MAC, 1 -> RIC) per Table S1 footnote (e) and the Methods conditioning intensity definition (Bacigalupo 2009). The earlier reading as a transplant-course toxicity is wrong.
- **GOTCHA: transmute() shadowing in Liu and Vallet**: `conditioning_intensity` and `chemotherapy_regimen` are source column names in Liu; `conditioning` is a source column name in Vallet. Locals are suffixed (`intensity_liu`, `chem_raw_liu`, `src_cond_vallet`) to prevent silent shadowing.
- **Ingham TBI recovery**: 7 patients (28 samples) have `TBI` = NA but `Irrad` = 0. `Irrad` = 0 means no radiation of any kind was administered, so TBI must be 0. Recovered with `case_when(!is.na(irrad_ingham) & irrad_ingham == 0L ~ 0L)`. The blank extraction control ERR2666947 (see 2026-12-07 entry) remains NA.
- **Ingham bu flag**: `X233Bu` = 1 or 2 (both indicate busulfan administration, 2 likely high-dose variant), so the flag is `df[["X233Bu"]] %in% c(1, 2)`.
- **build_qa() signature extension**: `build_qa` now accepts `raw = list()` to pass the Ingham source data frame for the dose cross-check. Called as `build_qa(metadata, raw = list(ingham = ingham_raw))` in `harmonize_all()`.

### Verification

Ran `Rscript Merging/Harmonization/test_harmonize_gvhd_metadata.R`. All tests passed (0 failures). 56 new tests added: 5 unit, 51 end-to-end.

Coverage:

| Study | n_samples | n_intensity | n_regimen | n_tbi | n_serotherapy |
|---|---|---|---|---|---|
| Artacho | 172 | 0 | 0 | 0 | 0 |
| DAmico | 104 | 104 | 104 | 104 | 0 |
| Fujimoto | 315 | 315 | 0 | 315 | 0 |
| Ingham | 97 | 96 | 96 | 96 | 96 |
| Liu2017 | 79 | 57 | 57 | 57 | 57 |
| Vallet | 118 | 118 | 0 | 0 | 0 |

Notes: DAmico's serotherapy=0 reflects no ATG in source. Fujimoto has no regimen data but full TBI coverage. Liu's 22 NAs are donor rows. Vallet has only intensity from the `conditioning` column.

Distinct regimen strings confirmed clean (no `tbi` or `atg` tokens) via `conditioning_regimen_forbidden_tokens` QA table (empty).

**Workbook edits still owed.**
- `Canonical_Schema`: add rows for `conditioning_intensity` (type: categorical, vocabulary: MAC | RIC | NMA), `conditioning_regimen` (type: string, format: alphabetically sorted `/`-joined token string), `conditioning_tbi` (type: binary), `conditioning_serotherapy` (type: binary).
- `Value_Map`: add per-study mappings for `conditioning_intensity` (all 6 studies), `conditioning_regimen` (DAmico, Ingham, Liu), `conditioning_tbi` (DAmico, Fujimoto, Ingham, Liu), `conditioning_serotherapy` (Ingham, Liu).
- `Coverage`: add rows for all four new columns.
- `Harmonization_Summary`: note coverage pattern. SUPERSEDED 2026-12-07 — do not note "Artacho exclusion of Myelosuppression"; see 2026-12-07 entry.
- Per-study sheets: update `harmonized_name` and `harmonized_values` for relevant source columns in DAmico, Fujimoto, Ingham, Liu, Vallet.

---

## 2026-08-18 — Secondary post-transplant outcomes

**Decision.** Four binary event flags added at the end of `target_cols`, after `end_observation_day_rel_transplant`, all added to `binary_outcome_cols`:

- `myelosuppression` — myelosuppression during the transplant course (SUPERSEDED 2026-12-07: the only source, Artacho `Myelosuppression`, is now mapped to `conditioning_intensity` instead, and the `myelosuppression` column has been dropped from the schema)
- `mucositis` — mucositis (oral/GI) during the transplant course
- `bloodstream_infection` — documented bacteraemia or fungaemia post-transplant
- `bronchiolitis_obliterans` — bronchiolitis obliterans syndrome

No time-to-event columns and no severity columns for any of these. Where a source records a grade, it is collapsed to presence/absence.

**Why.** These are secondary clinical outcomes that supplement the primary GVHD, death and relapse endpoints. They appear at the end of the schema to reflect their secondary status and because coverage is mostly single-study.

### Per-study rules

| Study | Variable | Rule | Source columns |
|---|---|---|---|
| Artacho | myelosuppression | SUPERSEDED 2026-12-07 — `Myelosuppression` is now `conditioning_intensity` (0 -> MAC, 1 -> RIC); the `myelosuppression` column no longer exists | `Myelosuppression` |
| Artacho | mucositis | Yes→1, No→0, no NAs | `Mucositis` |
| Artacho | bloodstream_infection, bronchiolitis_obliterans | NA | — |
| DAmico | mucositis | I/II/III→1; `/`→0; NA→0 (ungraded = mucositis-free per source) | `Mucositis_grade` |
| DAmico | bloodstream_infection | non-NA→1, NA→0 (NA confirmed = no BSI per manuscript) | `BSI` |
| DAmico | myelosuppression, bronchiolitis_obliterans | NA | — |
| Fujimoto | all four | NA | — |
| Ingham | all four | NA | — |
| Liu2017 | bloodstream_infection | literal crosswalk over `infection_duringafter_transplant` only (SUPERSEDED 2026-12-07; `infection_details` is pre-baseline history and no longer feeds BSI — 9 of 57 recipients, not 14; see 2026-12-07 entry). | `infection_duringafter_transplant` |
| Liu2017 | myelosuppression, mucositis, bronchiolitis_obliterans | NA | — |
| Vallet | bronchiolitis_obliterans | "yes"→1, NA→0 (dictionary explicit: missing = no BOS) | `bos` |
| Vallet | myelosuppression, mucositis, bloodstream_infection | NA | — |

### Decisions taken along the way

- **Artacho Myelosuppression correctly excluded from conditioning**: SUPERSEDED 2026-12-07. The reading was wrong; the column IS conditioning intensity (Table S1 footnote (e), Methods). See 2026-12-07 entry — `Myelosuppression` is now mapped to `conditioning_intensity`, and the `myelosuppression` column has been removed from the schema.
- **DAmico mucositis "/" → 0**: the source uses "/" (5 patients) to indicate the patient was not graded rather than absent. Per spec, ungraded = mucositis-free in this source. NA (5 patients, separately) also → 0. Total 94 yes / 10 no.
- **DAmico BSI NA → 0**: the manuscript explicitly states all BSI events were in the PN group; the EN group had zero BSI. NA therefore genuinely means no event, not missing data. Total 39 yes / 65 no.
- **Vallet BOS NA → 0**: the data dictionary entry for `bos` states that missing means no BOS. Manuscript Table 1 confirms exactly 2 cases (both confirmed by the 2 "yes" values). Total 2 yes / 116 no.
- **Mucositis pooling caveat**: Artacho records a bare Yes/No with no stated threshold or grading system; DAmico uses an unnamed I/II/III scale. Both the timing window and the severity threshold are documented as UNCERTAIN in the data dictionary for both sources. Pooling the two columns for analysis compares two undefined thresholds. This caveat must be stated when mucositis is used as a pooled outcome.
- **Liu BSI**: SUPERSEDED 2026-12-07 — only `infection_duringafter_transplant` is used (the post-transplant column). `infection_details` is pre-baseline history (filled for exactly the 29 recipients with `infection_prior_to_transplant = yes`), so it is no longer mapped. 9 of 57 recipients are BSI = 1 (was 14). The 5 flipped recipients (8582NVSS, 9D0DVCHL, BINEWAGB, FPEBR7P4, TNSJJS0H) are logged in the 2026-12-07 entry. The "CNS = central nervous system" rationale (`CMV, CNS, rhinovirus`; `pneumonia, oral candida, CNS, rhinovirus`) was wrong — CNS here is coagulase-negative staphylococci; the call stays 0 because no bloodstream site is named.
- **Ingham tx_death not harmonized**: `tx_death` (treatment-related death) was deliberately not added as a `treatment_related_death` column per spec.

### Liu BSI classification (uncertain calls)

| String | Column | Call | Reasoning |
|---|---|---|---|
| `bipolaris mold, neutropenic fever` | col1 | 0 | Mold without bloodstream context |
| `C difficile, sepsis, Strep pneumonia, VRE UTI` | col1 | **1** | "sepsis" in HCT implies bacteremia; matches sanity-check regex |
| `CMV viremia, peritonitis, septic shock` | col1 | **1** | "septic shock"; matches sanity-check regex |
| `CMV viremia, rhinovirus, influenza, candida glabrata` | col1 | 0 | Candida species without bloodstream site |
| `CMV, CNS, rhinovirus` | col1 | 0 | CNS = coagulase-negative staphylococci (2026-12-07); kept 0 because no bloodstream site is named |
| `knee 9/2013` | col1 | 0 | Septic joint implied; no bacteremia named |
| `oral candida, VRE` | col1 | 0 | VRE without bloodstream site |
| `pneumonia, oral candida, CNS, rhinovirus` | col1 | 0 | CNS = CoNS (2026-12-07); kept 0 because no bloodstream site is named |
| `VRE, C difficile, CMV viremia, BK virus, adenovirus` | col1 | 0 | VRE without bloodstream site |
| `hepatosplenic candidiasis` | col2 | — | SUPERSEDED 2026-12-07 — col2 (`infection_details`) no longer feeds BSI |
| `neutropenic fever, Abiotopia/strep viridans` | col2 | — | SUPERSEDED 2026-12-07 |
| `port infection` | col2 | — | SUPERSEDED 2026-12-07 |
| `propionibacterium acnes` | col2 | — | SUPERSEDED 2026-12-07 |

### Verification

Ran `Rscript Merging/Harmonization/test_harmonize_gvhd_metadata.R`. All tests passed (0 failures). 34 new tests added: 2 unit, 32 end-to-end.

Coverage:

| Study | n_samples | n_myelosuppression | n_mucositis | n_bloodstream_infection | n_bronchiolitis_obliterans |
|---|---|---|---|---|---|
| Artacho | 172 | 172 | 172 | 0 | 0 |
| DAmico | 104 | 0 | 104 | 104 | 0 |
| Fujimoto | 315 | 0 | 0 | 0 | 0 |
| Ingham | 97 | 0 | 0 | 0 | 0 |
| Liu2017 | 79 | 0 | 0 | 57 | 0 |
| Vallet | 118 | 0 | 0 | 0 | 118 |

Event counts: Artacho myelosuppression 74/172; Artacho mucositis 15/172; DAmico mucositis 94/104; DAmico BSI 39/104; Liu BSI 14/57; Vallet BOS 2/118.

`liu_bsi_unrecognized` QA table is empty (all 72 distinct source strings present in lookup). `invalid_binary_values` QA table remains empty.

**Workbook edits still owed.**
- `Canonical_Schema`: add rows for `myelosuppression`, `mucositis`, `bloodstream_infection`, `bronchiolitis_obliterans` (all type: binary).
- `Value_Map`: add per-study mappings for each column.
- `Coverage`: add rows for all four columns.
- `Harmonization_Summary`: note coverage pattern; note mucositis pooling caveat; note Liu BSI derivation method and uncertain calls.
- Per-study sheets (`Artacho`, `DAmico`, `Liu`, `Vallet`): update `harmonized_name` and `harmonized_values` for the relevant source columns.

---

## 2026-08-19 — Study label for Liu drops the year suffix

**Decision.** `study_labels[["liu"]]` changes from `"Liu2017"` to `"Liu"`. Every
cohort now labels as the capitalized author surname with no year: Artacho,
DAmico, Fujimoto, Ingham, Liu, Vallet (plus Jarosch, added in
`Merging_Metadata.qmd`, which was already bare).

**Why.** Liu was the only cohort carrying a publication-year suffix, so the
`study` column was internally inconsistent and every plot that keyed a palette
on it needed a fuzzy prefix match to avoid dropping Liu to NA. With the label
regularized, `Functions/study_colors.R` is a plain named lookup.

### Per-study rules

| Study | Rule | Source columns |
|---|---|---|
| Liu | `study_labels[["liu"]]` = `"Liu"` (was `"Liu2017"`) | n/a — constant, not derived from source |
| all others | unchanged | n/a |

### Decisions taken along the way

- `person_prefixes[["liu"]]` was already `"Liu"` and is **not** changed, so
  person IDs stay `Liu_01`, `Liu_02`, … Nothing about person identity moves.
- Every reference in the harmonizer and the test file goes through
  `study_labels[["liu"]]` symbolically — `grep '"Liu2017"'` found exactly one
  literal occurrence in the whole harmonization folder (the constant itself) and
  zero in the tests. So the change is confined to one line.
- `Merging/ReadCounts/*_read_counts.tsv` (written on CHPC by
  `chpc/lib/extract_read_counts.py`) still uses the full `StudyYYYY` form for
  every cohort. Rather than touch the CHPC extractor, `Functions/study_colors.R`
  exposes `study_key()`, which strips a trailing 4-digit year and errors on an
  unknown cohort; `Merging/Read_Attrition.qmd` normalizes with it at read time.
- Consequence: `Merging/merged_metadata.tsv` still contains 79 rows of
  `Liu2017` until `Merging/Merging_Metadata.qmd` is re-run. Plotting code
  tolerates both forms in the meantime, so this is not urgent, but the file is
  stale with respect to the harmonizer until then.

### Verification

Ran `Rscript Merging/Harmonization/test_harmonize_gvhd_metadata.R` against the
six real `*_meta_qiime.tsv` files. **ALL TESTS PASSED (0 failures).** Per-study
sample counts unchanged: Artacho 172, DAmico 104, Fujimoto 315, Ingham 97,
Liu 79, Vallet 118. QA tables all report under the `Liu` label.

Separately confirmed the palette is hue-for-hue identical to the old
`Shared_aesthetics/Study_colors.R` assignment for all seven cohorts.

**Workbook edits still owed.**
- Per-study sheet `Liu`: any cell recording the emitted `study` value should read
  `Liu` rather than `Liu2017`.
- `Canonical_Schema`: the `study` row's documented value set drops `Liu2017` and
  gains `Liu`.
- `Value_Map`: same substitution wherever `Liu2017` appears as a harmonized value.

## 2026-12-04 — disease: per-study spelled-out labels, no grouping

**Decision.** `disease` is now each study's own diagnosis label, spelled out in
English with its most common interpretation and with spelling mistakes
corrected. Nothing is grouped across studies. The crosswalk is the
`disease_labels` table in the harmonizer (one row per study and exact source
label, with a note citing where the abbreviation is defined), replacing the
regex-based `harmonize_disease()` and its 28-value grouped vocabulary.
Unmapped source labels return NA and are listed by the new QA table
`unmapped_disease_values`.

**Why.** Sophie wants the original diagnostic detail kept so groupings can be
chosen later with clinical input. The old shared vocabulary had already
collapsed or lost detail (e.g. Ingham "ALL, T-cell" and "cALL (pre-B)" both to
"acute lymphoblastic leukemia"), and it let 7 Ingham labels fall through as
raw lower-case text (paper audit 2026-12-03, Ingham finding 6).

### Per-study rules

| study | source column(s) | notes |
|---|---|---|
| Artacho | `Disease` | key from Table S1 footnote (b); OAL = other acute leukemias, BMA = bone marrow aplasia, MM = multiple myeloma & plasma cell disorders |
| DAmico | `Diagnosis` | B and T ALL kept apart; RCC = refractory cytopenia of childhood |
| Fujimoto | `Disease` | broad categories by design (acute leukemia, malignant lymphoma, MDS or MPN, other disease) |
| Ingham | `disease` | IBMTR names; "Precurser" and "syndrom" corrected |
| Liu | `disease` | Table 1 legend; donor rows "none" |
| Vallet | `diag.other` where mapped, else `diagnosis2` | diag.other used for one patient: diagnosis2 "AML", diag.other "SARCOME GRANULOCYTAIRE" -> myeloid sarcoma |
| Jarosch, OrbergMO, Spindelboeck | rows added to `disease_labels` | not yet wired into `harmonize_all()` |

### Decisions taken along the way

- Modern names for equivalent old terms: HD / "Hodgkin's disease" -> Hodgkin
  lymphoma; MPS (myeloproliferative syndrome) -> myeloproliferative neoplasm;
  MDS/MPS -> myelodysplastic/myeloproliferative neoplasm.
- Fujimoto "MDS/MPN" is a category (12 of 46 patients, 26%), so it becomes
  "myelodysplastic syndrome or myeloproliferative neoplasm", not the MDS/MPN
  overlap neoplasm that Jarosch and OrbergMO "MDS/MPN" mean.
- Artacho "MM" keeps the paper's wider category: "multiple myeloma or other
  plasma cell disorder".
- Vallet "Dual Hemopathy" is spelled out from diag.other: "chronic
  myelomonocytic leukemia with T-lymphoblastic lymphoma".
- Judgement calls Sophie may want to revisit: Ingham "cALL (pre-B)" -> "common
  (pre-B) acute lymphoblastic leukemia"; "ALL, null cell (early pre-B)" ->
  "pro-B (null cell) acute lymphoblastic leukemia"; Spindelboeck "Secondary
  AML/MDS" -> "secondary acute myeloid leukemia following myelodysplastic
  syndrome"; OrbergMO "OMF" -> primary myelofibrosis, "OMF nach ET" ->
  post-essential thrombocythemia myelofibrosis.
- `build_qa()` now receives all six raw tables (was Ingham and Liu only) so it
  can list unmapped source labels.

### Verification

Ran `Rscript Merging/Metadata/Harmonization/test_harmonize_gvhd_metadata.R`
against the six real `*_meta_qiime.tsv` files (Fujimoto TSV as regenerated
2026-12-03). **ALL TESTS PASSED (0 failures), 229 checks** (216 before; 13 new
disease checks: 9 unit, 4 end-to-end). `unmapped_disease_values` and
`noncanonical_disease_values` are empty; every source label maps to exactly one
harmonized value; the only sample without a disease is Ingham ERR2666947 (the
blank extraction control). Distinct harmonized values per study (patients):
Artacho 12, DAmico 9, Fujimoto 4, Ingham 16, Liu 9 + "none" for donors,
Vallet 12.

**Workbook edits still owed.**
- `Canonical_Schema`, row `disease`: definition becomes "each study's own
  diagnosis spelled out in English; no cross-study grouping"; value set is
  `disease_labels$disease` plus "none".
- `Value_Map`: replace the disease rows with the `disease_labels` table (all
  nine studies).
- `Harmonization_Summary`: disease rule for each of the six round 1 studies.

## 2026-12-07 — sample_source column, Artacho conditioning intensity, date QA

**Decision.** Four changes to the round 1 harmonization, all applied to the
six round 1 studies only (round 2 studies are not yet wired into
`harmonize_all()`):

1. **New `sample_source` column**, canonical values `patient` / `donor` /
   `control` (vector `sample_source_levels`), placed in `target_cols`
   immediately after `person`. A new QA table
   `noncanonical_sample_source_values` lists any value outside the vocabulary
   or any NA, so the column must be populated on every row.
2. **Artacho `Myelosuppression` is conditioning intensity, not a toxicity
   outcome.** Maps 0 -> MAC, 1 -> RIC. `myelosuppression` is dropped from
   `target_cols`, `binary_outcome_cols`, `person_level_fields`, and
   `secondary_outcomes_coverage` (it was Artacho-only and would be all NA
   after this change).
3. **New GVHD prophylaxis level `cni-mmf-ptcy`** added to
   `gvhd_prophylaxis_levels`, between `cni-mmf` and `cni-steroid`. Covers
   post-transplant cyclophosphamide + CNI + MMF. No round 1 study emits it;
   added here so round 2 (Jarosch PTCy/Tacro/MMF; Spindelboek patient E
   second HSCT) is not blocked by a vocabulary change later.
4. **New QA table `sample_date_mismatches`.** Flags rows where
   `sample_date - transplant_date` differs from `sample_day_rel_transplant`
   when all three are non-NA. Empty-when-correct.

**Why.** These are the three round 1 corrections from the 2026-12-03 paper
audit that touch the shared schema (sample_source, Artacho conditioning,
Ingham blank control), plus one cross-study QA to catch future
date/timepoint drift at the boundary.

### Per-study rules

| study | sample_source | notes |
|---|---|---|
| Artacho | `"patient"` (constant) | no donor or control rows |
| DAmico  | `"patient"` (constant) | |
| Fujimoto | `"patient"` (constant) | |
| Ingham  | `"control"` if `sample_title == "negative_control"` (ERR2666947, one row), else `"patient"` | control row has `person` NA and every clinical column NA via the existing `lookup_person` + `to_schema` path |
| Liu     | `"donor"` where `tolower(donor_or_patient) == "donor"` (22 rows), else `"patient"` (57 rows) | donor rows already get `disease = "none"`, `transplant_type = "none"`, and all outcomes NA; this just makes that explicit |
| Vallet  | `"patient"` (constant) | |

### Decisions taken along the way

- **Artacho conditioning intensity, Table S1 footnote (e).** Table S1
  footnote (e) on the `Myelosuppression` header decodes the column as
  "0 = complete; 1 = reduced"; a separate footnote calls the groups
  "intense" vs "reduced" myelosuppression treatment; Methods list
  "conditioning intensity, either reduced or complete" and cite Bacigalupo
  2009 ("Defining the intensity of conditioning regimens"). Code 1 patients
  are substantially older than code 0 (mean 54.6 vs 39.1 years, from the
  audit), which fits the RIC/MAC age split. Mapped 0 -> MAC
  (60 patients / 98 samples), 1 -> RIC (45 patients / 74 samples).
  Caveat logged in the per-study comment: "reduced" per Bacigalupo may
  include NMA, which the source does not separate.
- **Artacho `myelosuppression` drop, not NA-out.** Artacho was the only
  source of the `myelosuppression` column; keeping the column with every
  row NA is just noise. Removed from `target_cols`, `binary_outcome_cols`,
  `person_level_fields` and `secondary_outcomes_coverage`. The code
  comment no longer calls the source column a toxicity outcome; the
  rationale in the Round 1 "2026-08-18 Conditioning variables" entry is
  superseded by this entry's Artacho rule.
- **Ingham ERR2666947 kept with its own `sample_source` level.** Decided
  with Sophie. Methods say "DNA from fecal samples and a blank control
  were isolated"; `sample_title` is `negative_control` and `patient` is
  NA, so no clinical data exist for this row. Keeping it (rather than
  excluding it from the harmonized metadata) lets it be filtered out at
  analysis time or used for decontamination. Adds a canonical level
  rather than overloading `patient`. The code comments and the
  `missing_timepoint_samples` test wording now call this out as the
  blank extraction control, replacing the "metadata-less row" phrasing.
- **`cni-mmf-ptcy` placement.** Between `cni-mmf` and `cni-steroid` so
  the vocabulary groups the CNI-partner options first. Round 1 studies
  do not emit it today; the comment on the vector says so, and the
  existing `noncanonical_gvhd_prophylaxis_values` QA table will catch any
  stray emission.
- **`sample_date_mismatches` scope.** Only fires where all three of
  `sample_date`, `transplant_date` and `sample_day_rel_transplant` are
  non-NA. Studies that do not carry calendar dates (Fujimoto, Liu,
  DAmico) are not flagged. The cross-check uses `parse_date_flexible`
  (same parser as the harmonizer) on the already-stringified columns,
  since `to_schema()` has coerced everything to character.

### Verification

Ran `Rscript Merging/Metadata/Harmonization/test_harmonize_gvhd_metadata.R`
against the six real `*_meta_qiime.tsv` files. **ALL TESTS PASSED
(0 failures), 242 checks** (229 before; 13 new: 4 unit, 9 end-to-end for
sample_source / myelosuppression removal / Artacho conditioning_intensity /
date QA).

Observed:

```
sample_source counts per study:
   study sample_source   n
 Artacho       patient 172
  DAmico       patient 104
Fujimoto       patient 315
  Ingham       control   1
  Ingham       patient  96
     Liu         donor  22
     Liu       patient  57
  Vallet       patient 118
```

Artacho conditioning_intensity vs source `Myelosuppression`: 0 -> MAC on
98 samples (60 patients), 1 -> RIC on 74 samples (45 patients); no
mismatches.

`sample_date_mismatches` contains exactly 3 rows, all Ingham P24
(ERR2666922, ERR2666923, ERR2666924), each off by 1 day (sample_date -
transplant_date is -20/20/33 vs recorded sample_day_rel_transplant
-19/21/34). Matches the expected non-empty set from the 2026-12-03 audit.

**Workbook edits still owed.**

- `Canonical_Schema`: add a row for `sample_source` (type: categorical,
  vocabulary: patient | donor | control) immediately after `person`;
  **delete** the `myelosuppression` row (column no longer emitted); keep
  the `conditioning_intensity` row's value set unchanged.
- `Value_Map`: add rows mapping each study's `sample_source` rule to the
  canonical value; add the new `cni-mmf-ptcy` row (round 2 usage only,
  for completeness); replace the Artacho `Myelosuppression` rows with
  the new conditioning_intensity mapping (0 -> MAC, 1 -> RIC); delete
  any Artacho rows that map `Myelosuppression` to `myelosuppression`.
- `Harmonization_Summary`:
  - Artacho: rewrite the conditioning_intensity rule to cite Table S1
    footnote (e) and Methods conditioning intensity definition
    (Bacigalupo 2009); note that `Myelosuppression` is the source
    column; remove the "no conditioning_intensity" caveat; also remove
    the Artacho row for `myelosuppression`.
  - Ingham: rewrite the ERR2666947 caveat from "one metadata-less row"
    to "blank extraction control (`sample_title = negative_control`);
    `sample_source = control`; all clinical columns NA".
- Per-study sheets (`Artacho`, `Ingham`, `Liu`): add `harmonized_name`
  entries for `sample_source` on the relevant source columns
  (Artacho: none, constant; Ingham: `sample_title`; Liu:
  `donor_or_patient`). Artacho `Myelosuppression` `harmonized_name`
  becomes `conditioning_intensity`, not `myelosuppression`.

## 2026-12-07 — Artacho, DAmico, Vallet paper-audit corrections

**Decision.** Three studies get value-changing corrections from the
2026-12-03 paper audit and the 2026-12-04 follow-up calls with Sophie.
Nutrition becomes "support during the transplant course" across the board,
so pre-transplant samples get NA.

1. **Artacho nutrition.** `Parenteral.Nutrition` No -> `oral` (was
   `enteral`; nothing in the paper or Table S4 footnote c supports
   enteral tube feeding, and "No" means "did not receive parenteral
   nutrition"). Yes -> `parenteral`. Pre-transplant samples (`Timepoint
   <= 0`, 104 of 172) get NA; post samples (days 11-17, 68 samples) keep
   the mapped value.
2. **DAmico nutrition.** Groups come from the Patient prefix: `E` ->
   `enteral` (49 post samples), `P` -> `parenteral` (35 post samples),
   per Methods 2.1's EN/PN group rule. PRE samples (identified by the
   `PRE` label in HostID, not by `day <= 0`, 20 rows) get NA. This
   replaces the EN/PN-token rule that labelled E10, P6 and P9 "mixed"
   (13 samples) and dropped the paper's group assignment. "mixed" stays
   in `nutrition_levels` but is now unused. The study is NOT randomised.
3. **DAmico mucositis.** Unchanged: `/` (E2, 5 samples) and blank (E5,
   5 samples) stay 0. Only the code comment changes — the earlier
   "documents mucositis only as a graded adverse event" rationale is
   dropped as unsupported; `/` is read as "none" (conventional) and
   blank cells mean "none" elsewhere in Table S2.
4. **DAmico P6 death day.** P6 is `Outcome_at_100 = "d"` with no death
   day; assume (same rule as Liu CCHWVERY) the death occurred by day
   100. `death_day_rel_transplant` = 100 for P6 (upper bound), NA for
   the other 19 patients. `end_observation_reason` = "death" for P6
   (was "administrative"); the other 19 still get "administrative" at
   day 100.
5. **DAmico conditioning_intensity.** Still MAC for all 20 patients;
   only the rationale changes. The paper never labels the regimens
   "myeloablative" (Table S2 header is just "Conditioning regimen"), so
   the previous "manuscript asserts MAC" basis is false. New basis: the
   EN group's regimens (Bu/TT/Flu, Bu/TT/Cy, Treo/TT/Flu) are
   conventionally myeloablative, and the Methods state that PN patients
   were matched to the EN group on conditioning regimen (among other
   variables), so the same label applies to both. Weakest case: P7
   (Cy/Flu/TBI, 5 samples) has no EN-group counterpart and no TBI dose;
   MAC is an inference.
6. **Vallet conditioning_intensity.** `non myeloablative` -> `RIC`
   (assumption; was `NMA`). Vallet 2023 and the parent ALLOZITHRO trial
   split only MAC vs non-MAC with no defined RIC category; the second
   level is "everything not MAC". For a 2014-15 adult cohort (median
   age 55) most patients are more likely RIC than true NMA; RIC and NMA
   are likely to be combined into non-MAC at analysis. 35 patients /
   88 samples.
7. **Vallet end of observation.** `dat.endstudy` is dropped from the
   `pmin`. For all 17 deaths, `dat.endstudy` equals `dat.death` (and
   `dat.lfu`), so dropping it never changes a death row. The one
   survivor with `dat.endstudy` (PG216 = 002-2107-P-G) is now censored
   at `dat.lfu` (day 731, "EOS") rather than at `dat.endstudy` (day
   723). All other survivors stay "EOS" at `dat.lfu`.
8. **Vallet nutrition.** Pre-transplant samples (`j.hsct < 0`, 21
   samples) get NA. 19 of those currently carry a value and lose it;
   the other 2 were already NA.

### Per-study rules

| Study | Variable | Rule | Source columns |
|---|---|---|---|
| Artacho | nutrition | POST (day > 0): Yes -> parenteral, No -> oral. PRE (day <= 0): NA. | `Parenteral.Nutrition`, `Timepoint` |
| DAmico | nutrition | POST: Patient prefix E -> enteral, P -> parenteral. PRE (HostID contains "PRE"): NA. | `Patient`, `HostID` |
| DAmico | mucositis | `I/II/III` -> 1; `/` (E2 only) -> 0; blank (E5 only) -> 0. | `Mucositis_grade` |
| DAmico | conditioning_intensity | MAC for all 20 patients (inferred from drug combinations and the PN-matches-EN design). | `Conditioning_regimen` (regimen only; label itself is an inference) |
| DAmico | death_day_rel_transplant | 100 for P6 (upper bound, assumption); NA for the other 19 patients. | `Outcome_at_100` |
| DAmico | end_observation | "death" at day 100 for P6; "administrative" at day 100 for the other 19. | `Outcome_at_100` |
| Vallet | conditioning_intensity | myeloablative -> MAC (15/30); non myeloablative -> RIC (35/88, assumption). | `conditioning` |
| Vallet | end_observation | `pmin(dat.lfu, dat.death)` relative to `dat.hsct`; "death" if `dat.death` non-NA, else "EOS". | `dat.lfu`, `dat.death`, `dat.hsct` |
| Vallet | nutrition | POST (j.hsct >= 0): source `nutrition` through `harmonize_nutrition()`. PRE (j.hsct < 0): NA. | `nutrition`, `j.hsct` |

### Assumptions logged

- **DAmico MAC inference for P7.** Cy/Flu/TBI with no TBI dose is the
  weakest case; the regimen is not conventionally MAC on its own. The
  label is kept per the PN-matched-to-EN design logic but flagged.
- **DAmico P6 death day = 100.** Upper bound; the source records no
  death day. Same convention as Liu CCHWVERY.
- **Vallet "non myeloablative" -> RIC.** The source distinguishes only
  MAC vs non-MAC; true NMA regimens may be included in the 35-patient
  group. Downstream analysis is expected to combine RIC and NMA into
  non-MAC rather than relying on this split.

### Decisions taken along the way

- **Artacho PRE/POST cutoff.** POST is defined as `Timepoint > 0` (day
  > 0). Artacho's day 0 samples are pre-transplant (before graft
  infusion), consistent with the CLAUDE.md bullet treating "Artacho's
  pre samples, which include day 0" as pre-transplant.
- **DAmico PRE identification by HostID, not day.** After the Figure 1
  correction P7's PRE sample reads as day 0, so a day-based mask would
  misclassify it. `HostID` contains the literal "PRE" tag for every
  pre-transplant sample and nothing else.
- **DAmico "mixed" retained in the schema.** No study now emits it, but
  the level is kept in `nutrition_levels` so the schema is stable and
  round 2 cohorts can emit it if their source supports a true mixed
  encoding.
- **Vallet dat.endstudy drop.** Only one row changes (PG216). The
  "lost to follow up" branch was already unreachable in Vallet; it is
  retained in `end_obs_reason_levels` for schema stability.
- **DAmico 5-sample bin changes locked in a test.** E6 / P8 / P4 day -5,
  P6 day -7, P7 day 0; the corrected days are in the TSV and the test
  pins the resulting `timepoint` assignment so a future regression in
  `harmonize_timepoint()` would be caught.

### Verification

Ran `Rscript Merging/Metadata/Harmonization/test_harmonize_gvhd_metadata.R`
against the six real `*_meta_qiime.tsv` files. **ALL TESTS PASSED
(0 failures), 258 checks** (242 before; 16 new / rewritten covering
nutrition by study x pre/post, DAmico E10/P6/P9 group assignment, P6
death and end of observation, the 5 DAmico bin changes, Vallet
conditioning_intensity counts, and Vallet PG216 end of observation).

Observed:

```
Artacho nutrition (post, Timepoint > 0): 51 oral + 17 parenteral = 68
Artacho nutrition (pre, Timepoint <= 0): 104 NA
DAmico nutrition (post, HostID !~ PRE): 49 enteral + 35 parenteral = 84
DAmico nutrition (pre, HostID ~ PRE): 20 NA
DAmico death events: 5 (all P6); death_day_rel_transplant = 100 (P6), NA elsewhere
DAmico end_observation: P6 "death" at 100; other 19 patients
  "administrative" at 100
Vallet conditioning_intensity: MAC 30 (15 patients) / RIC 88 (35 patients);
  no NMA emitted
Vallet nutrition (j.hsct < 0): 21 NA (19 changed, 2 already NA)
Vallet PG216 end_observation: EOS at day 731 (was EOS at day 723)
```

**Workbook edits still owed.**

- `Canonical_Schema`, `nutrition`: definition becomes "nutritional
  support during the transplant course; NA for pre-transplant samples".
  Value set unchanged (mixed retained for schema stability; mark as
  unused in the comment column).
- `Value_Map`, Artacho `Parenteral.Nutrition`: Yes -> parenteral,
  No -> oral (was enteral); note the POST-only window. DAmico: replace
  the `Nutritional_Regimen` token rules with "`Patient` prefix E ->
  enteral, P -> parenteral; PRE samples (HostID ~ PRE) NA"; also mark
  the `mixed` rows as retired. Vallet: add the `j.hsct < 0 -> NA` mask
  to the existing rows.
- `Value_Map`, Vallet `conditioning`: `non myeloablative` -> RIC (was
  NMA); add the "assumption; non-MAC category, not a declared RIC
  group" caveat.
- `Harmonization_Summary`:
  - Artacho: rewrite the nutrition rule with the Yes/No -> parenteral/oral
    mapping, the pre-transplant NA rule, and the "course-level exposure"
    framing; remove any wording that implies enteral feeding.
  - DAmico: rewrite the nutrition rule to cite Methods 2.1's EN/PN
    group rule and the Patient-prefix encoding; remove any RCT /
    randomisation / crossover wording. Rewrite the conditioning_intensity
    rule as an inference, not a manuscript assertion. Add P6's death and
    end-observation rule (day 100, "death"; the other 19 stay
    "administrative" at 100). Note that end-of-observation is clinical,
    not sampling (P8 has a sample at day 120).
  - Vallet: rewrite the conditioning_intensity rule to flag the
    non-MAC -> RIC mapping as an assumption; drop "no RIC patients
    present". Rewrite the end-of-observation rule as `pmin(dat.lfu,
    dat.death)`; note PG216's day 731 censoring and that `dat.endstudy`
    is not used. Add the nutrition pre-transplant NA rule.
- Per-study sheets (`Artacho`, `DAmico`, `Vallet`): update
  `harmonized_name` / `harmonized_values` for the columns above; mark
  the DAmico `Nutritional_Regimen` row as no longer harmonized
  (superseded by the Patient prefix rule).

## 2026-12-07 — Fujimoto, Ingham, Liu paper-audit corrections

**Decision.** Seven value-changing corrections from the 2026-12-03 paper
audit, applied to Fujimoto, Ingham and Liu. Fujimoto moves out of the
organ-list family; Ingham's cGVHD is retired as unreliable; Liu's BSI
drops the pre-transplant history column.

1. **Fujimoto organ stages from Supplementary Table 2.**
   `<organ>_gvhd_stage` now comes from `AGVHD_Skin_MaxStage`,
   `AGVHD_Liver_MaxStage`, `AGVHD_Gut_MaxStage` (parsed into the TSV by
   `Fujimoto2024/Metadata/Parsing_metadata.qmd`). For AGVHD = 0 patients
   the stage is coerced to 0 (documented negative) rather than NA.
   Organ yes/no is unchanged: stage > 0 reproduces `AGVHD_Organ` exactly
   (14 gut, 14 skin, 2 liver positive). Fujimoto moves to the
   grade-per-organ family alongside Artacho and DAmico; only Liu still
   contributes an overall grade through `_stage`. Organ onset days stay
   the overall onset day (an earliest-possible day for each organ).
   Patient 045 is overall grade II with gut stage 3 (authors'
   inconsistency; kept as published).
2. **Fujimoto 011a and 011b are the same person, two transplants.**
   Supplementary Table 2 footnote: "Patient #32 was the same patient as
   #11, re-transplanted after disease relapse". The TSV renames them to
   `011a` (first HSCT, 8 samples) and `011b` (second HSCT, 7 samples);
   the harmonizer emits them as two distinct `person` IDs. Sophie will
   decide downstream whether to exclude one. The natural-sort crosswalk
   therefore places 011a / 011b where 011 was, and the numeric
   `Fujimoto_NN` IDs of patients 012-031 shift by one.
3. **Ingham cGVHD triple = NA for every patient.** The source `cgvhd`
   flag is 0 for all 30 patients, but Table S1 reports cGVHD within 24
   months in 5 of 30 subcohort patients and Fig. 6 says P24 developed
   cGVHD on day +187 (coded 0 in the source). The flag is unreliable;
   `cgvhd`, `cgvhd_stage` and `cgvhd_day_rel_transplant` are now NA
   for every Ingham row.
4. **Ingham `cause_of_death` decoded** from the
   `Explanation_of_data.docx` legend (fits the paper): 10 -> "graft
   rejection or failure" (P24, Fig. 6); 22 -> "fungal infection" (P02,
   the only NRM); 70 -> "relapse" (P09, P10, P30, all relapse == 1);
   900 -> "other" (P26). 60 = chronic GvHD exists in the legend but
   not in the data. 6 deaths total; the `EBMT_code_<n>` strings and
   the "legend is absent" wording are retired.
5. **Ingham `conditioning_serotherapy` from `X197ATGmm` only.** 23
   patients (72 samples), matching Table S1 "Anti-thymocyte globulin
   treatment" (23 of 30 in the subcohort). `X10Ab` is unidentified in
   the paper and the authors' docx; dropping it moves P17 and P22 (6
   samples) from 1 to 0.
6. **Ingham P29 onset = 34 days (TSV correction).** P29's transplant
   date was corrected to 20-03-2012 in
   `Ingham2019/Metadata/Parsing_metadata.qmd` (assumption decided with
   Sophie 2026-12-04; the registry date 03-04-2012 is 14 days later
   than the authors' own timeline uses). The harmonizer therefore
   now emits `agvhd_day_rel_transplant` = 34 for P29's three samples
   (was 20).
7. **Liu `bloodstream_infection` from `infection_duringafter_transplant`
   only.** `infection_details` describes pre-baseline (pre-transplant)
   infections — the column is filled for exactly the 29 recipients with
   `infection_prior_to_transplant = yes` and its strings match Table S2
   "Microbial Infection 30 Days Before Baseline" (bacteremia 5,
   sinusitis 2, C. difficile 2, neutropenia 3). Dropping it flips
   8582NVSS, 9D0DVCHL, BINEWAGB, FPEBR7P4, TNSJJS0H from 1 to 0:
   9 of 57 recipients, instead of 14. `liu_bsi_col2_map` is deleted;
   the `liu_bsi_crosswalk` and `liu_bsi_unrecognized` QA tables cover
   only the surviving column. The "CNS = central nervous system"
   rationale in the comments is corrected to "CNS = coagulase-negative
   staphylococci; call kept at 0 because no bloodstream site is named".
8. **Liu CCHWVERY death day = 100 (assumption).** `deceased` = 1 with
   `time_to_death` = NA; `right_censor_time` = 100 (the study landmark).
   Same rule as DAmico P6 (2026-12-07): assume the death occurred by
   day 100 and set `death_day_rel_transplant` = 100 as an upper bound.
   End of observation stays day 100, reason "death".
9. **Liu blank `cgvhd_severity` stays 0 for every recipient, but as
   an unverified negative.** 19 recipients carry a stage, 38 blanks.
   The paper never describes cGVHD, and three of the blank recipients
   died before day 100 (follow-up 61, 69, 87 days). The values do not
   change; the log framing moves from "confirmed all-negative" to
   "unverified and follow-up is short".

### Per-study rules

| Study | Variable | Rule | Source columns |
|---|---|---|---|
| Fujimoto | `<organ>_gvhd_stage` | = `AGVHD_<Organ>_MaxStage`; coerce NA -> 0 under AGVHD = 0; organ onset day = overall `AGVHD_TTE` where involved. | `AGVHD`, `AGVHD_Skin_MaxStage`, `AGVHD_Liver_MaxStage`, `AGVHD_Gut_MaxStage`, `AGVHD_Organ`, `AGVHD_TTE` |
| Fujimoto | `person` | 011a and 011b are distinct `person` IDs (same human, two transplants; natural-sort crosswalk). | `Patient` |
| Ingham | `cgvhd` triple | NA for every row (source flag unreliable). | — |
| Ingham | `cause_of_death` | 10 -> graft rejection or failure; 22 -> fungal infection; 70 -> relapse; 900 -> other; otherwise NA. | `cause_of_death` |
| Ingham | `conditioning_serotherapy` | `X197ATGmm == 1` -> 1; `X197ATGmm == 0` -> 0; NA -> NA. `X10Ab` not used. | `X197ATGmm` |
| Ingham | P29 onset | From the TSV `agvhd_date` - `transplant_date` after the Parsing_metadata.qmd correction = 34. | `agvhd_date`, `transplant_date` |
| Liu | `bloodstream_infection` | Recipients only; `liu_bsi_col1_map[infection_duringafter_transplant]`; NA source -> "0"; donors NA. `infection_details` not used. | `infection_duringafter_transplant`, `donor_or_patient` |
| Liu | `death_day_rel_transplant` | `time_to_death` where present; 100 (upper bound) for CCHWVERY. | `deceased`, `time_to_death`, `right_censor_time`, `host_subject_id` |
| Liu | `cgvhd` | Shulman-style stage where present, 0 where blank (unverified negative); donors NA. | `cgvhd_severity`, `donor_or_patient` |

### Assumptions logged

- **Liu CCHWVERY death day = 100.** Upper bound; same convention as
  DAmico P6. The study landmark is day 100 and the other 16 deaths
  with a day all fall at or before that.
- **Ingham P29 transplant date = 20-03-2012.** Correction already
  applied in Parsing_metadata.qmd (decided 2026-12-04 with Sophie);
  the harmonizer picks up the corrected `agvhd_date -
  transplant_date` = 34 days without extra logic.
- **Liu blank cGVHD = 0 for every recipient.** Unverified; 3 blank
  recipients died before day 100, and the paper never describes cGVHD.
  Values unchanged; only the log framing is softened.

### Decisions taken along the way

- **Fujimoto NA -> 0 under AGVHD = 0.** The MaxStage columns are blank
  for AGVHD = 0 patients because the Supplementary Table 2 maximum
  stage block applies only to the 21 aGVHD patients. CLAUDE.md is
  explicit that these are documented negatives (no aGVHD -> no organ
  involvement), so NA -> 0 under AGVHD = 0 keeps the organ outcomes
  symmetric (0 outcome, 0 stage) and matches how Artacho and DAmico
  behave. Genuine NAs elsewhere are preserved.
- **Fujimoto 011a / 011b.** Keeping them as two `person` values is the
  simplest schema fix. No new column for the shared human identity
  was added; Sophie can filter downstream if that's wanted.
- **Ingham cGVHD triple drop, not P24-only fix.** Only P24 can be
  identified as cGVHD-positive (Fig. 6 legend); the other 4 cannot
  be identified from the TSV. NA for every row is less misleading
  than a 1-positive, 29-unknown mix.
- **Liu `liu_bsi_col2_map` deleted.** With `infection_details` retired,
  the map has no caller. Keeping it would risk its being wired back in
  by a future edit.
- **Ingham sample-count mismatch logged.** CLAUDE.md and the audit
  both say "6 deaths, 19 sample rows" for `cause_of_death`, but the
  current TSV has 23 death-sample rows (P02 1 + P09 3 + P10 6 + P24 3
  + P26 5 + P30 5). The test pins the observed 23; 6 deaths is what
  the correction actually depends on.

### Verification

Ran `Rscript Merging/Metadata/Harmonization/test_harmonize_gvhd_metadata.R`
against the six real `*_meta_qiime.tsv` files. **ALL TESTS PASSED
(0 failures), 271 checks** (258 before; 13 new / rewritten covering
Fujimoto organ stages and 045 / 011a-011b, Ingham cGVHD NA and
decoded cause_of_death and ATG-only serotherapy and P29 onset, Liu
BSI 9/57 with the 5 flipped recipients and CCHWVERY day 100).

**Workbook edits still owed.**

- `Canonical_Schema`:
  - `cgvhd` / `cgvhd_stage` / `cgvhd_day_rel_transplant`: note that
    Ingham now contributes NA for every row (unreliable source flag).
  - `<organ>_gvhd_stage`: definition for Fujimoto is now
    "maximum organ stage over the aGVHD course (Supplementary Table
    2); AGVHD = 0 patients coded 0 as a documented negative".
    `gvhd_stage_note` is simplified: only Liu still carries an overall
    grade in `_stage`.
- `Value_Map`:
  - Ingham `cause_of_death`: 10 -> graft rejection or failure;
    22 -> fungal infection; 70 -> relapse; 900 -> other. **Delete the
    workbook note that guessed 70 = GVHD and 10 = relapse** (the
    reverse of the actual legend).
  - Ingham `conditioning_serotherapy`: `X197ATGmm` only; remove any
    `X10Ab` row or caveat.
  - Ingham `cgvhd`: source value 0 -> harmonized NA (unreliable); drop
    the "confirmed all-negative" note.
  - Liu `bloodstream_infection`: remove the `infection_details` rows
    and the BSI crosswalk entries for that column. The `col1` entries
    are unchanged; mark the "CNS" entries with "CoNS, no bloodstream
    site" rather than "central nervous system".
  - Liu `death_day_rel_transplant`: add the CCHWVERY assumption
    (day 100, upper bound).
  - Fujimoto `gut_gvhd_stage` / `skin_gvhd_stage` / `liver_gvhd_stage`:
    map to the `AGVHD_<Organ>_MaxStage` columns; note the NA -> 0
    coercion under AGVHD = 0.
- `Harmonization_Summary`:
  - Fujimoto: rewrite the GVHD block to reflect the grade-per-organ
    family move; add the 011a / 011b footnote and the patient 045
    inconsistency.
  - Ingham: rewrite the cGVHD row to "NA for every row (source
    unreliable)"; rewrite the `cause_of_death` row with the four
    decoded labels; rewrite the serotherapy row as ATG-only.
  - Liu: rewrite the BSI row for col1-only derivation; add the
    CCHWVERY assumption to the death row.
- Per-study sheets (`Fujimoto`, `Ingham`, `Liu`): update the
  `harmonized_name` / `harmonized_values` cells for every column
  touched above; also drop the Fujimoto `AGVHD_Severity` -> organ
  stage copy (the overall grade only feeds `agvhd_grade` now).

## 2026-12-07 — Wire Jarosch, Orberg, Spindelboeck into harmonize_all (C1 + C2)

**Decision.** Round 2 cohorts added to the harmonizer at Phase C1 (wiring)
and C2 (core identity + timing columns). Every other target column is
left to `to_schema()` as NA and will be filled in at C3.

Core columns: `sample-id`, `study`, `person`, `sample_source`, `sex`,
`age`, `disease`, `sample_date`, `sample_day_rel_transplant`, `timepoint`.

### Per-study rules

| Study | Core-column source | Notes |
|---|---|---|
| Jarosch | `jarosch_meta_qiime.tsv`. person from `Patient` (via `jarosch_person_key()`); age from `age_years` (band midpoint; the qmd writes 55 for Patient 56's band-transition case); sex from `gender`; disease from `Diagnosis` through `disease_labels`; `sample_day_rel_transplant` = `d after aHSCT` (biopsy day; stool was taken "at least in the week of biopsy" per Methods, so the day is an upper-bounded approximate day — logged in the per-study comment); `sample_date` NA (collection_date is a year only). | PROVISIONAL: `mapping_source == "DUMMY"` for every run today. Rows without `stool_id` (12 of 53) get person NA and clinical NA. New QA table `jarosch_mapping_status`. |
| Orberg | `orbergMO_meta_qiime.tsv`. person from `orberg_person_key(df)` (`<Patient>-donor` for DONOR rows, Patient otherwise); age from `Patient_Age`; sex from `Male_Sex` (1 male / 0 female); disease from `Disease` through `disease_labels` (key renamed from `orbergmo` to `orberg` 2026-12-07 for consistency with `study_labels`; room left for OrbergSJ as its own key); `sample_day_rel_transplant` from `Day` with "35+" / "-50" / "-25" -> NA; `sample_date` NA. | DONOR samples ERR10966696 (R-AG-0) and ERR10966712 (R-AL-0) get their own donor person keys; disease "none"; recipient covariates NA; timepoint "pre-conditioning"; day NA. IDX sample ERR10966617 (M-AI-1) keeps M-AI's person; timepoint "pre-conditioning"; day NA. POST ("35+", 23 samples) -> day NA, timepoint "follow-up". `orberg_person_key()` and the DONOR / IDX / POST logic are factored so an eventual OrbergSJ harmonizer can reuse them unchanged. |
| Spindelboeck | `spindelboek_meta_qiime.tsv`. person from `spindelboeck_person_key(df)` (recipients -> Patient; linked donors -> `<Patient>-donor-<fmt_cycle>`; unlinked donors (cases 40, 50) -> `donor-1` / `donor-2` from `sample_title`); age from `age`; sex from `sex`; disease from `diagnosis` through `disease_labels`; `sample_source` directly from `sample_type` (`patient` / `donor`); `sample_day_rel_transplant` = numeric `Time` where it is an exact integer day; `sample_date` NA. | All 28 donor runs collapse to 14 distinct donor persons (14 specimens in duplicate). Donor rows: disease "none", day NA, timepoint "pre-conditioning". "<N" rows (86): day NA, timepoint "follow-up" by design (every N in the TSV is >= 35, so the upper bound is in follow-up; the paper's post-FMT design puts the lower bound in follow-up too). Patient E's days are relative to the second HSCT and used as recorded. |

### Decisions taken along the way

- **`disease_labels` key renamed `orbergmo` -> `orberg`.** The round 2
  rows were originally keyed `orbergmo`; renamed to match `study_labels`
  (`orberg`). OrbergSJ, when it arrives, will take its own key
  (`orbergsj`) because its canonical label is distinct (CLAUDE.md held
  `#332288` for it).
- **Study key for the shared disease pipeline matches the folder family
  but not the folder spelling.** `study_labels[["jarosch"]]` = `Jarosch`
  (folder `Jarosch2023`); `spindelboeck` -> `Spindelboeck` (folder
  `Spindelboek2021` misspells the author); `orberg` -> `Orberg` (folder
  `OrbergMO2024`). `Functions/study_colors.R` already maps the folder
  spellings through `study_aliases`.
- **Round 2 crosswalks are built from a synthetic person key, not from
  the raw Patient column.** The Liu convention (one sequential
  `Liu_NN` per distinct `host_subject_id`) extends naturally if the key
  carries donor information. Each cohort has a `<study>_person_key()`
  helper so the key is computed once and used both by
  `make_person_crosswalk()` (in `harmonize_all`) and by
  `lookup_person()` (in each `harmonize_<study>()`).
- **`harmonize_all` round 2 arguments are optional** (`NULL` default),
  so callers that do not supply a round 2 raw table (`Merging_Metadata.qmd`
  before Sophie regenerates the Jarosch TSV, or test fixtures) still
  work. When all three are passed, nine cohorts are harmonized.
- **Jarosch unmapped rows stay `sample_source = "patient"`.** No donors
  in Jarosch; the 12 unmapped rows are presumptive patients that the
  DUMMY mapping did not assign a stool. `person` is NA via
  `lookup_person()` (the key is NA), which lets the QA tables identify
  them in the usual way. Labelled PROVISIONAL in the code comment so
  the clinical columns are not trusted until the authors' mapping
  replaces the DUMMY.
- **Spindelboeck "<N" rows get "follow-up" by design, not by day
  arithmetic.** Smallest N in the TSV is 35, so even the upper bound
  (`harmonize_timepoint(34)` = follow-up) places every row in
  follow-up. The user prompt's "if a bound does not determine a single
  bin, stop and ask" safety condition does not fire here — every bound
  determines follow-up.

### Verification

Ran `Rscript Merging/Metadata/Harmonization/test_harmonize_gvhd_metadata.R`
against the nine real `*_meta_qiime.tsv` files. **ALL TESTS PASSED
(0 failures), 304 checks** (271 before; 33 new covering the three
round 2 cohorts' core columns, donor / IDX / POST / `<N` placeholder
rows, person keys, and the Jarosch DUMMY mapping block).

Observed:

```
Rows per study: Artacho 172, DAmico 104, Fujimoto 315, Ingham 97,
Liu 79, Vallet 118, Jarosch 53, Orberg 269, Spindelboeck 206
                                                  (total 1413)

Round 2 sample_source counts:
   Jarosch      patient  53
   Orberg       donor     2  (ERR10966696 R-AG-0, ERR10966712 R-AL-0)
   Orberg       patient 267
   Spindelboeck donor    28  -> 14 distinct donor persons
   Spindelboeck patient 178

Round 2 timepoint counts:
   Jarosch      engraftment     10
   Jarosch      follow-up       31
   Jarosch      <NA>            12   (unmapped DUMMY rows)
   Orberg       conditioning    65   (day -7)
   Orberg       engraftment     22   (day 14)
   Orberg       follow-up       97   (23 POST + day 28 51 + day 21 23)
   Orberg       pre-conditioning 3   (2 DONOR + 1 IDX)
   Orberg       pre-engraftment 65   (day 7)
   Orberg       transplant      17   (day 0)
   Spindelboeck follow-up      178   (92 numeric + 86 "<N")
   Spindelboeck pre-conditioning 28  (donor rows)

Jarosch mapping status:
   DUMMY / FALSE 12 (unmapped)
   DUMMY / TRUE  41 (mapped)
```

**Workbook edits still owed.**

- `Canonical_Schema`: no new columns at this stage; only add a note on
  `sample_day_rel_transplant` that Jarosch days are approximate biopsy
  days, Spindelboeck "<N" and Orberg "35+" / "-50" / "-25" are mapped to
  NA, and Orberg IDX keeps NA.
- `Value_Map`: add round 2 rows for `sample_source` (Orberg DONOR,
  Spindelboeck donor from `sample_type`), `person` (donor-key
  conventions per the per-study rules table above), `timepoint` (DONOR
  / IDX / POST / "<N" overrides), `disease` (the `disease_labels` rows
  for `jarosch`, `orberg`, `spindelboeck`), `sex` (Orberg 0 / 1
  mapping), `age` (Jarosch `age_years` = band midpoint).
- `Harmonization_Summary`:
  - Jarosch: new row — mapping provisional (DUMMY), sample_date NA,
    biopsy day = approximate sample day.
  - Orberg: new row — DONOR / IDX / POST timing rules; 011a/011b style
    person-key trick inherited (DONOR gets `-donor` suffix).
  - Spindelboeck: new row — 14 donor specimens in duplicate, "<N"
    rows go to follow-up by design.
- Per-study sheets (`Jarosch`, `Orberg`, `Spindelboeck`): populate the
  `harmonized_name` / `harmonized_values` for the core columns; leave
  the C3 rows blank until the family prompts fill them.
- `MERGE NOTE` on the Jarosch `mapping_source` row: the DUMMY mapping
  is fixed-seed random and is not fit for analysis; `Merging_Metadata.qmd`
  refuses to write `merged_metadata.tsv` while any Jarosch row is
  DUMMY (behaviour to add at C6, once this is wired in).

## 2026-12-07 — Orberg outcomes and covariates (C3)

**Decision.** `harmonize_orberg()` now fills every outcome and covariate
target column that Orberg contributes. The authoritative patient-level
data source is the 2026-12-03 "PARTLY SUPERSEDED" paragraph: the
`_2yr` columns that `Parsing_metadata.qmd` merged in from the paper's
Source Data sheet are used for death, relapse, TRM and their days. The
earlier one-year rules (survival code 0/1/2, M-AS day 365, M-AG
relapse day 74, M-AI/M-AQ "lost to follow up", `TRM_1yr`) are
superseded and not emitted by the harmonizer.

### Per-study rules

| Variable | Rule | Source columns |
|---|---|---|
| `gut_gvhd` | Mirrors `GVHD` on recipients (40 yes / 34 no); donors NA. | `GVHD` |
| `gut_gvhd_stage` | `GVHD_Grade` passed through on 0 / 1 / 3 (3 = "GI grade 2 to 4", the paper's severe pool; a midpoint, NOT an exact stage). | `GVHD_Grade` |
| `gut_gvhd_day_rel_transplant` | `GVHD_onset_day`, masked to `gut_gvhd == 1`. Non-GVHD patients already have `GVHD_onset_day` = NA from `Parsing_metadata.qmd` (the 365 / 170 / 305 censoring values were stripped there); M-AV's onset day is NA because its only sample is POST. | `GVHD_onset_day` |
| `agvhd` / `agvhd_grade` / `agvhd_day_rel_transplant` | Exact mirror of the gut triple. For Orberg, `agvhd = 0` means "no GI-GvHD recorded" and `agvhd_grade` is a GI stage, not a composite grade. | (same as gut) |
| `skin_gvhd`, `liver_gvhd`, `cgvhd` triples | Not recorded -> NA. | — |
| `death` / `death_day_rel_transplant` | `death_2yr` / `death_day_2yr` with day masked to the event. | `death_2yr`, `death_day_2yr` |
| `cause_of_death` | "transplant-related mortality" where `TRM_2yr == 1` (13 patients); NA otherwise. | `TRM_2yr` |
| `relapse` / `relapse_day_rel_transplant` | `relapse_2yr` / `relapse_day_2yr` with day masked to the event (16 relapses, 2-year horizon). | `relapse_2yr`, `relapse_day_2yr` |
| `end_observation_reason` / `end_observation_day_rel_transplant` | `death` at `death_day_2yr` for the 25 deceased; `EOS` at day 730 for the 34 alive with `last_followup_day_2yr >= 730`; `lost to follow up` at `last_followup_day_2yr` for the 15 alive with shorter follow-up. R-BP and R-CA died at exactly day 730 and stay `death` at day 730. | `death_2yr`, `death_day_2yr`, `last_followup_day_2yr` |
| `transplant_type` | `Graft_type` 0 -> peripheral blood stem cells (61 patients); 1 -> bone marrow (13). Donors -> "none". | `Graft_type` |
| `conditioning_intensity` | `Conditioning_Regimen` 0 -> RIC (65); 1 -> MAC (9). | `Conditioning_Regimen` |
| `conditioning_tbi` | `TBI` passed through; one patient has `TBI` NA and remains NA. | `TBI` |
| `conditioning_regimen`, `conditioning_serotherapy`, `gvhd_prophylaxis`, `gvhd_prophylaxis_cni`, engraftment columns, secondary outcomes (`mucositis`, `bloodstream_infection`, `bronchiolitis_obliterans`), `nutrition` | Not recorded -> NA. | — |

### Decisions / judgement calls logged

- **M-AV grade override lives in `Parsing_metadata.qmd`, not here.** The
  TSV already carries `GVHD = 1` and `GVHD_Grade = 3` for M-AV (the
  severe grade read from the paper), so the harmonizer flows M-AV
  through the gut-triple block unchanged. If a future TSV rebuild
  reverts to the source `meta_clinical4.csv` NA, the harmonizer will
  emit `gut_gvhd_stage` NA for M-AV; add a verified test
  (`Orberg M-AV already carries GVHD_Grade=3 in the TSV (paper override)`)
  that stops the suite until the TSV is corrected.
- **M-AV `gut_gvhd_day_rel_transplant` is NA (POST override).** M-AV's
  only sample is POST, so its "upper-bound" onset day of 35 does not
  hold. `GVHD_onset_day` is already NA in the TSV from
  `Parsing_metadata.qmd`; the harmonizer's day mask to
  `gut_gvhd == 1` therefore keeps NA without an explicit override.
- **M-AN and M-AO have patient `GVHD_Grade = 1` but some samples are
  `Current_GVHD_Grade = 2`.** `Current_GVHD_Grade` is sample-level
  "active GVHD at the time of sampling" and is not harmonized (no
  sample-level GVHD column in the schema). Logged only:
  * Munich codes `Current_GVHD_Grade` as 0 or 2, never 1; Regensburg
    codes 0 / 1 / 2.
  * 6 Munich samples of patients with patient-level grade 2 carry
    `Current_GVHD_Grade = 2` more than 3 days before `GVHD_onset_day`.
- **R-BP and R-CA died at exactly day 730.** The end of observation is
  the window end for the 34 alive EOS patients, but R-BP and R-CA died
  on that exact day. They stay `death` at day 730; the coincidence is
  logged here because any 2-year competing-risks fit will see a death
  at the administrative horizon.
- **POST ("35+") samples: 23 rows across 15 patients.** `Day` =
  "35+" -> `sample_day_rel_transplant` NA and `timepoint` = "follow-up"
  (wired in at C2 2026-12-07). No change at C3.
- **Follow-up horizon for Orberg is 2 years.** `death_2yr`,
  `death_day_2yr`, `relapse_2yr`, `relapse_day_2yr`, `TRM_2yr` and
  `last_followup_day_2yr` are the authoritative outcome columns; the
  `survival_1yr_*`, `Relapse`, `Relapse_days` and `TRM_1yr` columns
  are not used.

### Verification

Ran `Rscript Merging/Metadata/Harmonization/test_harmonize_gvhd_metadata.R`
against the nine real `*_meta_qiime.tsv` files. **ALL TESTS PASSED
(0 failures), 330 checks** (304 before; 26 new covering the gut and
aGVHD triples, the agvhd / gut mirror, the death / relapse / TRM
columns, end of observation with its 25 / 34 / 15 split, LTFU patient
list, R-BP and R-CA day 730, transplant type, conditioning, and the
NA-by-design columns).

Patient-level summary:

```
74 recipient patients; 40 gut_gvhd = 1 (21 stage 1, 19 stage 3),
34 gut_gvhd = 0; 25 deaths; 16 relapses; 13 TRM; 34 EOS at day 730;
15 lost to follow up; 61 PBSC / 13 bone marrow; 9 MAC / 65 RIC;
9 conditioning_tbi = 1 / 64 = 0 / 1 NA.
```

**Workbook edits still owed.**

- `Value_Map`:
  - Orberg `GVHD` 0 -> 0, 1 -> 1 (mirrors to `agvhd` and `gut_gvhd`).
  - `GVHD_Grade` 0 -> 0, 1 -> 1, 3 -> 3, with the "severity midpoint,
    not an exact stage" caveat.
  - `GVHD_onset_day` -> `gut_gvhd_day_rel_transplant` and
    `agvhd_day_rel_transplant`, masked to `gut_gvhd == 1`.
  - `death_2yr` / `relapse_2yr` -> harmonized events; `*_day_2yr` ->
    harmonized days.
  - `TRM_2yr` == 1 -> `cause_of_death` = "transplant-related
    mortality".
  - `Graft_type` 0 -> peripheral blood stem cells, 1 -> bone marrow.
  - `Conditioning_Regimen` 0 -> RIC, 1 -> MAC.
  - `TBI` 0 -> 0, 1 -> 1.
- `Harmonization_Summary` (Orberg):
  - Outcome rows: log the mirror between the gut triple and the overall
    agvhd triple; note that `agvhd_grade` for Orberg is a GI stage.
  - Note that skin / liver / cGVHD are not recorded -> NA.
  - End-of-observation: 25 / 34 / 15 split; R-BP / R-CA day-730
    coincidence; donor rows NA.
  - Conditioning: no `conditioning_regimen`, `conditioning_serotherapy`,
    `gvhd_prophylaxis*`, engraftment, mucositis, BSI, BOS, or
    nutrition columns recorded -> NA.
  - M-AV grade override is applied in `Parsing_metadata.qmd` (not the
    harmonizer); M-AN / M-AO `Current_GVHD_Grade = 2` samples are
    logged but not emitted.
- Per-study sheet `Orberg`: fill `harmonized_name` / `harmonized_values`
  for each source column named above.

## 2026-12-07 — Jarosch outcomes and covariates (C3)

**Decision.** `harmonize_jarosch()` now fills every outcome and covariate
target column Jarosch contributes. All values are status at biopsy,
aggregated to patient level by `Jarosch2023/Metadata/Parsing_metada.qmd`
and carried on the `jarosch_meta_qiime.tsv` rows that survive the
stool-to-run mapping. The 12 unmapped rows (under the current DUMMY
mapping) stay NA for every clinical column; the 41 mapped rows receive
patient-level values. All tests that depend on the DUMMY mapping are
in a clearly labelled block that is expected to fail once the authors'
mapping replaces the TSV.

### Per-study rules

| Variable | Rule | Source columns |
|---|---|---|
| `gut_gvhd` | 1 if `clinical_GvHD_GI_max > 0` (28 of 39 patients), else 0 (11). | `clinical_GvHD_GI_max` |
| `gut_gvhd_stage` | `clinical_GvHD_GI_max` (0-4). Patient 57 takes 4 (4/4 on day 21 overrides 3/3 on day 22). | `clinical_GvHD_GI_max` |
| `gut_gvhd_day_rel_transplant` | `first_onset_bx_day` masked to `gut_gvhd == 1`. 15 of 28 gut_gvhd == 1 patients have an Onset biopsy and so a day; Course-only and Screening-only patients get NA. Upper bound on true onset (Onset biopsies are within 7 days of first symptoms). | `first_onset_bx_day` |
| `agvhd` / `agvhd_grade` / `agvhd_day_rel_transplant` | Same shape as the gut triple but on `clinical_GvHD_total_max` (31 yes / 8 no; 17 of 31 agvhd == 1 patients have an Onset biopsy). | `clinical_GvHD_total_max`, `first_onset_bx_day` |
| Skin, liver, cGVHD triples | Not recorded (all Jarosch biopsies are GI) -> NA. | — |
| `sex` | from `gender` (m/f). | `gender` |
| `transplant_type` | PBSC -> peripheral blood stem cells (33 patients); BM -> bone marrow (6). | `Stem cell source` |
| `conditioning_intensity` | RIC -> RIC (32); "Standard" -> MAC (7; undefined in the Table S1 legend, but all Standard-intensity regimens here are TBI-based). | `Intensity` |
| `conditioning_tbi` | 1 iff the source `Conditioning` contains the TBI token. | `Conditioning` |
| `conditioning_regimen` | `jarosch_tokenize_regimen()`: strip "(X Gy)" dose annotations, split on "/", expand FBM / FTM / FLAMSA per the Table S1 legend, strip TBI (kept in `conditioning_tbi`), map remaining tokens with the per-token map, dedupe and sort. New canonical tokens beyond the shared set: `bcnu`, `eto` (VP16), `amsa`, `arac`. | `Conditioning` |
| `conditioning_serotherapy` | No ATG or antibody agent recorded -> NA. | — |
| `gvhd_prophylaxis` | `PTCy/Tacro/MMF` -> `cni-mmf-ptcy` (10 patients); `CyA/MTX` -> `cni-mtx` (25); `CyA/MMF` -> `cni-mmf` (3); `CyA/Bortezomib` -> `other` (1). | `GvHD prophylaxis` |
| `gvhd_prophylaxis_cni` | Tacrolimus for `PTCy/Tacro/MMF`; cyclosporine for every `CyA/...` row (including `CyA/Bortezomib`); NA elsewhere. | `GvHD prophylaxis` |
| `anc_engraftment*`, `platelet_engraftment*`, `death`, `death_date`, `cause_of_death`, `death_day_rel_transplant`, `relapse`, `relapse_day_rel_transplant`, `end_observation_*`, `mucositis`, `bloodstream_infection`, `bronchiolitis_obliterans`, `nutrition` | Not recorded -> NA. | — |

### Decisions / judgement calls logged

- **`GvHD (Lerner) max` and binary `GvHD` are NOT harmonized.** The
  Lerner score is a histologic scale with no schema column. The
  binary `GvHD` equals `Bx Timepoint` exactly (Onset or Course = 1,
  Screening = 0) and so labels the biopsy context, not a finding.
- **Screening / Onset / clinical-grade conflicts (logged but not
  reconciled; harmonization uses the clinical grades regardless).**
  - 6 Screening-only patients have clinical GI stage 1-4 at biopsy
    (e.g. Patient 58, 4/4 on steroids).
  - 4 patients with source `GvHD` = 1 have clinical GI 0 (e.g.
    Patient 14, Onset, Lerner 3).
  - Patient 56 has Onset (sigmoid) and Course (pars descendens)
    biopsies on the same day 154; each pair is one scRNA-seq and one
    ChipCytometry biopsy with different 16S profiles.
    `Parsing_metada.qmd` resolves both to Onset.
  - Patient 60 has Onset and Screening (both sigmoid) biopsies on
    day 14; `Parsing_metada.qmd` resolves both to Onset.
- **Patient 57 takes 4/4.** Clinical grades are constant within
  patient except Patient 57, whose two Onset biopsies on days 21
  (4/4) and 22 (3/3) collapse to the patient-level max 4/4.
- **"Standard" intensity -> MAC.** All 7 "Standard"-intensity rows
  carry TBI in their `Conditioning` strings (TBI/CY2, TBI/VP16,
  TBI (8 Gy)/Flud, TBI (12 Gy)/Flud); MAC is the closest canonical
  label.
- **`CyA/Bortezomib` CNI is cyclosporine.** The `other` prophylaxis
  bucket does not strip the CNI identity: every `CyA/...` regimen
  keeps cyclosporine in `gvhd_prophylaxis_cni` per the 2026-12-03
  decision ("CNI cyclosporine for the CyA rows").
- **Mapping-agnostic tests are the source of truth.** The 362-check
  suite verifies every patient-level claim in the CLAUDE.md bullet
  against `jarosch_clinical_16s.tsv` (39 patients), independent of
  the DUMMY mapping. A separate "DUMMY mapping block" reports
  run-level counts (35 of 39 patients mapped under the current seed;
  24/11 gut, 27/8 agvhd) and is expected to change when the authors'
  mapping lands.

### Verification

Ran `Rscript Merging/Metadata/Harmonization/test_harmonize_gvhd_metadata.R`
against the nine real `*_meta_qiime.tsv` files. **ALL TESTS PASSED
(0 failures), 362 checks** (330 before; 4 new unit tests for
`jarosch_tokenize_regimen` plus 25 new end-to-end checks for the
Jarosch outcome / covariate block and the DUMMY mapping sub-block).

Biopsy-table patient-level summary:

```
39 patients, 28 gut_gvhd (11 negative), 31 agvhd (8 negative),
15 gut-positive patients with an Onset biopsy (so a day),
17 agvhd-positive patients with an Onset biopsy,
33 PBSC / 6 BM, 32 RIC / 7 "Standard" -> MAC,
10 PTCy/Tacro/MMF / 25 CyA/MTX / 3 CyA/MMF / 1 CyA/Bortezomib.
```

Under the current DUMMY mapping the harmonized output carries 35 of
these 39 patients (24 gut_gvhd, 27 agvhd, 30 PBSC / 5 BM, 28 RIC / 7
MAC, 9 PTCy / 22 CyA/MTX / 3 CyA/MMF / 1 CyA/Bortezomib).

**Workbook edits still owed.**

- `Canonical_Schema`: no new columns at this stage. Add a note to
  `conditioning_regimen` that the token set now includes `bcnu`,
  `eto` (VP16), `amsa`, `arac` for Jarosch's FBM / VP16 / FLAMSA
  regimens.
- `gvhd_prophylaxis_levels` already includes `cni-mmf-ptcy` (added
  2026-12-07). No change.
- `Value_Map` (Jarosch):
  - `clinical_GvHD_GI_max` -> gut_gvhd (binary) and gut_gvhd_stage
    (0-4).
  - `clinical_GvHD_total_max` -> agvhd (binary) and agvhd_grade
    (0-4).
  - `first_onset_bx_day` -> gut_gvhd_day_rel_transplant and
    agvhd_day_rel_transplant with event masking.
  - `Stem cell source` PBSC / BM -> transplant_type.
  - `Intensity` RIC / Standard -> RIC / MAC.
  - `Conditioning` -> `conditioning_regimen` and `conditioning_tbi`
    (per the tokenizer); note the FBM / FTM / FLAMSA expansions.
  - `GvHD prophylaxis` -> gvhd_prophylaxis and gvhd_prophylaxis_cni
    (per the case_when).
- `Harmonization_Summary` (Jarosch): new rows for the GVHD
  triples, transplant_type, conditioning block, and prophylaxis;
  flag `GvHD (Lerner) max` and binary `GvHD` as "not harmonized";
  note PROVISIONAL DUMMY mapping; note the Patient 56 / 60 label
  resolution lives in `Parsing_metada.qmd`.
- Per-study sheet `Jarosch`: fill `harmonized_name` /
  `harmonized_values` for the sources above.

## 2026-12-07 — Spindelboeck outcomes and covariates (C3)

**Decision.** `harmonize_spindelboeck()` now fills every outcome and
covariate target column the Spindelboeck TSV supplies. GVHD columns
follow the 2026-12-07 "unambiguous-parts-only" decision in
`Merging/CLAUDE.md`. `bloodstream_infection` is **left NA** for now; a
patient-level mapping draft is on the Spindelboeck prompt, awaiting
Sophie's approval before it is implemented. Everything the TSV does
not record is NA by design.

### Per-study rules

| Variable | Rule | Source columns |
|---|---|---|
| `agvhd` | `"1"` for every recipient (steroid-refractory intestinal aGVHD case series; 10 recipients, 178 samples). | — |
| `agvhd_day_rel_transplant` | `GVHD_Onset_Day`. | `GVHD_Onset_Day` |
| `agvhd_grade` | NA for every row (`GVHD_Onset_Grade` is the highest single-organ stage at onset, not an overall grade; only overall grade printed anywhere is IV at the first FMT). Sophie will fill in `Merging_Metadata.qmd`. | — |
| `gut_gvhd` | `"1"` for every recipient. | — |
| `gut_gvhd_stage` | NA (`gut_gvhd_grade` is the lower GI stage at the first FMT, not at onset). Sophie. | — |
| `gut_gvhd_day_rel_transplant` | NA (`lower_gut_gvhd_day` ignores upper-gut onset, e.g. patient C upper-gut day 19 vs lower-gut day 22; and "gut" harmonizes upper + lower GI per the Liu convention). Sophie. | — |
| Skin and liver triples | NA (`GVHD_Onset_Organ` only names organs at onset, so absence is not a documented negative). Sophie. | — |
| `cgvhd` triple | Not recorded -> NA. | — |
| `death` | Source `death` (8 deceased, 2 survivors G and H). | `death` |
| `death_day_rel_transplant` | `death_day` masked to `death == 1`. | `death_day` |
| `death_date` | NA (no calendar dates in the TSV). | — |
| `cause_of_death` | Clean short clinical labels in the source; mapped to standardized forms: `Adenovirus MOF` -> "adenovirus multi-organ failure"; `cerebral infarction` -> "cerebral infarction"; `GVHD` -> "graft-versus-host disease"; `septicemia` -> "sepsis". | `cause_of_death` |
| `end_observation_reason` / `end_observation_day_rel_transplant` | 8 deceased: `"death"` at `death_day`. Survivors G (day 305, last stool `aGvHD_d123-post-FMT5`) and H (day 594, last stool `aGvHD_d69-post-FMT5`): `"last observation"`. Both are conservative lower bounds; true follow-up ran through 2019-12-31 (Methods), and Fig. 2a shows censoring ticks at ~545 and ~614 days after the first FMT, but those cannot be assigned to G or H. | `death`, `death_day`, (patient IDs G and H) |
| `gvhd_prophylaxis` / `gvhd_prophylaxis_cni` | `CsA, MMF` -> `cni-mmf` / cyclosporine (8 patients); `CsA, MTX` -> `cni-mtx` / cyclosporine (G); patient E (source `Cyclo, CsA, MMF; Cyclo, Tacrolimus, MMF`, two regimens for two allogeneic HSCTs, day 0 is the second HSCT) -> `cni-mmf-ptcy` / tacrolimus from the second regimen. Match-on-"Tacrolimus" captures patient E only. | `GVHD prophylaxis` |
| `relapse` triple | Not recorded -> NA. | — |
| `transplant_type` | Not in the TSV (`Donor match` is HLA matching, not graft type) -> NA for every recipient; donor rows "none" via to_schema (already set at C2). | — |
| `conditioning_intensity` / `conditioning_regimen` / `conditioning_tbi` / `conditioning_serotherapy` | Not recorded -> NA. | — |
| `anc_engraftment` / `platelet_engraftment` (+ days) | Not recorded -> NA. | — |
| `mucositis`, `bronchiolitis_obliterans`, `nutrition` | Not recorded -> NA. | — |
| `bloodstream_infection` | **Pending Sophie approval 2026-12-07.** Draft mapping from the free-text `Infection` column (patient-level, one string per patient; Liu's "bloodstream site must be named" precedent): A **1** (Bacteremia + CRBSI + Neutropenic sepsis with organisms), B 0, C 0, D 0, E 0 (viremia / respiratory; Liu precedent), F 0, G 0 (`none` after qmd fix), H 0, I **1** (named Bacteremia), J 0. Totals 2 BSI / 8 non-BSI. **Not emitted** until approved; harmonizer currently returns NA for every row. Log that `Infection` only covers events after the first FMT (not HSCT → FMT1). | `Infection` |

### Judgement calls logged

- **Patient E second-HSCT evidence (2026-12-03, re-logged here).** Supp.
  Table 1 lists two stem cell donors ("1. female HID; 2. male HID") and
  two GVHD prophylaxis regimens ("1. Cyclo, CsA, MMF; 2. Cyclo,
  Tacrolimus, MMF") for E. In Supp. Fig. 2, E's tacrolimus and MMF start
  about day +5 with no cyclosporine — the second regimen. Every E day
  is relative to the second HSCT. The paper never states this in
  words. Captured in the harmonizer: patient E's prophylaxis string
  contains "Tacrolimus", the match drives `cni-mmf-ptcy` (Cyclo = PTCy)
  with CNI tacrolimus; days are used as recorded in the TSV.
- **FMT-day corrections live in `Parsing_metadata.qmd`.** Supp. Table 1
  days win where printed; Supp. Fig. 2 only for intermediate FMTs the
  table omits. `patient_fmts` in the qmd corrected (2026-12-03):
  E FMT2 60 -> 66; H FMT5 518 -> 525; J FMT2 111 -> 109; I whole
  series +14 (35/42/49/55/65). Affects 34 patient samples. The TSV
  carries the corrected days when Sophie re-runs the qmd; until then
  this harmonizer uses whatever the current TSV carries.
- **Donor-row rule (unchanged from C2).** 28 donor runs (14 specimens
  in duplicate). Linked donors key on `<Patient>-donor-<fmt_cycle>`;
  unlinked (cases 40, 50) on `donor-1` / `donor-2`. Recipient
  covariates and outcomes NA, `disease` and `transplant_type` "none",
  `sample_day_rel_transplant` NA, `timepoint` "pre-conditioning".
  The TSV already carries NA for sex / age / diagnosis / Infection /
  death on donor rows; the harmonizer's donor masks keep that intact.
- **"last observation" lower bound.** G day 305 and H day 594 are each
  patient's last stool sample day, not the true censoring date. True
  follow-up ran through 2019-12-31 (Methods), and Fig. 2a shows
  censoring ticks at ~545 and ~614 days after the first FMT — but
  those cannot be assigned to G or H from the paper.
- **Earlier discharge days discarded.** G day 215 and H day 564 are
  hospital discharge dates from the "Clinical response" cell in Supp.
  Table 1, not end of follow-up; both patients have later stool
  samples in the TSV.
- **`cause_of_death` normalization.** The 4 distinct source values are
  short clean clinical labels; mapped per the per-study rules above
  (GVHD -> graft-versus-host disease; septicemia -> sepsis; MOF ->
  multi-organ failure). No further judgement needed.
- **`bloodstream_infection` NOT emitted today.** Draft mapping above
  is pending Sophie approval; harmonizer returns NA. `Infection`
  window starts at FMT1 (not HSCT), so infections between HSCT and
  FMT1 are not captured.

### Verification

Ran `Rscript Merging/Metadata/Harmonization/test_harmonize_gvhd_metadata.R`
against the nine real `*_meta_qiime.tsv` files. **ALL TESTS PASSED
(0 failures), 384 checks** (362 before; 22 new covering donor-row
NAs, the unambiguous GVHD parts, the left-NA GVHD columns, death /
cause_of_death / end_observation incl. G/H last-observation days,
gvhd_prophylaxis + CNI incl. patient E, and the NA-by-design
columns incl. BSI pending approval).

Per-patient summary:

```
10 recipients; agvhd and gut_gvhd 1 for every sample; 8 deceased
(177 / 148 / 119 / 173 / 99 / 362 / 91 / 165 days) with
cause_of_death = graft-versus-host disease (5) / adenovirus
multi-organ failure (1) / cerebral infarction (1) / sepsis (1);
2 survivors (G day 305, H day 594) reason "last observation";
gvhd_prophylaxis cni-mmf 8 / cni-mtx 1 (G) / cni-mmf-ptcy 1 (E);
cyclosporine 9 / tacrolimus 1 (E).
```

**Workbook edits still owed.**

- `Value_Map` (Spindelboeck):
  - `GVHD_Onset_Day` -> agvhd_day_rel_transplant.
  - `death` / `death_day` -> death / death_day_rel_transplant.
  - `cause_of_death`: GVHD -> graft-versus-host disease; septicemia ->
    sepsis; Adenovirus MOF -> adenovirus multi-organ failure;
    cerebral infarction -> cerebral infarction.
  - `GVHD prophylaxis`: CsA, MMF -> cni-mmf / cyclosporine; CsA, MTX ->
    cni-mtx / cyclosporine; Cyclo, CsA, MMF; Cyclo, Tacrolimus, MMF
    (patient E) -> cni-mmf-ptcy / tacrolimus.
  - End-of-observation rules per patient: 8 deceased "death" at
    death_day; G 305 "last observation"; H 594 "last observation".
- `Harmonization_Summary` (Spindelboeck):
  - GVHD block: "every recipient is 1; only `agvhd_day_rel_transplant`
    filled from `GVHD_Onset_Day`; `agvhd_grade`, `gut_gvhd_stage`,
    `gut_gvhd_day_rel_transplant` and the skin / liver triples are
    left NA for Sophie in `Merging_Metadata.qmd` because the source
    columns either refer to onset-only organs, first-FMT grades, or
    lower-gut only." Add the patient C upper-gut vs lower-gut example.
  - End-of-observation: 8 deaths; G and H "last observation"
    (conservative lower bound; true follow-up ran to 2019-12-31).
  - `transplant_type`, all four conditioning columns, engraftment
    columns, mucositis / BOS / nutrition: not recorded -> NA.
  - `bloodstream_infection`: PENDING Sophie approval (2026-12-07
    draft); NA for now.
- Per-study sheet `Spindelboeck`: fill `harmonized_name` /
  `harmonized_values` for the sources above.

---

## 2026-12-31 — Spindelboeck approximate sample days, manual exclusion of patient H

**Decision.** Two new target columns. `sample_day_rel_transplant_approx`
(days, relative to transplant) is filled only where the source has no exact
day, so a non-NA value always means approximate. `manual_exclude` is `1` for
every sample of a patient listed in `manual_exclusions`, `0` otherwise, and
`Merging_Metadata.qmd` folds it into `exclude`.

**Why.** All 37 retained (`exclude == FALSE`) Spindelboeck samples precede the
first FMT, and the deposit gives those only a "<N" bound, so none had a day.
Patient H is excluded by Sophie because the timeline (aGVHD onset day 465,
first FMT day 487) is so different from any other patient's.

### Per-study rules

| Study | Rule | Source columns |
|---|---|---|
| Spindelboeck, pre-treatment (20 runs) | Day read off Fig. 1, first point of the observed-species line: A 27, B 45, C 75, D 31, E 40, F 130, G 137, H 468, I 20, J 72 | `Time_approx` |
| Spindelboeck, pre-FMT1 (17 runs) | Day of the first FMT | `Time_approx` |
| Spindelboeck, patient H | `manual_exclude` = 1 (22 recipient runs) | `Patient` |
| Every other study | approx NA; `manual_exclude` 0 | none |

### Decisions taken along the way

- **Accuracy about +/- 2 days.** Fig. 1 was measured against its own axis ticks.
  Where the same line has a recorded day it agrees (A day 40, E day 54), except
  F, whose panel runs about 2 days late (150 drawn, 148 recorded). F was left at
  130; every plausible value is follow-up.
- **That the first two points are the pre-treatment and pre-FMT1 samples is an
  inference** from their order and position; the paper does not label them.
- **Patient I keeps the +14 correction (Sophie, 2026-12-31).** Fig. 1 draws the
  sample at day 6; 6 + 14 = 20, after I's recorded onset on day 18. This moves
  I's two pre-treatment runs from "follow-up" to "engraftment". Day 21 would be
  "follow-up", so the label is within the reading error of the boundary.
- **Timepoint for "<N" rows** now comes from the approximate day where there is
  one. Only I's two runs change. This replaces the 2026-12-07 rule that every
  "<N" row is "follow-up" by design. The 49 rows for pre-FMT2 and later have no
  approximate day, stay "follow-up", and are excluded anyway.
- **`sample_day_rel_transplant` is unchanged** (still NA for "<N" rows), so the
  `_current` GVHD outcomes are unchanged.
- **`read_tsv()` needs `guess_max = Inf`** for `merged_metadata.tsv`. The approx
  column is NA for the first 1000 rows, so it is otherwise guessed logical and
  all 37 values are lost. Set in `Functions/build_phyloseq.R` and in
  `Merging_Metadata.qmd`.

### Verification

`test_harmonize_gvhd_metadata.R` against the nine real files: ALL TESTS PASSED.
Rebuilding `merged_metadata.tsv` changes, apart from the two new columns, only
H's 4 retained runs (`exclude` FALSE to TRUE, `followup_cohort` 1 to 0) and I's
2 pre-treatment runs (`timepoint`). Retained Spindelboeck: 33 runs, 9 patients.

**Workbook edits still owed.**

- `Canonical_Schema`, `Coverage`: rows for `sample_day_rel_transplant_approx`
  and `manual_exclude`.
- `Value_Map` (Spindelboeck): `Time_approx` -> `sample_day_rel_transplant_approx`;
  replace the "<N" -> "follow-up" rule for `timepoint`.
- Per-study sheet `Spindelboeck`: new row for `Time_approx`.
