# Artacho audit findings

Sources used: paper skill `artacho2024-paper` (paper.md Methods "Study design and sample collection", Results p.3 and "Taxonomic changes associated with the grade of GVHD...", Table S1 CSV with footnotes, Table S4 footnotes, Conversion notes), `AUDIT/dict/Artacho.csv`, `AUDIT/harm/*.csv`, `harmonize_gvhd_metadata.R` lines 488-567, `harmonization_decisions.md`, `Merging/CLAUDE.md` (no Artacho-specific round 2 decisions). Data checks run in pandas on `artacho_meta_qiime.tsv` (172 rows, 105 patients) joined to Table S1 by Patient = Patient.ID.

Table S1 is the source of the TSV's clinical columns: all 105 patients match S1 exactly on Age, Gender, Disease, Type.of.tranplant, Transplant.source, Myelosuppression, Parenteral.Nutrition, Mucositis, sample.pre, sample.post, Omic.analysis.pre, GVHD_grade, and the three organ grades (0 mismatches each); date.of.transplant equals the S1 Excel serial converted with the 1899-12-30 origin for 105/105. So the S1 footnotes decode the TSV columns directly.

## Findings

1. **Myelosuppression is conditioning intensity, not a toxicity outcome**
   - **Where**: dictionary row `Myelosuppression`; harmonized `myelosuppression` and `conditioning_intensity`; code lines 498-509 (comment "Myelosuppression ... is a toxicity outcome ... Do not map it to any conditioning column") and `myelo_artacho` line 509 plus `myelosuppression = myelo_artacho` line 560; log entries "Conditioning variables" (Artacho row and "Artacho Myelosuppression" bullet) and "Secondary post-transplant outcomes" (Artacho myelosuppression 0->0, 1->1; "correctly excluded from conditioning").
   - **Repo says**: dictionary "Binary indicator of myelosuppression during the transplant course. 0 = absent; 1 = present"; code/log "a toxicity outcome observed during the transplant course — it is NOT a description of the preparative regimen".
   - **Evidence**: Table S1 footnote (e) on the `Myelosuppression` header: "0 = complete; 1 = reduced". Methods: metadata collected included "(iii) conditioning intensity, either reduced or complete [71]" (ref 71 = Bacigalupo 2009, "Defining the intensity of conditioning regimens"); Myelosuppression is the only column in S1 that can carry item (iii). Table S4 footnote (e): "reduced myelosuppresion treatment ... intense myelosuppression treatment". Data: code 1 patients are much older (n=45, mean age 54.6, median 57.9) than code 0 (n=60, mean 39.1, median 40.0), the expected RIC vs MAC age pattern. Samples: 98 code 0, 74 code 1.
   - **Impact**: VALUES. `myelosuppression` currently has 74 "1" / 98 "0" events that are not myelosuppression events; `conditioning_intensity` is all NA but is recoverable for all 172 samples.
   - **Suggested fix**: `conditioning_intensity`: 0 -> MAC, 1 -> RIC (caveat: "reduced" per Bacigalupo may include NMA, not separable); set Artacho `myelosuppression` to NA. Rewrite dictionary meaning, code comment, and both log entries.
   - **Confidence**: high

2. **Parenteral.Nutrition = "No" is mapped to "enteral" without support**
   - **Where**: harmonized `nutrition`; code lines 518-524 (`pn_flag == "no" ~ "enteral"`); log "nutrition" per-study rule and bullet "No=75 patients (enteral)"; dictionary row `Parenteral.Nutrition`.
   - **Repo says**: "Yes → parenteral; No → enteral".
   - **Evidence**: Methods list only "(v) parenteral nutrition"; Table S1 has a Yes/No `Parenteral.Nutrition` column and nothing on enteral or tube feeding; Table S4 footnote (c) defines the groups only as "did not receive parenteral nutrition" vs "did received parenteral nutrition". "No" means no PN, which in adult allo-HSCT is most often oral intake, not enteral tube feeding. Data: 126 samples (75 patients) currently get `enteral`. Also, the flag is patient-level over the transplant course with no timing, yet all 104 pre-transplant samples get a value (29 `parenteral`, 75 `enteral`), which reads as nutrition at the time of sampling.
   - **Impact**: VALUES (126 samples get `enteral`; this pools with DAmico's true EN arm).
   - **Suggested fix**: map No -> NA (or add a distinct level such as `no parenteral` if Sophie wants to keep the contrast); note it is a patient-level, course-wide flag. Dictionary: "parenteral nutrition", not "total parenteral nutrition (TPN)".
   - **Confidence**: high that "enteral" is unsupported; the replacement is Sophie's call

3. **gut_gvhd_grade is lower-GI only (LGI), so upper-GI involvement is not captured**
   - **Where**: dictionary row `gut_gvhd_grade`; harmonized `gut_gvhd` / `gut_gvhd_stage` (code lines 495-497, 553-554); workbook Harmonization_Summary row 10-11.
   - **Repo says**: "Lower gastrointestinal (gut) acute GVHD organ-stage grade ... Renamed from LGI_GVHD_grade" (the dictionary is right); harmonization treats it as gut involvement generally. Round 1 (Liu) and round 2 combine upper and lower GI in `gut_gvhd`.
   - **Evidence**: Table S1 header `LGI_GVHD_grade (h)`; Results: "22 patients that developed LGI-GVHD included in the analysis, 19 did also develop GVHD in other organs (14 in the skin, 2 in the liver, and 3 in both) ... exclusively in the gut (N = 3) ... (N = 13) exclusively ... in the skin". Data, among the 67 patients with paired 16S samples: gut_gvhd_grade > 0 in 22; +skin only 14, +liver only 2, all three 3, gut only 3, skin only 13. This reproduces the paper exactly, so the column is LGI.
   - **Impact**: DOCS (values unchanged; Artacho `gut_gvhd = 0` cannot exclude upper-GI-only aGVHD, unlike Liu's combined definition).
   - **Suggested fix**: add a caveat to the Artacho `gut_gvhd` rule: "lower GI stage only; upper GI not recorded".
   - **Confidence**: high

4. **GVHD_grade grading system and timing are mis-stated**
   - **Where**: dictionary rows `GVHD_grade`, `gut_gvhd_grade`, `skin_gvhd_grade`, `liver_GVHD_grade` ("Glucksberg scale"; "likely reflects peak grade"); code comment target_cols "composite Glucksberg/IBMTR grade".
   - **Evidence**: Methods: "Acute GVHD was defined and graded according to standard criteria [72]", ref 72 = Rowlings 1997, "IBMTR Severity Index for grading acute GVHD: retrospective comparison with Glucksberg grade". Grades are given as I–IV (Results: "47 ... developed moderate/severe acute GVHD (grades II–IV)"; data reproduce 47 patients with grade >= 2). Recomputing a Glucksberg-style grade from the organ stages matches the recorded grade for 101/105 patients; the 4 exceptions are patients 5, 16, 76 (gut stage 2, recorded grade II, table gives III) and 98 (gut stage 4, recorded grade III; also flagged in the supplement Conversion notes). Timing: Results "All samples were collected before GVHD development"; the paper treats the grade as the subsequent ("future") aGVHD outcome and does not say peak vs other.
   - **Impact**: DOCS (agvhd_grade is copied as-is).
   - **Suggested fix**: dictionary: "aGVHD grade I–IV per 'standard criteria' citing the IBMTR/Glucksberg comparison (Rowlings 1997); consistent with Glucksberg staging in 101/105; patient 98 has gut stage 4 with grade III"; replace "likely peak" with "post-sampling aGVHD outcome; all 16S samples precede onset".
   - **Confidence**: medium

5. **Disease codes OAL and BMA are no longer uncertain; MM and MPS definitions**
   - **Where**: dictionary row `Disease` notes; Harmonization_Summary row 6 caveat; Value_Map BMA/OAL notes.
   - **Repo says**: "OAL = other acute leukemia (inferred); BMA = bone marrow aplasia / aplastic anemia (inferred)"; "should be verified if a source codebook becomes available".
   - **Evidence**: Table S1 footnote (b): "other acute leukemias (OAL) ... bone marrow aplasia (BMA)"; also "Multiple Myeloma & Plasma cell disorders (MM)", "Myeloprolypherative syndromes (MPS)", AML = "Acute myeloblastic leukemia". The current harmonized labels are correct.
   - **Impact**: DOCS
   - **Suggested fix**: drop the UNCERTAIN/inferred notes and cite Table S1 (b); optionally note that MM includes plasma cell disorders.
   - **Confidence**: high

6. **Omic.analysis decode and Age reference point are documented in the paper**
   - **Where**: dictionary rows `Omic.analysis.pre`, `Omic.analysis.post`, `Age`; Harmonization_Summary row 5 caveat.
   - **Repo says**: decode "inferred ... not explicitly defined"; age "reference point not documented".
   - **Evidence**: Table S1 footnote (g): "A = amplicon sequencing of 16s rRNA gene; S = shotgun sequencing; M = metabolomic analysis". Results: "average age of 45.76 ± 13.23 years at the date of transplant" (data: 45.76, SD 13.23, 59 male, matching).
   - **Impact**: DOCS
   - **Suggested fix**: remove UNCERTAIN; Age = age at transplant (paper Results); keep the "A." / "A..M" artifact notes (also in the supplement Conversion notes).
   - **Confidence**: high

7. **Sample structure statements in the dictionary are wrong**
   - **Where**: dictionary rows `Patient`, `sample.post`.
   - **Repo says**: Patient "each patient contributes one pre- and one post-transplant sample row. Not a clinical record number — assigned during data curation"; sample.post "NA for 35 ... who did not contribute a post-transplant sample".
   - **Evidence**: TSV has 104 pre and 68 post rows; 67 patients are paired. Patient 48 has no pre 16S row (Omic.analysis.pre = "S", shotgun only). 70 post samples were collected (35 NA, matching the paper's "N = 70"), but patients 54 and 57 post are "S" only, so 68 post 16S rows. `Patient` is the paper's Table S1 Patient.ID (1-105), also encoded in Library Name (verified 172/172).
   - **Impact**: DOCS
   - **Suggested fix**: correct the row-structure sentence and the provenance of Patient.
   - **Confidence**: high

8. **Timepoint post-day range in the log is wrong**
   - **Where**: log "New target column `timepoint`", bullet "Artacho pre/post" ("splits `post` (days 11-15)").
   - **Evidence**: post Timepoint values 11-17 (11:2, 12:5, 13:9, 14:38, 15:7, 16:4, 17:3). Bins come out as: pre rows 8 pre-conditioning, 74 conditioning, 22 transplant; post rows 16 pre-engraftment, 52 engraftment. The rule itself is applied correctly; Timepoint equals sample.pre/sample.post by class for 172/172.
   - **Impact**: DOCS
   - **Suggested fix**: "days 11-17".
   - **Confidence**: high

9. **Workbook rows for Artacho are stale against code and log (already logged as owed)**
   - **Where**: Harmonization_Summary rows 10-18 and Value_Map (gut_gvhd 0 -> "no", 1-4 -> "yes"; `relapse_time_rel_transplant`); per-study sheet `Artacho` has no harmonized_name for GVHD_grade, skin/liver grades, Timepoint -> timepoint, Parenteral.Nutrition, Transplant.source, Myelosuppression, Mucositis.
   - **Evidence**: code emits 1/0 and the agvhd, skin, liver, timepoint, nutrition, transplant_type, myelosuppression and mucositis columns; the log lists these as "Workbook edits still owed" (C5 batch per CLAUDE.md).
   - **Impact**: DOCS (code is what runs)
   - **Suggested fix**: when the C5 batch is done, apply findings 1 and 2 at the same time, so the owed edits do not copy the wrong Myelosuppression and enteral rules into the workbook.
   - **Confidence**: high

## Checked, no issue
- `sample-id`, `Library Name` -> Patient and pre/post (172/172 consistent); person crosswalk source `Patient`.
- `Gender` F/M -> female/male (59 M, matches paper).
- `Transplant.source` 1 = BM, 2 = umbilical cord, 3 = PB (S1 footnote d); counts 79/25/1 match Results exactly; `transplant_type` mapping correct; `Tranplant_Type` agrees 105/105.
- `Type.of.tranplant` codes 2/4/5/6 match S1 footnote (c); `Donor_Type` agrees 105/105.
- `date.of.transplant` -> `transplant_date` (105/105 equal to S1 serial dates); `sample_date` = transplant date + Timepoint; `sample_day_rel_transplant` = Timepoint.
- `agvhd` = GVHD_grade > 0 (93/172 samples); organ binaries stage > 0 (gut 58, skin 81, liver 16 samples) match the log counts; no organ > 0 with grade 0 and no grade > 0 with all organs 0.
- `Mucositis` Yes/No -> 1/0 (15/172 samples); the paper only says "development of mucositis" with no grade or window, so the existing UNCERTAIN note stands.
- All *_day_rel_transplant GVHD columns NA: correct, no onset date in source; the paper confirms all samples precede GVHD onset.
- No GVHD prophylaxis, TBI, regimen drug, death, relapse or follow-up data in the paper or S1: NA is correct for those.

## Limits
- Whether "reduced" in S1 footnote (e) includes non-myeloablative regimens cannot be resolved from the paper; RIC is the closest canonical level.
- The 4 grade/stage inconsistencies (patients 5, 16, 76, 98) cannot be resolved from the paper; recorded values left as-is.
- Antibiotic exposure (Table S2) exists in the paper but is not in the TSV; not audited because there is no target column.
