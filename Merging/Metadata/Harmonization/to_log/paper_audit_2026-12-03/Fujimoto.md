# Fujimoto audit findings

Sources checked: fujimoto2024-paper skill (paper.md Results "Domination of Enterococcus", Methods "Patient cohort", "Predicting Enterococcus domination", "Isolation of intestinal bacteria", "Detection and quantification of cytolysin genes", Discussion; supplement.md Supplementary Tables 1 and 2 with footnotes, CSVs assets/supp_table/supplementary-table-2*.csv), AUDIT/dict/Fujimoto.csv, AUDIT/harm/Fujimoto.csv + Harmonization_Summary + Value_Map + Canonical_Schema, harmonize_fujimoto() (R lines 711-805) and shared helpers, harmonization_decisions.md, Merging/CLAUDE.md.

Data check: fuji_meta_qiime.tsv (315 rows, 46 patients) was collapsed to one row per Patient (every patient-level column is constant within patient, 0 exceptions) and joined to Supplementary Table 2 (46 rows, same patient set). Age, Sex, Disease, Donor, Graft type, Intensity, TBI, AGVHD_Treatment, AGVHD_ Response, Enterococcus_Dom and Cytolysin_Positivity match the table for all 46 patients (0 mismatches each). AGVHD_Severity equals the table's "Max grade", AGVHD_TTE equals the table's "Onset" day, and AGVHD_Organ equals the set of organs with "Organ involvement (Max stage)" > 0, all with 0 mismatches.

## Findings

1. **Per-organ stages exist in the paper; `_stage` columns copy the overall grade instead**
   - **Where**: harmonized `gut_gvhd_stage`, `skin_gvhd_stage`, `liver_gvhd_stage` (R lines 744-747 comment, 791-799); log 2026-08-17 "Time-to-event outcome blocks", "Two families of source encoding" (Fujimoto listed as organ-list) and `gvhd_stage_note` ("Fujimoto and Liu have no organ stage, only an overall composite grade"); R header comment lines 233-238; workbook Harmonization_Summary Fujimoto row 11 (`gut_gvhd_stage` unavailable, "AGVHD_Severity is overall grade, not a gut organ stage").
   - **Repo says**: "Fujimoto and Liu have no organ stage, only an overall composite grade ... that overall grade is copied into each involved organ's `_stage`."
   - **Evidence**: Supplementary Table 2 has an "Acute GVHD > Organ involvement (Max stage)" block with separate Skin, Liver and Gut stage columns (0 to 4) for all 21 aGVHD patients. The TSV simply does not carry them. Copying the overall grade differs from the true organ stage in 11 of 14 gut-positive patients (84 of 105 gut-positive samples), 11 of 14 skin-positive patients (68 of 94 samples), and 0 of 2 liver-positive patients (0 of 11 samples). Example: patient 005 is overall grade III, gut stage 2, skin stage 1; patient 045 is overall II, gut stage 3.
   - **Impact**: VALUES. With the three stage columns added, Fujimoto moves into the grade-per-organ family alongside Artacho and DAmico, `gut_gvhd_stage` holds real organ stages, and Fujimoto drops out of the `gvhd_stage_note` mixed-scale caveat. `gut_gvhd`/`skin_gvhd`/`liver_gvhd` binaries would not change: stage > 0 reproduces AGVHD_Organ exactly.
   - **Suggested fix**: Add `AGVHD_Skin_Stage`, `AGVHD_Liver_Stage`, `AGVHD_Gut_Stage` (max stage) to the Fujimoto TSV from Supplementary Table 2, set `<organ>_gvhd_stage` from them, and record that these are maximum stages over the course of the disease.
   - **Confidence**: high (that the stages exist and that the values differ); the decision to adopt them is Sophie's.

2. **AGVHD_Severity is the maximum grade, not the grade at diagnosis**
   - **Where**: dictionary row `AGVHD_Severity`; R comment line 745 ("AGVHD_Severity the overall Glucksberg grade at diagnosis"); harmonized `agvhd_grade`.
   - **Repo says**: "Overall Glucksberg severity grade of aGVHD at diagnosis".
   - **Evidence**: Supplementary Table 2 column header is "Max grade", and it sits next to separate "Onset" and "Max" day columns. AGVHD_Severity equals Max grade for all 21 aGVHD patients. In 15 of 21 patients the Max day comes after Onset (for example patient 027: onset day 14, max day 41), so grade at onset and maximum grade are different quantities. The paper never names a grading system. The values agree with Glucksberg (and MAGIC) staging-to-grade rules for 20 of 21 patients (see finding 6).
   - **Impact**: DOCS. `agvhd_grade` values do not change, but anyone pooling it needs to know that Fujimoto contributes a maximum grade.
   - **Suggested fix**: Redefine it as "maximum overall aGVHD grade (I to IV) during follow-up; grading system not stated (consistent with Glucksberg)". Fix the R comment to match.
   - **Confidence**: high.

3. **AGVHD_Organ lists organs ever involved (max stage > 0), not organs involved at diagnosis**
   - **Where**: dictionary row `AGVHD_Organ` ("Organ system(s) affected by aGVHD at diagnosis"); R comment lines 746-748 ("the list of organs involved at diagnosis"); harmonized `gut_gvhd_day_rel_transplant` / `skin_` / `liver_` day columns (R lines 793, 796, 799).
   - **Repo says**: organs "involved at diagnosis"; "overall grade and onset day are applied to every organ named in the list".
   - **Evidence**: AGVHD_Organ matches the organs with "Organ involvement (Max stage)" > 0 in Supplementary Table 2 for 21 of 21 patients. No organ list at onset is reported anywhere. An organ named in the list may have become involved after the overall onset day. For example, patient 027 (Gut_Skin) has onset on day 14 and maximum on day 41.
   - **Impact**: DOCS. Organ binaries are unaffected. The organ day columns already carry the "limited" caveat in the workbook, but the code comment states the "at diagnosis" premise as fact, and that makes the gut day look more exact than it is: it is overall onset, and gut involvement on that day is not established.
   - **Suggested fix**: Reword the dictionary and R comment to "organs with any involvement (max stage > 0)". Add to the log that `gut_gvhd_day_rel_transplant` for Fujimoto is an earliest-possible (overall onset) day, not gut onset.
   - **Confidence**: high.

4. **Patients 011 and 032 are the same person (re-transplanted), but the crosswalk makes them two persons**
   - **Where**: harmonized `person` (make_person_crosswalk, R lines 458-471; lookup at line 779); dictionary row `Patient` ("unique per patient within this study").
   - **Repo says**: Patient is "unique per patient"; Natural-sort crosswalk to Fujimoto_01 ... Fujimoto_46.
   - **Evidence**: Supplementary Table 2 footnote: "§ Patient #32 was the same patient as #11, who was re-transplanted after underlying disease relapsed." Results: "One patient was recruited into our study twice because of having undergone two transplants". In the TSV, 011 is 62/M, MDS/MPN, Haplo, PB, RIC, TBI No, with 8 samples (pre to day42). 032 is 63/M, MDS/MPN, Haplo, PB, RIC, TBI Yes, with 7 samples (pre to day35). So the 46 "patients" are 46 transplants from 45 people.
   - **Impact**: VALUES. `person` should be shared if it is meant as a human identifier for the hierarchical random effect: 15 samples are currently split across two persons. Sample days remain relative to each transplant, which is correct.
   - **Suggested fix**: Map 011 and 032 to one `person` (for example via a crosswalk override) and keep the transplant distinction in a separate transplant/episode identifier, or at minimum record the fact in the dictionary and log so the analyst can add a shared effect. This is Sophie's call.
   - **Confidence**: high (fact); the coding choice is a decision.

5. **Cytolysin_Positivity: NA means "not applicable, no Enterococcus domination"; the dictionary's uncertainty note is wrong, and the assay basis is probably faecal**
   - **Where**: dictionary row `Cytolysin_Positivity` (meaning and UNCERTAIN note).
   - **Repo says**: NA "typically because no E. faecalis strains could be isolated"; "some Enterococcus_Dom = Yes patients also have NA"; positivity is from "Enterococcus faecalis strains isolated from the patient".
   - **Evidence**: Crosstab of the TSV: Enterococcus_Dom = No gives Cytolysin NA in 16 of 16 patients. Enterococcus_Dom = Yes gives No in 20 and Yes in 10 patients, with **0 NA**. The skill's conversion note for Supplementary Table 2 says blank cells are diagonal rules marking "not applicable", for example "the cytolysin positivity column for a patient without Enterococcus domination". The Discussion describes the 30 Enterococcus-dominant cases as 7/4/3/16 by aGVHD x cytolysin, which the TSV reproduces exactly, and calls this "faecal cytolysin positivity". Methods quantify cylL_L from "One nanogram of faecal DNA". So the strain-isolate basis the dictionary asserts is not stated in the paper. Isolation was only attempted from domination samples.
   - **Impact**: DOCS. The column is not harmonized.
   - **Suggested fix**: NA = not assessed because the patient had no Enterococcus domination (exactly coincident with Enterococcus_Dom = No). Describe positivity as cytolysin genes detected by PCR in the domination samples (described as faecal cytolysin positivity in the paper), and drop the E. faecium/NA speculation.
   - **Confidence**: high for the NA rule; medium for faecal DNA versus isolate as the assay basis.

6. **Source inconsistency: patient 045 has maximum grade II with gut stage 3**
   - **Where**: `AGVHD_Severity` for Patient 045, which feeds `agvhd_grade` (and `gut_gvhd_stage` under the current copy rule).
   - **Repo says**: n/a (copied as 2).
   - **Evidence**: Supplementary Table 2 row 045: Max grade II, Skin 0, Liver 0, Gut 3, onset day 5, max day 17. Under Glucksberg and MAGIC, gut stage 3 implies at least grade III. The other 20 aGVHD patients are all consistent with Glucksberg (for example skin 1-2 only gives I, gut 1 gives II, gut 2-3 gives III, liver 4 gives IV).
   - **Impact**: VALUES for 1 patient (9 samples) if Sophie chooses to correct or flag it. Otherwise DOCS.
   - **Suggested fix**: Leave the source value. Add a log note and possibly a QA flag. If finding 1 is adopted, `gut_gvhd_stage` = 3 for this patient regardless.
   - **Confidence**: medium (the table transcription matches the TSV, so this is the authors' own inconsistency rather than ours).

7. **AGVHD_TTE units are documented: days (resolve the UNCERTAIN note)**
   - **Where**: dictionary row `AGVHD_TTE` (UNCERTAIN note); Harmonization_Summary Fujimoto row 12 caveat ("day unit is inferred, not explicitly documented"); harm sheet note.
   - **Repo says**: "Units (days vs. weeks) are not explicitly stated".
   - **Evidence**: Supplementary Table 2 "Onset" column prints "day 2", "day 13", ... and equals AGVHD_TTE in 21 of 21 patients. It is never equal to the "Max" day where the two differ (0 of 15).
   - **Impact**: DOCS.
   - **Suggested fix**: State "days from stem cell transfusion (day 0) to aGVHD onset, from Supplementary Table 2 'Onset'". Remove the UNCERTAIN note and the "inferred" caveat. The remaining caveat is overall versus organ onset (finding 3).
   - **Confidence**: high.

8. **Workbook still contradicts code for Fujimoto GVHD targets (known owed edits, now partly resting on finding 1)**
   - **Where**: Harmonization_Summary Fujimoto rows 10-12 (`gut_gvhd` "yes | no"; `gut_gvhd_stage` "unavailable, Set NA"); Value_Map Fujimoto `gut_gvhd` rows (yes/no); Canonical_Schema row 11 key_rule "Overall aGVHD grade is not a substitute"; AUDIT/harm/Fujimoto.csv `AGVHD_Severity` has no harmonized_name, and `AGVHD_TTE` maps only to gut day. Code instead emits 1/0, copies the grade into the organ stages, and maps AGVHD_Severity to `agvhd_grade` and AGVHD_TTE to four day columns. Also no workbook rows exist for agvhd, skin, liver, transplant_type, conditioning_intensity or conditioning_tbi for Fujimoto.
   - **Repo says**: see above. The log lists these as "workbook edits still owed" (2026-08-17 entries), and CLAUDE.md defers them to the C5 batch.
   - **Evidence**: comparison of the three sources; code is what runs.
   - **Impact**: DOCS (already scheduled), with one twist: the Canonical_Schema rule ("Overall aGVHD grade is not a substitute") is the position that finding 1 would make achievable for Fujimoto. Decide finding 1 before C5 writes the copy-grade rule into the workbook.
   - **Suggested fix**: At C5, either write real organ stages (if finding 1 is adopted) or the copy rule with the gvhd_stage_note.
   - **Confidence**: high.

9. **Minor dictionary inaccuracies**
   - **Where**: dictionary rows `AGVHD`, `Enterococcus_Dom`.
   - **Repo says**: AGVHD is aGVHD "during the study follow-up period (through day 98 ± 3 post-transplant or hospital discharge)"; Enterococcus_Dom threshold "cited from prior literature (refs 7–10)".
   - **Evidence**: The day 98 ± 3 or discharge window is the stool-sampling window (Methods, "Patient cohort"). The paper never defines an aGVHD ascertainment window, and the observed onsets are days 2 to 44. The domination threshold cites refs 7 and 18 (Results: "on the basis of previous studies<sup>7,18</sup>"). Domination was in 89 samples from 30 cases, which the TSV reproduces at patient level (30 Yes).
   - **Impact**: DOCS.
   - **Suggested fix**: Say "aGVHD occurrence as reported in Supplementary Table 2 (observation window not stated; sampling ran to day 98 ± 3 or discharge)". Change the citation to refs 7 and 18.
   - **Confidence**: high (low importance).

## Checked, no issue

- `Timepoint` meaning: 'pre' is within 14 days before the start of conditioning, and dayN is weekly ± 3 days from transfusion day 0 (Methods "Patient cohort"). The harmonized `pre` -> `pre-conditioning` with `sample_day_rel_transplant` NA, and dayN -> N, are correct. Levels: pre 46, day0 38, day7 34, ... day98 2.
- `Baseline1` equals Timepoint == pre and `Baseline2` equals Timepoint == day0 exactly (46 and 38 samples). All 46 patients have a pre sample and 38 have day0. There are no duplicate Patient x Timepoint rows.
- `Sample Name` agrees with Patient and Timepoint, apart from two suffixed names (OCUBMT009_day14-2, OCUBMT010_day7-1) whose Timepoint is still clean. `id` equals `sample-id` in all 315 rows.
- `Age`, `Sex`, `Disease`, `Donor`, `Graft_Type`, `Conditioning_Intensity` (ASBMT definition, confirmed in Methods), `Conditioning_TBI`: all match Supplementary Table 2 per patient, and the percentages match Supplementary Table 1. CB donors are all unrelated (footnote ‡). Graft_Type maps to `transplant_type` correctly (BM, PB, CB), and AL maps to "acute leukemia, not otherwise specified".
- `AGVHD`: 21 positive and 25 negative patients (151 and 164 samples). The harmonized `agvhd`, `gut_gvhd`, `skin_gvhd` and `liver_gvhd` sample counts (151, 105, 94, 11) reproduce the log's verification table. Severity, TTE and Organ are NA exactly when AGVHD = 0, so the agvhd grade and day are effectively masked.
- `AGVHD_Treatment` and `AGVHD_ Response` values match the table. The abbreviations (mPSL, MSC, ATG, CR, NC = no change) match the footnote. Excluding AGVHD_Treatment from prophylaxis is correct (it is treatment).
- Excluded-patient gaps in Patient IDs: 18 of 64 enrolled patients were excluded (Results; Reporting Summary), which matches the dictionary.
- Death, relapse, cGVHD, end of observation, engraftment and prophylaxis: none are reported per patient in the paper, so NA is correct.

## Limits

- The TSV has 315 samples, and the paper reports 317 faecal samples from 46 cases. I could not identify the 2 missing samples (possibly related to the two suffixed sample names). This does not bear on any coding rule.
- I could not determine from the paper whether cytolysin status came from faecal DNA PCR or from isolates (finding 5, medium).
- I did not re-run the R harmonizer. Its effects were reasoned from the code and checked against counts recomputed from the TSV.
