# Spindelboek (Spindelboeck 2021) audit findings

Round 2 study: no harmonizer function yet, so this audits the dictionary sheet (AUDIT/dict/Spindelboek.csv), the "Spindelboek outcome and covariate coding" subsection and related Decisions in Merging/CLAUDE.md, and the regenerated TSV (206 x 31, read 2026-12-03). Counts below are from pandas on that TSV. Origins were traced in `Spindelboek2021/Metadata/Parsing_metadata.qmd` and `Raw_metadata/` on Sophie's machine (read only).

## Findings

1. **Two FMT donor runs are typed `patient` and carry Patient B's clinical data**
   - **Where**: dictionary row `sample_type`; CLAUDE.md Spindelboek subsection, "FMT donor stool rows": "All 26 are FMT stool donors"; Decisions: `sample_source` "Spindelboek: from `sample_type`".
   - **Repo says**: 26 donor rows. `sample_type` = "'donor' (stool from FMT donor used as treatment)".
   - **Evidence**: the TSV has 28 runs whose `sample_title` contains "donor", but only 26 have `sample_type == "donor"`. The other two are K4389-26 and K4389-27 (ERR13060047, ERR13060048; case 2, title `aGvHD_donor-FMT1`, Time NA), typed `patient`. Because the qmd joins clinical data only onto `sample_type == "patient"` rows, they carry B's sex, age, death and so on. The error comes from the ENA deposit: `sample_type` = patient in `Raw_metadata/meta_samples.csv`. The supplement backs 28 runs. Its 16S methods say "donors (n=14)" and "Samples were processed in duplicates", and 28 runs / 2 = 14 specimens: A 2, B 2, D 3, E 3, F 2, plus donor-1 and donor-2.
   - **Impact**: VALUES. `sample_source`, `person`, all recipient covariates and outcomes, and `timepoint` would be wrong for 2 rows. B would also gain 2 spurious samples.
   - **Suggested fix**: in the qmd, set `sample_type = "donor"` where `str_detect(sample_title, "donor")`, before the clinical join. Then use 28 donor rows, `person` = `B-donor-FMT1`, and update the CLAUDE.md count.
   - **Confidence**: high.

2. **The survivors' last observation is not the discharge day**
   - **Where**: CLAUDE.md "End of observation": "The two survivors use their Supp. Table 1 discharge day as last observation: G day +215, H day +564".
   - **Evidence**:
     - Methods: "followed until death or censoring on 31 December 2019".
     - Results: responder overall survival after the first FMT ranges "88–614" days.
     - Fig. 2a: the responder curve has censoring ticks at about 545 and about 614 days after the first FMT. Those ticks can only belong to G and H, because A and B died.
     - The TSV has stool samples after the "last observation": G `aGvHD_d123-post-FMT5` at day 305 (2 runs) and H `aGvHD_d69-post-FMT5` at day 594 (2 runs).
     - Fig. 1a shows an intestinal biopsy for H at about day 578 and for G at about day 243.
     - The discharge day comes from the "Clinical response" cell ("CR, discharge on day +215 w/o GvHD symptoms"). It is a hospital discharge, not end of follow-up.
   - **Impact**: VALUES. The survival or last-observation time for both censored patients is too short. H's would fall before H's own last sample.
   - **Suggested fix**: censor G and H at their first FMT day plus the Fig. 2a censoring times: G 153 and H 487, plus about 545 or about 614 each. The figure does not say which patient has which, so ask Sophie. At minimum, use a day no earlier than the last sample (G 305, H 594). Log the result as approximate.
   - **Confidence**: high that 215 and 564 are wrong. The replacement values are medium.

3. **The `Sirolimus` / `Cyclosporine` / `tacrolimus` indicators do not encode GVHD_therapy**
   - **Where**: dictionary rows `Sirolimus`, `Cyclosporine`, `tacrolimus`.
   - **Repo says**: "One-hot indicator ... as a component of the GVHD treatment regimen (GVHD_therapy)".
   - **Evidence**: `Cyclosporine` = 1 only for F, yet `GVHD_therapy` contains CsA for B, C, F and I. B, C and I are 0. The 1s match Supp. Table 1 row "Sirolimus/CsA/Tacrolimus" under "GvHD therapy prior to FMT (duration in days)": A Sirolimus 18, D Sirolimus 12, E Tacrolimus 44, F CsA 20, all others "-". So each indicator records that drug as a second-line GVHD therapy given before FMT, with its duration in days. It is not the drug's presence at the first FMT, and not the calcineurin inhibitor during FMTs (Table 1 gives that as 6/10; D's CsA restarts around day +55 in Supp. Fig. 2).
   - **Impact**: DOCS. The CNI covariate is taken from `GVHD prophylaxis`, which is correct (CLAUDE.md L293-300). This would become VALUES if anyone used these columns as a CNI or immunosuppression covariate.
   - **Suggested fix**: reword to "1 if sirolimus / CsA / tacrolimus was given as GvHD therapy before the first FMT (Supp. Table 1 row 'Sirolimus/CsA/Tacrolimus', durations A 18, D 12, E 44, F 20 days)". Add a note not to use it as CNI exposure.
   - **Confidence**: high.

4. **`GVHD_therapy` is therapy at the first FMT, not the full regimen**
   - **Where**: dictionary row `GVHD_therapy`.
   - **Repo says**: "Full GVHD treatment regimen".
   - **Evidence**: all ten values match Supp. Table 1 row "GvHD therapy at time of first FMT" word for word. That is a snapshot at the first FMT. Table 1 (concomitant medications during FMTs) differs: vedolizumab (4 patients) never appears, and the supplement conversion notes report likely omissions (ruxolitinib for D, ECP for E).
   - **Impact**: DOCS.
   - **Suggested fix**: reword to "GvHD therapy at the time of the first FMT (Supp. Table 1); not the full course, not concomitant therapy during FMTs".
   - **Confidence**: high.

5. **`Infection_day_from_fmt` counts from the preceding FMT, not the first**
   - **Where**: dictionary row `Infection_day_from_fmt`.
   - **Repo says**: "relative to first FMT administration".
   - **Evidence**: the Supp. Table 1 row header reads "(days after HSCT; days after the preceding FMT; pathogen)". Data check for A: the hsct days 68; 78; 89; 134; 176 minus the fmt values 10; 1; 12; 34; 76 give FMT days 58, 77, 77, 100, 100. Those are A's FMT3, FMT4, FMT4, FMT6, FMT6. Counted from the first FMT (day 37), the fmt values would be 31, 41, 52, 97, 139. Every patient's entries fit "preceding FMT".
   - **Impact**: DOCS. It becomes VALUES if this column is used for time-to-infection; use `Infection_day_from_hsct` minus FMT1 instead.
   - **Suggested fix**: reword to "days after the preceding FMT".
   - **Confidence**: high.

6. **`Infection` covers only infections after the first FMT, and G's NA means none**
   - **Where**: dictionary rows `Infection`, `Infection_day_from_hsct`; CLAUDE.md "`bloodstream_infection` is derived from the free-text `Infection` column".
   - **Repo says**: "Infection event(s) during follow-up ... NA if none recorded".
   - **Evidence**: the source row is "Infectious events after first FMT". Infections between HSCT and FMT are not captured. Patient G's cell is "-", meaning no events, but G's 21 rows are NA in the TSV (`n_missing` 47 = 26 donor rows + 21 G rows).
   - **Impact**: VALUES for the planned `bloodstream_infection`. G should be 0, not NA. The variable also means "BSI after FMT start", which differs from the other studies' window; record this at C3.
   - **Suggested fix**: describe the column as post-FMT. When deriving, map G to 0 (no infection). Note the window in the log.
   - **Confidence**: high.

7. **`age` is age at baseline (first FMT), not at HSCT**
   - **Where**: dictionary row `age`.
   - **Repo says**: "Patient age at HSCT in years".
   - **Evidence**: Supp. Table 1 prints only "Gender, age". Main Table 1 is titled "Patient baseline characteristics upon first FMT", and its Age median 54 (24–67) equals the median of the TSV ages (53, 60, 61, 59, 24, 54, 42, 67, 39, 51). The reference point is never stated as HSCT. For H (first FMT at day +487) age at HSCT could be one year lower.
   - **Impact**: DOCS. Possibly VALUES (±1 year for H) if the schema means age at transplant.
   - **Suggested fix**: reword to "age as given in Supp. Table 1 / Table 1 (baseline before first FMT; reference date not stated)" and flag it UNCERTAIN.
   - **Confidence**: medium.

8. **K5175-34 (Patient D) is probably the pre-FMT1 duplicate, mislabeled pre-FMT2 in the deposit**
   - **Where**: `sample_title`, `fmt_cycle`, `fmt_cycle_day`, `Time` for ERR13060151.
   - **Evidence**: every other specimen is a pair of consecutive aliases with the same title (e.g. D: 23/24, 35/36, 45/46, 47/48). D's pre-FMT1 has only K5175-33, while pre-FMT2 has three runs (K5175-34, -45, -46). The qmd copies the deposit title, so K5175-34 gets FMT2, day 54, Time `<54` instead of FMT1, day 46, Time `<46`.
   - **Impact**: VALUES, minor: 1 row's FMT cycle. `sample_day_rel_transplant` is NA either way, and the timepoint is probably unchanged.
   - **Suggested fix**: confirm from the feature table (K5175-33 and -34 should be near-identical) before overriding the title in the qmd.
   - **Confidence**: medium-low.

9. **Patient A's FMT5 may be after day 89**
   - **Where**: `fmt_cycle_day` for A FMT5 (89, from Supp. Fig. 2); 2 rows `aGvHD_pre-FMT5`, Time `<89`.
   - **Evidence**: A's third infection reads "UTI (+89; +12; E. coli)". On day 89 the preceding FMT was 12 days earlier (day 77, FMT4), so FMT5 had not happened by day 89. Fig. 1a puts that triangle at about day 90. All of A's other infection entries fit the table exactly.
   - **Impact**: VALUES, minor (Time `<89` vs `<90` on 2 rows; no schema day).
   - **Suggested fix**: consider 90, or leave 89 and log the conflict with the infection row.
   - **Confidence**: low.

10. **Paper conflict on Patient F's death day**
    - **Where**: `death_day` for F (362).
    - **Evidence**: Supp. Table 1 gives "yes; n/a; +362", which is 219 days after F's first FMT (143). But the Results state non-responder survival "range: 50–129" days after the first FMT. Fig. 2a has five non-responder steps at about 50, 57, 70, 82 and 129: E 50, I 56, J 70, D 127, so F would be about 82, i.e. a death around day +225. Fig. 1b's F panel also ends at about day 225. Against that, the TSV has an F stool sample `aGvHD_d142-post-FMT2` at day 318 (2 runs), which needs F alive after +225.
    - **Impact**: DOCS. Keep 362, which agrees with the sample data, and log the conflict.
    - **Suggested fix**: note it in the decision log.
    - **Confidence**: low as to which source is right.

## Checked, no issue

- **Per-patient columns against Supp. Table 1**: `sex`, `diagnosis`, `death` (8 deaths), `death_day` (except item 10), `cause_of_death` (C, D, F, I, J "yes" -> GVHD; A septicemia; B cerebral infarction; E Adenovirus MOF), `GVHD_Onset_Day`, `GVHD_Onset_Organ` (C upper_gut; H liver; lower_gut; J lower_gut; skin), `lower_gut_gvhd_day`, `Infection` text and both day lists (parallel order correct, including I's split viremia entry), `Donor sex`, `Donor match`, `GVHD prophylaxis`. All 10 patients match.
- **`gut_gvhd`**: constant 1 by design (all included for refractory GI-GvHD).
- **`gut_gvhd_grade`** (lower GI stage at first FMT: 4,2,4,4,4,3,4,4,4,4) and **`GVHD_Onset_Grade`**: match the corrected meanings. C's 1 comes from `meta_clinical.xlsx` and is still unprinted in the paper, as already flagged.
- **`fmt_cycle_day`**: every value printed in Supp. Table 1 now matches. The infection rows' "days after the preceding FMT" confirm B 76, C 110, D 73, E 71, F 176, H 493, I 35/65, J 95/109 and A 58/77/100. Fig. 2a's non-responder step at about 57 days fits I's death (+91) only with I's FMT1 = 35, which supports today's +14 shift.
- **CLAUDE.md "Affects 34 patient samples (I 20, H 8, E 4, J 2)"**: matches the TSV.
- **Patient E's second HSCT**: Supp. Fig. 2 shows E's MMF and tacrolimus starting at about day +6 with no cyclosporine bar. E had 3 FMTs.
- **"Every patient was overall grade IV at first FMT"**: correct.
- **`Time`**: all 92 post rows equal `fmt_cycle_day` + the title's dNN offset. All 86 `<` rows equal `<fmt_cycle_day`. Donor rows are NA. `fmt_cycle` matches the title's FMT number in every row, and the FTM1 typo is handled.

## Limits

- I could not read the 16S feature table, so item 8 is not verified.
- Fig. 2a does not say which survivor is censored at about 545 and which at about 614 days. Dates of the 31 Dec 2019 censoring are not given per patient.
- Fig. 1 (like Supp. Fig. 2) draws I's FMTs at about days 21–51, and I's observed-species line ends at about day 71, which equals the old 51 + 20. Two figures therefore support the pre-correction I timeline, against Supp. Table 1, the infection rows and Fig. 2. Already decided with Sophie; noted only.
- `Time` is computed in the qmd (FMT day + title offset), not author-recorded, so its accuracy depends on `fmt_cycle_day`.
- Dictionary scaffold stats (`n_unique`, `n_missing`, e.g. `fmt_cycle` 25 NA vs 24 now) are stale against today's TSV; not reported as findings.
