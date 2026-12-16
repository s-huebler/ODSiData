# GVHD outcome source inventory

Read-only inventory of acute-GVHD data sources across the nine harmonized studies,
built for the planned 16-column addition:

- **Patient-level "ever"** (8): any_agvhd_ever, any_severe_agvhd_ever,
  any_gut_agvhd_ever, severe_gut_agvhd_ever, any_skin_agvhd_ever,
  severe_skin_agvhd_ever, any_liver_agvhd_ever, severe_liver_agvhd_ever.
- **Sample-level "current"** (8): same eight ending in `_current`, meaning GVHD
  active on the day the stool sample was collected.

"Severe" generally means organ stage >= 3, or overall grade III-IV; confirmed
per study where the paper is explicit.

Counts in each study's "Harmonized output" table are patients (unique `person`
with `sample_source == "patient"`) unless the label says samples. Day ranges
are from the harmonized columns (`sample_day_rel_transplant` for samples,
`<outcome>_day_rel_transplant` for events). Everything was recomputed by
sourcing `Merging/Metadata/Harmonization/harmonize_gvhd_metadata.R` and calling
`harmonize_all()` the same way `Merging/Metadata/Merging_Metadata.qmd` does.
The DUMMY Jarosch stool-to-run mapping is still in place; Jarosch clinical
values are PROVISIONAL and marked as such.

---

## Cohort sizes (harmonized)

| Study         | Samples | Patient samples | Patient persons |
|---------------|---------|-----------------|-----------------|
| Artacho       | 172     | 172             | 105             |
| DAmico        | 104     | 104             | 20              |
| Fujimoto      | 315     | 315             | 46 (= 45 people, 011a+011b are one person's two transplants) |
| Ingham        | 97      | 96              | 30              |
| Jarosch       | 53      | 53              | 36 patient persons tracked (39 in the clinical table; 12 of 53 runs are unmapped under DUMMY, so clinical columns are NA for them; the 36 reflects the subset currently mapped) |
| Liu           | 79      | 57              | 57              |
| Orberg        | 269     | 267             | 74              |
| Spindelboeck  | 206     | 178             | 10              |
| Vallet        | 118     | 118             | 50              |

---

## Artacho (Artacho2024)

Paper: Artacho et al. 2024, "Multimodal analysis identifies microbiome changes
linked to stem cell transplantation-associated diseases" (paper skill
`artacho2024-paper`).

### Harmonized output (patient-level, N = 105)

| Column | Distribution / range |
|---|---|
| `agvhd` | 1: 57, 0: 48, NA: 0 |
| `agvhd_grade` | 0: 48, 1: 10, 2: 31, 3: 10, 4: 6 (Glucksberg-style, per Rowlings IBMTR citation; 101/105 match a stage-rule Glucksberg composite) |
| `gut_gvhd` | 1: 36, 0: 69, NA: 0 — **LGI only** (source col `LGI_GVHD_grade`); upper gut is NOT captured |
| `gut_gvhd_stage` | 0,1,2,3,4; present for all 105 |
| `gut_gvhd_day_rel_transplant` | ALL NA — paper records no onset day |
| `skin_gvhd` | 1: 50, 0: 55 |
| `skin_gvhd_stage` | 0,1,2,3; all 105 |
| `skin_gvhd_day_rel_transplant` | ALL NA |
| `liver_gvhd` | 1: 10, 0: 95 |
| `liver_gvhd_stage` | 0,1,2,3,4; all 105 |
| `liver_gvhd_day_rel_transplant` | ALL NA |
| `agvhd_day_rel_transplant` | ALL NA for all 57 aGVHD-positive patients |

**Sample timing** (N = 172 samples): `sample_day_rel_transplant` present for
172/172; range -12 to +17; median -1. Timepoint distribution: pre-conditioning
8, conditioning 74, transplant 22, pre-engraftment 16, engraftment 52. **No
sample lies in the follow-up window (day >= 21).** Every sample precedes
aGVHD onset (paper Results: "All samples were collected before GVHD
development"). This cripples sample-level `_current` outcomes.

What `_stage` really encodes here: true per-organ stages at some unspecified
time (dictionary says "peak", but the paper never pins the timing; Fujimoto
audit for comparison has it clearly as max). The paper calls the grades "the
future aGVHD outcome".

### Raw columns not used by the harmonizer

| Column | Level | Values | Note |
|---|---|---|---|
| `GvHD_onset` | patient | (TSV only has 1 NA for Ingham; Artacho's TSV does not carry `GvHD_onset`) | N/A for Artacho |
| `Timepoint_Class` | sample | `pre` / `post` labels (105 pre, 68 post 16S rows) | encoded in the harmonized `sample.pre`/`sample.post` indirectly; numeric `Timepoint` is finer |
| `sample.pre`, `sample.post` | patient-sample pair | signed days per patient | These ARE the day the sample was taken; the harmonizer uses the combined `Timepoint`. Nothing new. |
| `Omic.analysis.pre`, `Omic.analysis.post` | patient | `A` / `A.S.M` / `A..M` etc. (Table S1 footnote g: A = 16S, S = shotgun, M = metabolomics) | not an outcome |
| `Donor_Type`, `Tranplant_Type` | patient | 105/105 agree with their decoded source cols; not an outcome | |

No GVHD-related columns outside the four `*_grade` the harmonizer already
reads. No onset date, no resolution date, no per-sample GVHD status, no
cGVHD anywhere in the source.

### Paper (artacho2024-paper)

- **Grading system**: "standard criteria" citing Rowlings 1997, the IBMTR
  severity index vs Glucksberg. The data are internally consistent with
  Glucksberg staging (Artacho paper audit finding 4). Grades I-IV.
- **Follow-up window**: not stated; only the LGI stage and overall grade are
  given, with no time-to-event. No "resolution" or "end of GVHD" date.
- **Onset days**: none anywhere, overall or per organ. Paper audit Artacho,
  "Checked, no issue": "All *_day_rel_transplant GVHD columns NA: correct,
  no onset date in source; the paper confirms all samples precede GVHD
  onset."
- **Active-on-sample-day signal**: NONE. All samples are pre-GVHD by design.

### Usable for

- any_agvhd_ever: **available**, source Table S1 column `GVHD_grade` > 0 via
  harmonized `agvhd` (105 patients coded).
- any_severe_agvhd_ever: **available**, source Table S1 `GVHD_grade` >= 3
  (via harmonized `agvhd_grade`; 16 of 105 patients at grade III-IV).
- any_gut_agvhd_ever: **partial** — covers LGI only (36/105 patients from
  `LGI_GVHD_grade` > 0). Upper-GI involvement not captured.
- severe_gut_agvhd_ever: **partial** — `gut_gvhd_stage >= 3` from
  `LGI_GVHD_grade`; LGI only.
- any_skin_agvhd_ever: **available** — Table S1 `skin_gvhd_grade` > 0 (50/105).
- severe_skin_agvhd_ever: **available** — stage 3 patients exist; max stage
  in source is 3 (no 4).
- any_liver_agvhd_ever: **available** — Table S1 `liver_GVHD_grade` > 0 (10/105).
- severe_liver_agvhd_ever: **available** — stage >= 3 patients exist in source.
- any_*_current and severe_*_current (all 8): **none** — no onset day in
  source; also every sample is pre-GVHD by design.

---

## DAmico (DAmico2019)

Paper: D'Amico et al. 2019, Nutrients (paper skill `damico2019-paper`).

### Harmonized output (patient-level, N = 20)

| Column | Distribution / range |
|---|---|
| `agvhd` | 1: 10, 0: 10 |
| `agvhd_grade` | ALL NA — no overall composite grade in the source |
| `gut_gvhd` | 1: 7, 0: 13 |
| `gut_gvhd_stage` | 0,1,2,3,4; all 20 |
| `gut_gvhd_day_rel_transplant` | masked by event; 7 events, days 14..60 (median 28) |
| `skin_gvhd` | 1: 8, 0: 12 |
| `skin_gvhd_stage` | 0,1,2,3; all 20 |
| `skin_gvhd_day_rel_transplant` | masked by event; 8 events, days 14..60 (median 22) |
| `liver_gvhd` | 1: 3, 0: 17 |
| `liver_gvhd_stage` | 0,1,2,3; all 20 |
| `liver_gvhd_day_rel_transplant` | masked; 3 events, days 18..24 (median 21) |
| `agvhd_day_rel_transplant` | 10/10 events, days 14..60 (median 22.5) |

**Sample timing** (N = 104): all with days; range -15 to 120; median 29.5.
Timepoint bins: pre-conditioning 8, conditioning 11, transplant 1,
pre-engraftment 2, engraftment 8, follow-up 74. **Follow-up samples exist**,
which is critical for `_current` outcomes.

What `_stage` really encodes: per-organ stages from Table S2's "+" marks (per
organ, 0..4). Source column `gvhd_day` holds a single aGVHD onset day used for
every involved organ (paper audit DAmico "Checked, no issue").

### Raw columns not used by the harmonizer

| Column | Level | Values | Note |
|---|---|---|---|
| `gvhd_steroid_resistant` | patient | yes/no | steroid-refractory status; NOT a time-to-event and not fed into harmonizer. Potentially useful to grade severity. |
| `Outcome_at_100` | patient | `a` / `d` | 100-day vital status; already fed into `death`, not a GVHD column |
| `BSI` | patient | free-text organism + `(+<day>)` tag | BSI with day; used for `bloodstream_infection` |

No per-organ resolution day, no per-sample GVHD status, no cGVHD at all. **Only one onset day exists per patient**, shared across every involved organ (paper audit DAmico "Checked, no issue": "A single shared onset day across organs is the source's resolution"). The paper does not say whether `_grade` cells (`+`, `++`, `+++`) are stages at onset or maximum (audit finding 11).

### Paper (damico2019-paper)

- **Grading system**: not named; per-organ stages with "+" marks, and overall
  outcome derived.
- **Follow-up window**: clinical outcomes through day +100; sampling runs to
  day +120 (DAmico paper audit, finding 3).
- **Onset days**: one overall onset day per patient (Table S2 "aGvHD day");
  no per-organ breakdown.
- **Active-on-sample-day signal**: **partial**. If the per-organ stages are a
  maximum over the GVHD course (paper does not say), the latest-sample pass
  is unclear. No resolution date; no per-sample GVHD status.

### Usable for

- any_agvhd_ever: **available** — Table S2 any-organ `+`; 10/20.
- any_severe_agvhd_ever: **partial** — the source has per-organ stages (max
  stage 4 for P5's gut) but NO overall composite grade; a stage-only
  Glucksberg composite was proposed in Audit finding 12 (I: P9; II: E2, E10,
  P3, P10; III: E1, E6, E9, P8; IV: P5) but not implemented. `agvhd_grade`
  is NA for all 20 patients in the harmonized output.
- any_gut_agvhd_ever: **available** — Table S2 `gut_gvhd_grade` > 0 (7/20).
- severe_gut_agvhd_ever: **available** — `gut_gvhd_stage >= 3` from Table S2.
- any_skin_agvhd_ever: **available** — `Skin_gvhd_grade` > 0 (8/20).
- severe_skin_agvhd_ever: **available** — `Skin_gvhd_grade` max is 3; one
  patient (P5) has skin 3 per Table S2.
- any_liver_agvhd_ever: **available** — `liver_gvhd_grade` > 0 (3/20).
- severe_liver_agvhd_ever: **available** — `liver_gvhd_grade >= 3` (one
  patient at 3 per Table S2).
- any_agvhd_current: **partial** — can be computed as
  `sample_day >= gvhd_day` but ambiguous for after resolution (not recorded).
- any_gut_agvhd_current, any_skin_agvhd_current, any_liver_agvhd_current:
  **partial** — same construction; limited to a single shared onset day per
  patient. **severe_**_current are correspondingly **partial** with the same
  stage caveat as _ever (same stage column for all onset-after samples).

---

## Fujimoto (Fujimoto2024)

Paper: Fujimoto et al. 2024, "An enterococcal phage-derived enzyme suppresses
graft-versus-host disease" (paper skill `fujimoto2024-paper`).

### Harmonized output (patient-level, N = 46)

| Column | Distribution / range |
|---|---|
| `agvhd` | 1: 21, 0: 25 |
| `agvhd_grade` | 0 for 25 (via to_schema NA? — in harmonized output 25 are NA because grade is NA for AGVHD = 0 patients); for aGVHD+: I: 4, II: 7, III: 9, IV: 1 (Max grade from Supp. Table 2) |
| `gut_gvhd` | 1: 14, 0: 32 |
| `gut_gvhd_stage` | 0,1,2,3 (max stage per Supp. Table 2; AGVHD=0 patients coerced to 0) |
| `gut_gvhd_day_rel_transplant` | 14/14 events, days 3..33 (median 11) — the OVERALL onset day, not a gut-onset day |
| `skin_gvhd` | 1: 14, 0: 32 |
| `skin_gvhd_stage` | 0,1,2,3 (max stage per Supp. Table 2) |
| `skin_gvhd_day_rel_transplant` | 14/14 events, days 2..44 (median 15); overall onset, not skin onset |
| `liver_gvhd` | 1: 2, 0: 44 |
| `liver_gvhd_stage` | 0,3,4 (max stage; 034 liver 3, 048 liver 4) |
| `liver_gvhd_day_rel_transplant` | 2/2 events, days 3 and 9 (median 6); overall onset, not liver onset |
| `agvhd_day_rel_transplant` | 21/21 events, days 2..44 (median 13) |

**Sample timing** (N = 315): days present for 269/315 (46 "pre" samples have
day NA). Range 0..98; median 28. Timepoint: pre-conditioning 46,
transplant 38, pre-engraftment 34, engraftment 30, follow-up 167. **Many
follow-up samples**.

What `_stage` really encodes: MAXIMUM organ stages across the aGVHD course
(Supp. Table 2 "Organ involvement (Max stage)"). Grade is Max grade. Supp.
Table 2's "Onset" and "Max" day columns differ in 15 of 21 aGVHD patients
(e.g. Patient 027 Onset day 14, Max day 41; Patient 015 Onset day 33, Max
day 34). The harmonizer uses Onset day for every organ; the Max day is
discarded.

Known subtleties:

- Patients 011 (first transplant, 8 samples; now ID 011a) and 032 (second
  transplant, 7 samples; now 011b) are the same human; two `person` values.
- Patient 045 is Max grade II but gut stage 3 (authors' inconsistency, kept
  as published).

### Raw columns not used by the harmonizer

| Column | Level | Values | Note |
|---|---|---|---|
| `Baseline1`, `Baseline2` | sample | indicator for `Timepoint == pre` / `day0` | not an outcome |
| `AGVHD_Treatment` | patient | `mPSL`, `mPSL+MSC`, `mPSL+MSC+ATG`, `topical steroid` | rescue therapy post-aGVHD; a severity proxy but not a stage |
| `AGVHD_ Response` | patient | `CR`, `NC after all treatments`, etc. | if severity needs to be refined, non-CR suggests worse disease |
| `Enterococcus_Dom`, `Cytolysin_Positivity` | patient | yes/no | not GVHD |
| `AGVHD_Skin_MaxStage`, `AGVHD_Liver_MaxStage`, `AGVHD_Gut_MaxStage` | patient | 0..4 | **USED** by harmonizer into `*_gvhd_stage` (added 2026-12-07); listed only to flag that Supp. Table 2 also prints a **Max day** column that is NOT in the TSV. |
| Supp. Table 2 "Max" day | patient | day N | **Not in the TSV** but available in `Raw_metadata/fujimoto2024_supp_table2_p15.csv` and `_p16.csv`. Would give max-stage day per patient, helpful bound on "still active" windows. |

### Paper (fujimoto2024-paper)

- **Grading system**: not named in the paper; data agree with Glucksberg /
  MAGIC for 20 of 21 aGVHD patients (patient 045 inconsistent).
- **Follow-up window**: stool-sampling runs to day 98 ± 3 or hospital
  discharge (Methods). aGVHD ascertainment window not stated; observed
  onsets span day 2 to day 44 (paper audit Fujimoto finding 9).
- **Onset days**: overall onset per patient (Supp. Table 2 "Onset"). Max day
  also recorded per patient but NOT in the TSV. No per-organ onset day.
- **Active-on-sample-day signal**: **partial**. Treatment/response columns
  give indirect evidence of duration, but no resolution date and no per-
  sample status column.

### Usable for

- any_agvhd_ever: **available** — Supp. Table 2 `AGVHD` (21/46).
- any_severe_agvhd_ever: **available** — Supp. Table 2 "Max grade" >= III
  (10/21 patients: Max grade III: 9, IV: 1).
- any_gut_agvhd_ever: **available** — Supp. Table 2 "Gut Max stage" > 0 (14).
- severe_gut_agvhd_ever: **available** — Supp. Table 2 "Gut Max stage" >= 3.
- any_skin_agvhd_ever: **available** — Supp. Table 2 "Skin Max stage" > 0.
- severe_skin_agvhd_ever: **available** — Supp. Table 2 "Skin Max stage" >= 3.
- any_liver_agvhd_ever: **available** — Supp. Table 2 "Liver Max stage" > 0 (2).
- severe_liver_agvhd_ever: **available** — Supp. Table 2 "Liver Max stage" >= 3.
- any_*_current: **partial** — can key on `sample_day >= overall_onset` for
  the overall and the three organs (onset day is shared across organs,
  which may inflate organ-current counts; organ "Onset" is not recorded
  and each organ may have become involved after the overall onset day).
- severe_*_current: **partial** — the Max day in Supp. Table 2 pages
  (`Raw_metadata/fujimoto2024_supp_table2_p15.csv` and `_p16.csv`) column
  "Max" would let `_current` conservatively mean
  `sample_day in [Onset, Max]`, but severity before Max is unknown.

---

## Ingham (Ingham2019)

Paper: Ingham et al. 2019, "Specific gut microbiome members are associated with
distinct immune markers in pediatric allogeneic hematopoietic stem cell
transplantation" (paper skill `ingham2019-paper`).

### Harmonized output (patient-level, N = 30 patients + 1 extraction control)

| Column | Distribution / range |
|---|---|
| `agvhd` | 1: 15, 0: 15 |
| `agvhd_grade` | 0: 15, 1: 7, 2: 6, 3: 1, 4: 1 |
| `gut_gvhd`, `skin_gvhd`, `liver_gvhd` | ALL NA for all 30 patients — Ingham is an "overall-only" study with no organ breakdown |
| `*_gvhd_stage`, `*_gvhd_day_rel_transplant` | ALL NA for every organ |
| `agvhd_day_rel_transplant` | 15/15 events, days 9..46 (median 19); from `agvhd_date - transplant_date` |
| `cgvhd` | ALL NA for every Ingham patient (decided 2026-12-03: source `cgvhd` constant 0 but Table S1 says 5 of 30 developed cGVHD; source unreliable) |

**Sample timing** (N = 97 = 96 patient + 1 blank control): days present for
96/97; range -33..36; median 9.5. Timepoint: pre-conditioning 12,
conditioning 5, transplant 11, pre-engraftment 25, engraftment 16,
follow-up 27, NA 1 (control). **Some follow-up samples.**

What `_stage` really encodes for `agvhd_grade`: Glucksberg overall grade from
registry.

### Raw columns not used by the harmonizer

| Column | Level | Values | Note |
|---|---|---|---|
| `GvHD_onset` | sample/patient | NA for all 96 patient rows | documented but never populated |
| `Was.graft.manipulated.for.GVHD.prophylaxis` | patient | constant 0 | not useful |
| `cgvhd` | patient | constant 0 | not harmonized; source unreliable per paper audit Ingham finding 1; Table S1 reports cGVHD in 5/30 and Fig. 6 legend names P24 cGVHD on day +187 (yet coded 0 in source) |

The source has NO per-organ aGVHD, no onset by organ, no resolution date, no
per-sample GVHD indicator. Fig. 6 of the paper draws the patient-level
timeline and shows aGVHD onset and resolution ticks for the 6 patients
plotted there, but these are not in the TSV. Specifically Fig. 6 legend
notes:
- P24: developed cGVHD on day +187, died day +784 from graft rejection
  after re-transplantation.
- P30: died day +192 after relapse on day +77.

### Paper (ingham2019-paper)

- **Grading system**: registry data; paper gives grades 0..IV with
  "no or mild (0-I)" / "moderate to severe (II-IV)" but does not name a
  grading system (paper audit Ingham finding 12).
- **Follow-up window**: "Chronic GvHD within 24 months" is a Table S1
  column; administrative censoring on 2016-10-06 for all 30 patients
  (paper audit Ingham "Checked, no issue").
- **Onset days**: overall onset date (`agvhd_date`, parseable); no per-organ
  breakdown in paper or TSV.
- **Active-on-sample-day signal**: NONE. The paper reports only ever/never
  outcomes plus a single onset date. No resolution date in the TSV or paper.

### Usable for

- any_agvhd_ever: **available** — source `agvhd` (15/30).
- any_severe_agvhd_ever: **available** — `agvhd_grade >= 3` (2/30: P24 and
  one other; harmonized counts 3+4 are 1 each).
- any_gut_agvhd_ever: **none** — organ breakdown not recorded.
- severe_gut_agvhd_ever: **none**.
- any_skin_agvhd_ever: **none**.
- severe_skin_agvhd_ever: **none**.
- any_liver_agvhd_ever: **none**.
- severe_liver_agvhd_ever: **none**.
- any_agvhd_current: **partial** — can key on `sample_day >= agvhd_day`,
  but no resolution date, so post-onset samples cannot be split "active"
  vs "resolved".
- any_severe_agvhd_current: **partial** — same as above, with the single
  severity grade constant per patient.
- All organ _current: **none**.

---

## Liu (Liu2017)

Paper: Liu et al. 2017, "Associations between acute gastrointestinal GvHD and
the baseline gut microbiota of allogeneic hematopoietic stem cell transplant
recipients and donors" (paper skill `liu2017-paper`).

### Harmonized output (patient-level, N = 57 patients + 22 donors)

| Column | Distribution / range |
|---|---|
| `agvhd` | 1: 30, 0: 27 (recipients; donors NA) |
| `agvhd_grade` | 0: 27, 1: 5, 2: 13, 3: 2, 4: 1, NA: 9 (9 recipients have `agvhd_severity` = "yes" or "suspected", ungraded) |
| `gut_gvhd` | 1: 19, 0: 38 — from `agvhd_organ` containing "gut" or "upper gut" (upper+lower combined per decision log) |
| `gut_gvhd_stage` | **Overall grade copied**, not an organ stage; values 1..4 (gvhd_stage_note) |
| `gut_gvhd_day_rel_transplant` | 19/19 gut events, days 27..112 (median 54) |
| `skin_gvhd` | 1: 13, 0: 44 |
| `skin_gvhd_stage` | overall grade copied; values 1..3 |
| `skin_gvhd_day_rel_transplant` | 12/13 events, days 22..123 (median 44.5) |
| `liver_gvhd` | 1: 3, 0: 54 |
| `liver_gvhd_stage` | overall grade copied; values: 1 for all 3 |
| `liver_gvhd_day_rel_transplant` | 3/3 events, days 28..54 (median 51) |
| `agvhd_day_rel_transplant` | 29/30 events (one is NA — patient with `agvhd_organ` = skin,oral, time_to_agvhd NA, time_to_cgvhd 131; kept NA); days 22..123 |

**CRITICAL subtlety**: Liu's `_stage` columns hold the **OVERALL grade**, not
the organ stage. The gvhd_stage_note is explicit about this. For severity
grading per organ, Liu is **NOT reliable at the organ level**.

**Sample timing** (N = 79): day NA for ALL. Liu samples only ONE per subject
before conditioning. Every row is `timepoint = "pre-conditioning"` by design
override. No follow-up samples at all.

### Raw columns not used by the harmonizer

| Column | Level | Values | Note |
|---|---|---|---|
| `agvhd_gut` | patient | yes/no (19 yes among recipients) | **Primary outcome of the paper**: "acute gastrointestinal GvHD (agGvHD)". Equals the derived `gut_gvhd` (upper+lower combined per org list). |
| `time_to_cgvhd` | patient | number | DUPLICATES `time_to_agvhd` in 78/79 rows (paper audit Liu finding 6 and decision log); UNUSABLE as a chronic onset day |
| `cgvhd_severity` | patient | `Stage 1`/`Stage 2`/`Stage 3` for 19 recipients; blank for 38 | not aGVHD |
| `infection_prior_to_transplant`, `infection_details` | patient | yes/no + strings | the paper's pre-baseline infection history (30 days before baseline); does NOT fit a "current" outcome |

No per-sample GVHD status, no resolution day, no organ onset day, no per-
organ severity — only an overall grade and single shared onset day applied
to every involved organ.

### Paper (liu2017-paper)

- **Grading system**: IBMTR severity index (paper's citation) with Roman
  numeral I-IV grades reported; the audit (Liu finding 14) reconciles
  Table 1's "Grade 1-2" and "Grade 3-5" bins with the data.
- **Follow-up window**: minimum follow-up at day +100 (paper audit Liu
  finding 2); `right_censor_time` mean 200.9 days.
- **Onset days**: overall `time_to_agvhd`; no per-organ breakdown.
- **Active-on-sample-day signal**: NONE — every sample is pre-conditioning,
  predating any possible GVHD. `_current` is trivially 0 for every sample.

### Usable for

- any_agvhd_ever: **available** — `agvhd` (30/57).
- any_severe_agvhd_ever: **partial** — `agvhd_grade >= 3` gives 3 patients;
  but 9 "yes/suspected" ungraded patients mean severity is unknown for them.
  Definite severe vs unknown distinction matters.
- any_gut_agvhd_ever: **available** — `agvhd_gut` or `agvhd_organ` tokens
  gut/upper gut (19/57).
- severe_gut_agvhd_ever: **partial** — overall grade >= 3 AND gut involved,
  but the grade is NOT a gut organ stage; severity is of the overall aGVHD.
- any_skin_agvhd_ever: **available** — `agvhd_organ` contains "skin" (13/57).
- severe_skin_agvhd_ever: **partial** — same caveat; overall grade copied.
- any_liver_agvhd_ever: **available** — `agvhd_organ` contains "liver" (3/57).
- severe_liver_agvhd_ever: **partial** — same caveat.
- All _current: **none** — every sample is pre-conditioning, before any
  potential GVHD. `_current` is false for all 79 by design (the harmonized
  `timepoint` is "pre-conditioning" for every Liu row).

---

## Vallet (Vallet2023)

Paper: Vallet et al. 2023, "Circulating T cell profiles associate with
enterotype signatures underlying hematological malignancy relapses"
(paper skill `vallet2023-paper`).

### Harmonized output (patient-level, N = 50)

| Column | Distribution / range |
|---|---|
| `agvhd` | 1: 31, 0: 19 (NB: source code `agvhd` is 3-level: 0 no, 1 aGVHD, 2 competing-event death-before-aGVHD. Code 2 collapses to 0 here.) |
| `agvhd_grade` | 1: 6, 2: 14, 3: 10, NA: 20 (NA = aGVHD=0 patients + 1 aGVHD patient with grade missing) |
| `gut_gvhd`, `skin_gvhd`, `liver_gvhd` | ALL NA — overall-only study with no organ breakdown in the source |
| `*_gvhd_stage`, `*_gvhd_day_rel_transplant` | ALL NA for every organ |
| `agvhd_day_rel_transplant` | 30/31 events, days 10..101 (median 26.5); from `dat.agvhd - dat.hsct` |

**Sample timing** (N = 118): days present 118/118; range -8..53; median 10.
Timepoint: pre-conditioning 1, conditioning 12, transplant 18,
pre-engraftment 42, engraftment 21, follow-up 24.

### Raw columns not used by the harmonizer

| Column | Level | Values | Note |
|---|---|---|---|
| `relapse01`, `dat.relapse` | patient | 0/1 + date | relapse, not GVHD |
| `dat_cgvhd`, `cgvhd_grad` | patient | date + mild/moderate/severe | cGVHD, used in `cgvhd`/`cgvhd_stage`; not aGVHD |
| `dat.azm_stop` | patient | date | azithromycin stop day (trial-specific); not GVHD |
| `nut_detail` | patient-sample | oral/enteral/parenterale/oral_supplementation | detailed nutrition |

No per-organ aGVHD, no per-sample GVHD indicator, no resolution date. `grad.agvhd` holds the overall grade only.

### Paper (vallet2023-paper)

- **Grading system**: Vallet 2023 does not name one; parent ALLOZITHRO trial
  (Bergeron et al. JAMA 2017) cites NIH criteria / 1994 consensus (modified
  Glucksberg); grades I-IV. Vallet TSV only uses grades 1..3.
- **Follow-up window**: paper's outcome is at 12 months; harmonized `relapse`
  is any relapse to last follow-up (paper audit Vallet finding 2). Deaths
  before 12 months: 9.
- **Onset days**: overall `dat.agvhd`; no per-organ breakdown.
- **Active-on-sample-day signal**: NONE. No resolution date. No per-sample
  status.

### Usable for

- any_agvhd_ever: **available** — source `agvhd == 1` (31/50). Note: code
  2 (died before aGVHD) is NOT aGVHD; audit decision keeps it as 0.
- any_severe_agvhd_ever: **available** — `grad.agvhd >= 3` (10/50). Max
  observed grade in source is 3; grade IV is absent.
- any_gut_agvhd_ever: **none** — no organ breakdown.
- severe_gut_agvhd_ever: **none**.
- any_skin_agvhd_ever: **none**.
- severe_skin_agvhd_ever: **none**.
- any_liver_agvhd_ever: **none**.
- severe_liver_agvhd_ever: **none**.
- any_agvhd_current: **partial** — `sample_day >= dat.agvhd_day` can mark
  "after onset" but no resolution date to close the window.
- severe_agvhd_current: **partial** — same construction with the single
  grade.
- All organ _current: **none**.

---

## Jarosch (Jarosch2023)

Paper: Jarosch et al. 2023, "Multimodal immune cell phenotyping in GI biopsies
reveals microbiome-related T cell modulations in human GvHD" (paper skill
`jarosch2023-paper`).

**PROVISIONAL: the Jarosch stool-to-run mapping is currently a DUMMY (random,
fixed-seed) stub. Every clinical column in `jarosch_meta_qiime.tsv` is
assigned to a run via that DUMMY mapping, so ANY sample-level use of Jarosch
clinical data is invalid today.** The authors' mapping must replace
`jarosch_stool_to_run_DUMMY.tsv` before any `_current` outcome can even be
attempted.

### Harmonized output (patient-level, N = 35 mapped patient-persons from 53 runs; 12 runs unmapped)

| Column | Distribution / range |
|---|---|
| `agvhd` | 1: 27, 0: 8 |
| `agvhd_grade` | 0: 8, 1: 2, 2: 9, 3: 10, 4: 6 (from `clinical GvHD total`, the Glucksberg overall) |
| `gut_gvhd` | 1: 24, 0: 11 |
| `gut_gvhd_stage` | 0..4 from `clinical GvHD GI` (true GI stage) |
| `gut_gvhd_day_rel_transplant` | 13/24 events (where an Onset biopsy exists for that patient), days 15..211 (median 27). **DAY IS AN UPPER BOUND**: the earliest `Bx Timepoint == "Onset"` biopsy day; Onset biopsies are within 7 days of first GvHD symptoms. |
| `skin_gvhd`, `liver_gvhd` | ALL NA — Jarosch is GI-only |
| `*_gvhd_stage` (skin/liver), `*_gvhd_day_rel_transplant` (skin/liver) | ALL NA |
| `agvhd_day_rel_transplant` | 15/27 events; same upper-bound caveat |

**Sample timing** (N = 53 runs, DUMMY-mapped): days present 41/53; range
14..479 (biopsy days); median 49. Timepoint: engraftment 10, follow-up 31,
NA 12.

Day = `d after aHSCT`, which is the BIOPSY day, not the stool day. STAR
Methods: "Stool samples were taken at least in the week of biopsy, for most
on the same day." The biopsy day is therefore an approximate stool day.

### Raw columns not used by the harmonizer

| Column | Level | Values | Note |
|---|---|---|---|
| `Bx Timepoint` | biopsy | `Onset` / `Course` / `Screening` (one row is `Sceening`) | Biopsy context flag. **Critical for `_current`**: `Onset` and `Course` biopsies sit on active GvHD days; `Screening` biopsies are at times when no clinical GvHD was documented at that biopsy. The paper also uses this scheme. |
| `GvHD (Lerner)` | biopsy | 0, 1, 1.5, 2, 2.5, 3 | **Histologic** Lerner grade of the biopsy (not the clinical grade); half-grades exist. Not used by the harmonizer. |
| `GvHD` | biopsy | 0/1 | Equals `Bx Timepoint` exactly (Onset/Course=1, Screening=0); labels the biopsy context, not a finding. |
| `steroid treatment`, `steroid refractory` | biopsy | yes/no | Severity proxies; steroid-refractory is a plausible proxy for severe aGVHD. STAR Methods defines steroid treatment as >= 7.5 mg/d prednisolone 24h before biopsy. |
| `clinical GvHD total`, `clinical GvHD GI` | biopsy -> patient | 0..4 | **ARE USED** by harmonizer via `clinical_GvHD_total_max` and `clinical_GvHD_GI_max` (patient max). Patient 57 is the only within-patient grade change. Paper Audit finding 3: grades behave patient-level in the TSV, not biopsy-level — contradicting the paper's wording. |
| `n_biopsies_16s`, `n_biopsies`, `biopsies`, `origins`, `datasets` | sample | integer/lists | Multi-biopsy structure per stool. Patient 56 day 154 has two stool profiles (one Onset, one Course); Patient 60 day 14 has Onset + Screening same day. |
| `Indoxylsulfate`, `Biopsy ST2`, `Biopsy Reg3a`, `Biopsy MAP` | biopsy | numeric | biomarker panel; not an outcome |

**Critical gaps**: No skin GvHD, no liver GvHD anywhere (all biopsies are
GI). No cGVHD. No death, relapse, resolution day. Age is a 5-year band.

### Paper (jarosch2023-paper)

- **Grading system**: Glucksberg (clinical GvHD columns; STAR Methods);
  Lerner histologic for the biopsy. Severity split for analysis is on GI
  stage: mild = 0..1, severe = 2..4 (STAR Methods).
- **Follow-up window**: cross-sectional biopsy-based study; no follow-up
  window — each row is a biopsy.
- **Onset days**: upper bound only via `Bx Timepoint == "Onset"` biopsy day
  (within 7 days of first symptoms).
- **Active-on-sample-day signal**: **strong** at the biopsy level —
  `Bx Timepoint` directly encodes active GvHD (Onset or Course) vs no
  clinical GvHD documented at biopsy (Screening). Steroid treatment at
  biopsy is also recorded. However, since each run is matched to a stool
  that may map to multiple biopsies (and the mapping is currently DUMMY),
  `_current` at the sample level is not yet recoverable.

### Usable for

- any_agvhd_ever: **available** — `clinical GvHD total > 0` (patient max,
  via `clinical_GvHD_total_max`); 27/35 patients mapped currently, 31/39
  in the full clinical table.
- any_severe_agvhd_ever: **available** — `clinical_GvHD_total_max >= 3`
  (patient max; 16/35 mapped). Also derivable from steroid-refractory
  status.
- any_gut_agvhd_ever: **available** — `clinical_GvHD_GI_max > 0` (24/35).
- severe_gut_agvhd_ever: **available** — `clinical_GvHD_GI_max >= 3`
  (and/or GI mild/severe split in the paper: GI 0..1 mild, 2..4 severe).
- any_skin_agvhd_ever: **none** — Jarosch is GI-only, no skin biopsy or
  skin finding recorded.
- severe_skin_agvhd_ever: **none**.
- any_liver_agvhd_ever: **none** — same.
- severe_liver_agvhd_ever: **none**.
- any_agvhd_current: **partial, pending mapping** — once the authors'
  stool-to-run mapping is in place, every run can inherit the biopsy's
  `Bx Timepoint`; Onset/Course would be 1, Screening 0 (clinical total
  considered). But 8 Screening biopsies still have clinical total > 0
  (paper audit finding 3), which argues the clinical grade is a patient
  max, not status at biopsy; even with the mapping, "active today" is not
  cleanly recoverable.
- any_gut_agvhd_current: **partial, pending mapping** — same signal, with
  `clinical GvHD GI` > 0 at biopsy as the discriminator.
- severe_*_current: **partial, pending mapping** — can combine
  `clinical GvHD GI >= 3` at the biopsy with steroid treatment flags.
- Skin / liver _current: **none**.

---

## Orberg (OrbergMO2024)

Paper: Orberg et al. 2024, "Bacteria and Bacteriophage Consortia are
Associated with Protective Intestinal Metabolites in Patients Receiving Stem
Cell Transplantation" (paper skill `orberg2024-paper`).

### Harmonized output (patient-level, N = 74 patients + 2 donors)

| Column | Distribution / range |
|---|---|
| `agvhd` | 1: 40, 0: 34 — mirrors `gut_gvhd` because Orberg has no skin/liver |
| `agvhd_grade` | 0: 34, 1: 21, 3: 19 (midpoint recoding of paper's "severe = grade 2-4" pool; see below) |
| `gut_gvhd` | 1: 40, 0: 34 |
| `gut_gvhd_stage` | 0: 34, 1: 21, 3: 19; **3 is a MIDPOINT for grades 2-4**, not an exact stage. Do NOT read Orberg's 3 as exact stage when pooling with grade-per-organ studies. |
| `gut_gvhd_day_rel_transplant` | 39/40 events (M-AV's is masked NA because its only sample is POST), days 9..244 (median 22) |
| `skin_gvhd`, `liver_gvhd` | ALL NA — Orberg does not record skin or liver GVHD |
| `*_gvhd_stage`, `*_gvhd_day_rel_transplant` (skin/liver) | ALL NA |
| `agvhd_day_rel_transplant` | 39/40 events, same days as gut |

**Sample timing** (N = 269): days present 243/269; range -7..28; median 7.
Timepoint: pre-conditioning 3, conditioning 65, transplant 17, pre-engraftment
65, engraftment 22, follow-up 97. Many samples are days around transplant;
POST samples (23 samples, 15 patients) are "d >= 35" and get day NA +
timepoint = "follow-up". DONOR and IDX placeholder days (-50, -25) are
masked NA.

### Raw columns not used by the harmonizer

| Column | Level | Values | Note |
|---|---|---|---|
| `Current_GVHD_Grade` | sample | 0 / 1 / 2 (NA 0 rare) | **Sample-level GVHD status.** Values 0: 197, 1: 36, 2: 36. **Key distinction (paper audit OrbergMO finding 5)**: for Regensburg samples, 1/2 track the patient's grade exactly (code 1 only in patient grade 1, code 2 only in patient grade 2+); for Munich samples, Munich uses 0 or 2 only, where 2 means "active GI-GvHD" regardless of patient severity. So `Current_GVHD_Grade > 0` encodes active GI GvHD on the sample day. |
| `Onset_days` | patient | number | **USED** via `GVHD_onset_day` in `Parsing_metadata.qmd`; mentioned here only because for Munich the paper's landmark truncates onsets before d21 to d21 (OrbergMO audit "Checked, no issue"). |
| `GvHD_1yr_table` | patient | 0/1/2 | 1-year GI grade from `meta_clinical4.csv`; the harmonizer uses the paper's 2-year `GVHD_Grade` instead (via merge) |
| `AlloTx_2nd`, `RefractoryDisease`, `Relapse_days_only_approx` | patient | | not GVHD severity |
| `Steroidrefractory` | patient | 0 responsive / 1 refractory / 2 no steroids (M-AV NA = refractory per paper) | a severity proxy, not currently harmonized |
| `HCT_CI` | patient | integer (NA for all MUC) | comorbidity index, not GVHD |

**Critical for `_current`**: `Current_GVHD_Grade` is the ONLY per-sample
GVHD status column across the nine studies. Already in the TSV; not currently
harmonized. For 6 Munich samples of grade-2 patients it is coded 2 more than
3 days BEFORE the patient's `Onset_days`, which suggests its "active" status
is imprecise; 10 of 14 "active before onset" POST samples belong to patients
whose onset is after day 38.

### Paper (orberg2024-paper)

- **Grading system**: paper Methods: "severe GI-GvHD, defined as GI-GvHD
  grade 2 to 4". Codes: 1 = GI grade 1, 2 = GI grades 2-4 pooled. Skin
  and liver NOT reported.
- **Follow-up window**: paper is a TWO-YEAR analysis; harmonizer uses the
  paper's Source Data `_2yr` columns for death, relapse, TRM. Sampling ran
  to day 35 or discharge, then weekly during GI-GvHD "until resolution of
  GI-GvHD or death" (Methods, Study Design).
- **Onset days**: patient-level `Onset_days`; no per-organ because only GI
  is recorded. Munich's day is landmark-truncated to d21 for 15 patients.
- **Active-on-sample-day signal**: **strong** via sample-level
  `Current_GVHD_Grade`. Also implicit via the weekly-during-GVHD sampling
  design ("until resolution of GI-GvHD"), so samples are concentrated on
  active days.

### Usable for

- any_agvhd_ever: **partial** — the paper's GVHD label is GI-only, so
  `any_agvhd_ever` for Orberg can only mean GI (same as `any_gut_agvhd_ever`).
  40/74.
- any_severe_agvhd_ever: **partial** — "severe" per the paper is GI grade
  2-4 (`GVHD_Grade == 2` in source / coded 3 in harmonized). 19/74. True
  per-stage severity is not recoverable (grades 2, 3, 4 are pooled).
- any_gut_agvhd_ever: **available** — `GVHD` == 1 (40/74).
- severe_gut_agvhd_ever: **partial** — paper's definition (GI grade 2-4);
  exact stage is unknown within that pool.
- any_skin_agvhd_ever: **none** — not recorded.
- severe_skin_agvhd_ever: **none**.
- any_liver_agvhd_ever: **none** — not recorded.
- severe_liver_agvhd_ever: **none**.
- any_agvhd_current: **partial** — Orberg GVHD is GI-only; equivalent to
  `any_gut_agvhd_current`.
- any_gut_agvhd_current: **available** — raw `Current_GVHD_Grade` > 0 at
  sample level (72 samples coded active among the 269; some mis-code before
  onset as noted above).
- severe_agvhd_current, severe_gut_agvhd_current: **partial** —
  `Current_GVHD_Grade == 2` can mark "severe" for Regensburg samples
  exactly, but for Munich the code is only 0/2 regardless of severity.
  36 samples at `Current_GVHD_Grade == 2`.
- skin / liver _current: **none**.

---

## Spindelboeck (Spindelboek2021)

Paper: Spindelboeck et al. 2021, "Antibiotic use and ileocolonic immune cells
in patients receiving fecal microbiota transplantation for refractory
intestinal GvHD" (paper skill `spindelboeck2021-paper`).

A case series of 10 patients (A-J) with steroid-refractory intestinal aGVHD,
receiving FMT. Every recipient has aGVHD = 1 and gut_gvhd = 1 by inclusion.

### Harmonized output (patient-level, N = 10 patients + ~14 FMT donors)

| Column | Distribution / range |
|---|---|
| `agvhd` | 1: 10 (all), 0: 0 |
| `agvhd_grade` | ALL NA — `GVHD_Onset_Grade` is the highest single-organ stage at ONSET, not an overall grade; the only overall grade in Supp. Table 1 is IV at FIRST FMT (not at onset) |
| `gut_gvhd` | 1: 10 (all) |
| `gut_gvhd_stage` | ALL NA — `gut_gvhd_grade` is the lower GI stage at the FIRST FMT, not at onset |
| `gut_gvhd_day_rel_transplant` | ALL NA — `lower_gut_gvhd_day` ignores upper-gut onset (Patient C's upper-gut onset day 19 would be wrong) |
| `skin_gvhd`, `liver_gvhd` | ALL NA — `GVHD_Onset_Organ` names only organs at onset, so absence is not a documented negative |
| `agvhd_day_rel_transplant` | 10/10 events, days 7..465 (median 22.5); from `GVHD_Onset_Day` |

**Sample timing** (N = 206 = 178 patient + 28 FMT donor): days present
92/206; range 40..594; median 91.5. Timepoint: pre-conditioning 28 (donors),
follow-up 178. All 86 "<N" upper-bound `Time` values become day NA.

### Raw columns not used by the harmonizer

| Column | Level | Values | Note |
|---|---|---|---|
| `GVHD_Onset_Grade` | patient | 1, 2, 3, 4 | Highest single-organ stage at aGVHD onset. For A..J: 1,2,1,1,2,1,3,3,3,4. Not currently harmonized because it is per-organ-at-onset, not an overall grade. |
| `GVHD_Onset_Organ` | patient | `skin`, `upper_gut`, `lower_gut`, `liver`, or `; `-separated combinations | A..J onset organs: A skin, B skin, C upper_gut, D skin, E skin, F skin, G liver, H `liver; lower_gut`, I lower_gut, J `lower_gut; skin`. **`absence is not a documented negative`** — a patient whose onset organ is "skin" may later develop gut involvement that is not captured here. |
| `gut_gvhd_grade` | patient | 2, 3, 4 (lower GI stages at first FMT) | For A..J: 4, 2, 4, 4, 4, 3, 4, 4, 4, 4 (patient B has 2, F has 3, others all 4). Not at onset — at first FMT. Every patient was overall grade IV at first FMT (Supp. Table 1 explicit). |
| `lower_gut_gvhd_day` | patient | day | Day of LOWER gut aGVHD; ignores upper gut onset. A..J: 12, 11, 22, 26, 34, 124, 123, 465, 18, 72. |
| `GVHD_therapy` | patient | `Budesonide, ECP, Etanercept, MP, Sirolimus` etc. | Therapy at first FMT (not full regimen); severity proxy at first FMT (but every patient is grade IV at first FMT). |
| `Sirolimus`, `Cyclosporine`, `tacrolimus` | patient | 0/1 | Indicator: given as GvHD therapy before FMT, with durations in Supp. Table 1 (A Sirolimus 18, D Sirolimus 12, E Tacrolimus 44, F CsA 20 days). NOT a CNI exposure. |
| `Infection`, `Infection_day_from_hsct`, `Infection_day_from_fmt` | patient | semicolon-separated strings | Post-FMT infections only (not between HSCT and FMT). Used for `bloodstream_infection` draft (pending Sophie approval). Does NOT indicate GVHD resolution. |
| `fmt_cycle`, `fmt_cycle_day` | sample | FMT1..FMT6 + day | FMT cycle each sample belongs to |

**NO resolution day, no per-sample GVHD status, no cGVHD, no relapse.**

### Paper (spindelboeck2021-paper)

- **Grading system**: Glucksberg stages at onset; overall grade (all IV at
  first FMT). The paper never calls out the system by name in the main
  text; Supp. Table 1 is explicit about "aGVHD GI stage at FMT".
- **Follow-up window**: censoring on 2019-12-31 (Methods); Fig. 2a shows
  ticks at ~545 and ~614 days after first FMT for the two survivors G and
  H. Deaths at days 177, 186, 252, 70 (approx.), 177, 362, 274, 105 for A,
  B, C, D, E, F, I, J respectively (from `death_day`).
- **Onset days**: `GVHD_Onset_Day` for every patient (A-J); same-organ
  onset day only where source records it; upper vs lower gut is separable
  via `GVHD_Onset_Organ` and `lower_gut_gvhd_day`.
- **Active-on-sample-day signal**: **partial**. Every post-FMT1 sample is a
  response-to-therapy sample for aGVHD; the paper reports "responder" vs
  "non-responder" at first FMT, but the per-sample active status is not
  encoded. Clinical response is described as a hospital discharge day
  ("CR, discharge on day +215 w/o GvHD symptoms"), which can be read as
  "resolved by that day" — but Supp. Table 1 explicitly says this is a
  hospital discharge, not end of follow-up (Spindelboeck audit finding 2).

### Worked mapping A..J ↔ Patient codes

A..J are internal patient IDs in Supp. Table 1 and the TSV. `Parsing_metadata.qmd` already writes `Patient` = A..J. Evidence: the harmonized output has person-level columns that match Supp. Table 1 exactly, and the file's `sample_title` contains `aGvHD_pre-FMT1`, `aGvHD_donor-FMT1`, `aGvHD_d<N>-post-FMT<n>` etc., with `case` = 01..10 and `Patient` A..J. The qmd already resolves this mapping.

Per-patient Supp. Table 1 evidence for the onset grade/organ:

| Patient | Onset organ (source `GVHD_Onset_Organ`) | Onset stage (`GVHD_Onset_Grade`) | Overall grade at first FMT | Lower GI stage at first FMT (`gut_gvhd_grade`) | Lower gut day (`lower_gut_gvhd_day`) | Onset day |
|---|---|---|---|---|---|---|
| A | skin | 1 | IV | 4 | 12 | 7 |
| B | skin | 2 | IV | 2 | 11 | 10 |
| C | upper_gut | 1 | IV | 4 | 22 | 19 |
| D | skin | 1 | IV | 4 | 26 | 20 |
| E | skin | 2 | IV | 4 | 34 | 25 |
| F | skin | 1 | IV | 3 | 124 | 122 |
| G | liver | 3 | IV | 4 | 123 | 116 |
| H | liver; lower_gut | 3 | IV | 4 | 465 | 465 |
| I | lower_gut | 3 | IV | 4 | 18 | 18 |
| J | lower_gut; skin | 4 | IV | 4 | 72 | 71 |

### Usable for

- any_agvhd_ever: **available** — every patient by inclusion (10/10).
- any_severe_agvhd_ever: **partial** — every patient is overall grade IV at
  first FMT (Supp. Table 1, explicit for all 10). Severe is trivially yes
  at some point. If `severe_ever` must be at onset, then from
  `GVHD_Onset_Grade` 6/10 patients (G,H,I,J,E,B) are >= 2; 4 patients
  (G,H,I at stage 3; J at stage 4) are >= 3.
- any_gut_agvhd_ever: **available** — every patient by inclusion.
- severe_gut_agvhd_ever: **available** — `gut_gvhd_grade >= 3` at first FMT
  (9/10: all except B whose lower GI stage at first FMT is 2). At onset,
  only C, H, I, J have gut involvement at onset; of those, the onset
  lower-gut stage is 1 (C), 3 (H), 3 (I), 4 (J).
- any_skin_agvhd_ever: **partial** — `GVHD_Onset_Organ` contains "skin" in
  A, B, D, E, F, J (6 of 10). But absence of skin in the onset organ does
  NOT prove no skin GvHD ever (patients G, H, I, C may have later
  developed skin involvement not recorded).
- severe_skin_agvhd_ever: **partial** — `GVHD_Onset_Grade` for the skin-at-onset patients: A 1, B 2, D 1, E 2, F 1, J 4. Only J documented severe skin (stage 4).
- any_liver_agvhd_ever: **partial** — `GVHD_Onset_Organ` contains "liver" in G and H only. Same caveat: others may have later liver.
- severe_liver_agvhd_ever: **partial** — G and H both have onset liver stage 3.
- any_agvhd_current: **partial** — all 178 patient samples are post-FMT1 for refractory GvHD, i.e. active aGVHD by study design. But the two survivors (G, H) ultimately responded; samples taken "late" for responders may be post-resolution. Supp. Table 1's "Clinical response" cell lists discharge day for responders (G day +215, H day +564), which could bound a resolution window.
- any_gut_agvhd_current: **partial** — same as above.
- severe_agvhd_current, severe_gut_agvhd_current: **partial** — since every patient is grade IV at first FMT and remains in active treatment, every post-FMT1 sample during the active window can be treated as severe-current, but no explicit per-sample grade exists.
- Skin, liver _current: **none** — not per-sample recorded.

---

## Summary table

Mapping: available / partial / none.

### "Ever" outcomes (patient-level)

| Study | any_agvhd | any_severe | gut | severe_gut | skin | severe_skin | liver | severe_liver |
|---|---|---|---|---|---|---|---|---|
| Artacho      | available | available | partial (LGI only) | partial (LGI only) | available | available | available | available |
| DAmico       | available | partial (no overall grade; stage-only composite available) | available | available | available | available | available | available |
| Fujimoto     | available | available | available | available | available | available | available | available |
| Ingham       | available | available | none | none | none | none | none | none |
| Jarosch      | available | available | available | available | none | none | none | none |
| Liu          | available | partial (9 ungraded "yes"/"suspected") | available | partial (overall grade, not organ) | available | partial (overall grade) | available | partial (overall grade) |
| Orberg       | partial (GI-only) | partial (pooled 2-4) | available | partial (pooled 2-4) | none | none | none | none |
| Spindelboeck | available | partial (all IV at first FMT; depends on onset vs at-FMT) | available | available (at first FMT) | partial (onset organ only) | partial | partial (onset organ only) | partial |
| Vallet       | available | available | none | none | none | none | none | none |

### "Current" outcomes (sample-level)

| Study | any_agvhd | any_severe | gut | severe_gut | skin | severe_skin | liver | severe_liver |
|---|---|---|---|---|---|---|---|---|
| Artacho      | none (all samples pre-GVHD) | none | none | none | none | none | none | none |
| DAmico       | partial (onset day + no resolution) | partial | partial | partial | partial | partial | partial | partial |
| Fujimoto     | partial (onset day; Max day in Supp Table 2 pages) | partial | partial | partial | partial | partial | partial | partial |
| Ingham       | partial (onset day only, no resolution) | partial | none | none | none | none | none | none |
| Jarosch      | partial (BLOCKED on authors' stool-to-run mapping; biopsy-level `Bx Timepoint` would give direct signal) | partial (BLOCKED) | partial (BLOCKED) | partial (BLOCKED) | none | none | none | none |
| Liu          | none (all samples pre-conditioning) | none | none | none | none | none | none | none |
| Orberg       | partial (via `Current_GVHD_Grade`; GI-only) | partial (Regensburg gives grade, Munich only 0/2) | available (`Current_GVHD_Grade` > 0) | partial (Regensburg 2 = GI 2+, Munich 2 = active-only) | none | none | none | none |
| Spindelboeck | partial (every post-FMT1 sample is active by design; no explicit per-sample flag) | partial (every patient overall IV at first FMT; no per-sample grade) | partial | partial | none | none | none | none |
| Vallet       | partial (onset day + no resolution) | partial | none | none | none | none | none | none |

---

## Open questions (judgement calls for Sophie)

1. **Jarosch mapping is DUMMY.** Can any `_current` outcome be claimed for
   Jarosch before the authors' stool-to-run mapping replaces the random
   one in `jarosch_stool_to_run_DUMMY.tsv`? The current harmonized Jarosch
   columns are provisional.

2. **Upper-bounded onset day for Jarosch's `_current` logic.** `d after
   aHSCT` is a biopsy day; Onset biopsies are within 7 days of first
   symptoms; stool was collected "at least in the week of biopsy". Is
   `sample_day >= first_onset_bx_day - 7` acceptable as "active today"?

3. **Orberg severity pooling.** Severe_gut_agvhd_ever can mean
   `GVHD_Grade == 2` (paper's definition, pool of true GI grades 2-4), but
   true per-stage severity is not recoverable. Should severe_ever use
   paper's "severe = 2-4" directly, or require a tighter definition that
   would make all 19 Orberg severe-coded patients unusable?

4. **Spindelboeck severity "at onset" vs "at first FMT".** Every patient is
   overall grade IV at first FMT (Supp. Table 1 explicit). `GVHD_Onset_Grade`
   at onset is lower (1..4) and is a per-organ stage, not an overall grade.
   For `severe_agvhd_ever`, should Spindelboeck patients all count as
   severe (because all are grade IV at some point), or only those with
   onset grade >= 3 (G, H, I, J)?

5. **Spindelboeck "current" severity.** Every sample is during treatment of
   refractory grade IV aGVHD. Does `severe_current` mean "yes" for every
   patient sample (since each is admitted for refractory IV), or require a
   per-sample resolution signal we do not have?

6. **Spindelboeck skin/liver onset vs ever.** `GVHD_Onset_Organ` says only
   what organs were involved at ONSET. A patient with skin-only at onset
   may later have developed gut involvement (we already know this is true
   for all 10 patients, otherwise they would not have been enrolled for
   refractory GI GvHD). So "onset organ = skin" does not mean "skin GVHD
   ever" either — it means "skin at onset, with gut developing by first
   FMT". How to code `skin_ever`, `liver_ever`?

7. **Fujimoto organ onset day.** The harmonizer copies overall onset day to
   every involved organ. The Max day in Supp. Table 2
   (`Raw_metadata/fujimoto2024_supp_table2_p15.csv`, `_p16.csv`) differs
   from Onset day in 15 of 21 patients; should it be added for a cleaner
   `_current` upper bound?

8. **Artacho `_current` is empty by study design.** Every Artacho sample is
   pre-GVHD. Should Artacho contribute 0 for all `_current` outcomes
   (documented negative) or NA (not ascertained at sample time)?

9. **Liu `_current` is empty by study design.** Every Liu sample is pre-
   conditioning. Same question as Artacho: 0 or NA?

10. **Ingham cGVHD vs aGVHD.** The paper's cGVHD figures identify P24's
    cGVHD on day +187, but the source `cgvhd` column is 0 for all 30
    patients. This does not directly affect the aGVHD outcomes but may
    reinforce that P24 (grade IV aGVHD on day +20 per harmonized output)
    is complex. No action needed, flagged only.

11. **DAmico / Fujimoto / Liu organ onset ambiguity.** For
    `any_<organ>_current`, when the only available day is the overall
    onset (not the organ onset), does a sample taken after the overall
    onset count as "organ active" for every organ ever involved, even if
    that organ's own involvement started later? This is the central
    ambiguity for `_current` in three of the four organ-capable studies.

12. **Severity pooling vs exact grade.** Across studies the stage scales
    disagree in meaning (Liu `_stage` = overall grade; Orberg `3` = GI 2-4;
    everyone else = true organ stage). "Severe" defined as stage >= 3 is
    only defensible for Artacho, DAmico, Fujimoto, Jarosch (and overall
    grade only for Liu, Vallet, Ingham, Spindelboeck). Any cross-study
    pool of `severe_*_ever` will mix two definitions.

13. **Sample-level GVHD indicator is unique to Orberg.** `Current_GVHD_Grade`
    is the only per-sample GVHD column in any of the nine TSVs. If
    `_current` outcomes are to be comparable across studies, Orberg will
    be the only study where they are directly supported; everywhere else
    they are at best inferred from day arithmetic without a resolution day.
