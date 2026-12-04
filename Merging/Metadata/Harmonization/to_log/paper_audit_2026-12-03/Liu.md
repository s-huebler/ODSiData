# Liu (Liu2017) audit findings

Sources: paper.md (Methods, Table 1, Results), supplement.md (Supplementary File 3 Table S2/S3/S4), Supplementary File 4; dict/Liu.csv; harm/Liu.csv, Harmonization_Summary.csv, Value_Map.csv; harmonize_gvhd_metadata.R `harmonize_liu()` (lines 1068-1294) and helpers; harmonization_decisions.md; Merging/CLAUDE.md. All counts below are recipients (N=57 Patient rows) from liu_meta_qiime.tsv unless stated.

## Findings

1. **`infection_details` is the pre-baseline (pre-conditioning) infection description, not a post-transplant infection field; it should not feed `bloodstream_infection`.**
   - **Where**: dictionary rows `infection_details` and `infection_duringafter_transplant`; harmonized `bloodstream_infection` (R lines 1037-1066 `liu_bsi_col2_map`, 1170-1183); log 2026-08-18 "Secondary post-transplant outcomes" (Liu BSI bullets and uncertain-calls table).
   - **Repo says**: dict "Additional free-text details about post-transplant infections, supplementing infection_duringafter_transplant"; code "A recipient is BSI=1 if EITHER column maps to 1"; log "14 of 57 recipients are classified as BSI=1".
   - **Evidence**: `infection_details` is non-missing for exactly the 29 recipients with `infection_prior_to_transplant = yes` and missing for all 28 with `no` (29/0 vs 0/28 cross-tab). Supplementary File 3 Table S2 reports "Microbial Infection 30 Days Before Baseline 29 (50.9%)", with sub-categories "Pre-Transplant Infection: Bacteremia 5", "Pre-Baseline Infection: Sinusitis 2", "Clostridium difficile 2", "Neutropenia 3". Counting in `infection_details`: strings containing bacteremia 5, sinusitis 2, difficile 2, neutropenic 3. Exact match on all four. The strings themselves also read as pre-existing history ("hepatitis C", "oral hsv; hepatitis B", "appendicitis", "port infection"). Five recipients are BSI=1 only because of this column: 8582NVSS (Leuconostoc bacteremia), 9D0DVCHL (VRE bacteremia), BINEWAGB (hepatosplenic candidiasis), FPEBR7P4 (bacteremia), TNSJJS0H (colitis, bacteremia). Dropping the column gives 9/57 instead of 14/57.
   - **Impact**: VALUES (`bloodstream_infection` changes 1 to 0 for 5 of 57 recipients).
   - **Suggested fix**: Derive Liu BSI from `infection_duringafter_transplant` only. Redefine `infection_details` in the dictionary as "details of microbial infection in the 30 days before the baseline sample (companion to infection_prior_to_transplant)". Also fix the `infection_prior_to_transplant` window (finding 9).
   - **Confidence**: high

2. **`end_observation` gives day 100 and reason `death` for a recipient whose death day is unknown.**
   - **Where**: harmonized `end_observation_day_rel_transplant` / `end_observation_reason` (R lines 1151-1168); log 2026-08-18 end_observation entry ("CCHWVERY ... right_censor_time = 100 used, reason = death").
   - **Repo says**: "CCHWVERY has deceased=1 but time_to_death=NA (right_censor_time=100 used, reason still death)".
   - **Evidence**: CCHWVERY has deceased=1, time_to_death NA, etiology NA, right_censor_time=100. Table 1 "Time to death 272 (207)" matches the 17 recipients with a non-missing time_to_death (data mean 272.0, SD 206.2), so the authors also had no death day for this patient. Day 100 is the study's minimum follow-up landmark ("clinical follow-up at +100 days or later"), so it is a last-seen day, not a death day. Pairing it with reason `death` turns it into a death event at day 100 in any survival model built on these two columns. `death_day_rel_transplant` is correctly NA, so the two outputs disagree.
   - **Impact**: VALUES (1 recipient)
   - **Suggested fix**: Either set end_observation_day NA for this patient, or keep 100 with a distinct reason (for example `death, day unknown`, last known alive at 100). Note it in the log.
   - **Confidence**: medium

3. **cGVHD "blank = confirmed negative" rests on a circular argument. The paper never describes cGVHD, and some recipients had too little follow-up.**
   - **Where**: harmonized `cgvhd` (R lines 1092-1103); log "Liu blank `cgvhd_severity` is a confirmed negative".
   - **Repo says**: "All 57 recipients have either a stage (19) or a blank (38), so blank means no chronic GVHD rather than not recorded."
   - **Evidence**: The paper and supplements never mention chronic GvHD. Follow-up was designed around +100 days for acute GI GvHD ("a follow-up time set to capture most cases of acute gastrointestinal GvHD but is not ideal for mortality", Supp. File 3). Three recipients have right_censor_time < 100 (61, 69 and 87 days; all died) and all are coded cgvhd=0. 23 blank recipients have right_censor_time < 180. That a column is either filled or blank does not show that blank means negative.
   - **Impact**: VALUES (at least 3 recipients would be better NA; the rest is a documented judgement call)
   - **Suggested fix**: Set cgvhd NA where follow-up is under 100 days, or add a caveat that Liu cGVHD negatives are unverified and follow-up is short (mean right_censor_time 200.9 days).
   - **Confidence**: medium (for the <100-day cases); low for the broader point

4. **cGVHD scale is described as "Shulman-style" with no support.**
   - **Where**: R comment at line 280; log "cGVHD severity aligns two different instruments"; dictionary `cgvhd_severity` (which says NIH-consistent).
   - **Repo says**: "Liu reports Shulman-style 'Stage 1/2/3'".
   - **Evidence**: The Shulman classification is two-level (limited / extensive), not Stage 1/2/3. The paper gives no cGVHD grading system. The dictionary and the code/log also contradict each other (NIH vs Shulman).
   - **Impact**: DOCS (the 1/2/3 mapping is unchanged)
   - **Suggested fix**: Say "unspecified 3-level stage; instrument not reported".
   - **Confidence**: high

5. **The dictionary describes `agvhd` (any acute GvHD) as the paper's regression outcome. The paper's outcome is acute gastrointestinal GvHD.**
   - **Where**: dictionary row `agvhd` notes.
   - **Repo says**: "I would keep agvhd as the primary binary endpoint for analysis (it is the outcome in the paper's logistic regression models)".
   - **Evidence**: The abstract and Methods define the outcome as "acute gastrointestinal GvHD (agGvHD)". Table 1 has "Gastrointestinal (primary outcome) 19 (33.3%)". Data: agvhd_gut positive = 19, while agvhd = 1 for 30.
   - **Impact**: DOCS (the harmonizer correctly uses gut involvement for `gut_gvhd`, but the note could steer an analyst to the wrong endpoint)
   - **Suggested fix**: Say the paper's outcome is `agvhd_gut` (19/57) and that `agvhd` is any-organ aGVHD (30/57).
   - **Confidence**: high

6. **The dictionary `time_to_cgvhd` meaning is wrong.**
   - **Where**: dictionary row `time_to_cgvhd`.
   - **Repo says**: "Days from transplant to onset of chronic GvHD ... NA if cgvhd_severity=none".
   - **Evidence**: It equals time_to_agvhd in 78/79 rows (confirmed). 8 recipients with a cGVHD stage have no time, and 19 recipients without a stage have one. The code and log already exclude it correctly.
   - **Impact**: DOCS
   - **Suggested fix**: Rewrite the meaning as "duplicate of time_to_agvhd except one row; not a cGVHD onset time; unused".
   - **Confidence**: high

7. **Swapped engraftment summary statistics in the dictionary.**
   - **Where**: dictionary `days_to_platelet_engrafment` and `days_to_anc_engrafment` notes.
   - **Repo says**: platelet "mean 20.3 (7.37) ... 18.5 (6.45)"; ANC "mean 20.2 (11.1) ... 12.9 (4.41)".
   - **Evidence**: Table 1 gives ANC 20.3 (7.37) / 18.5 (6.45) and Platelet 20.2 (11.1) / 12.9 (4.41). Data: days_to_anc mean 20.3, SD 7.37; days_to_platelet mean 20.2, SD 11.07. The column values are correct; only the notes are swapped. The engraftment thresholds in the dictionary (and the target_cols comment at R lines 80-81: "ANC ≥ 500 ... 3 consecutive days", "platelets ≥ 20,000 untransfused") are not stated anywhere in the paper.
   - **Impact**: DOCS
   - **Suggested fix**: Swap the notes. Mark the thresholds as assumed or unreported for Liu.
   - **Confidence**: high

8. **Fabricated or incorrect Table 1 citations in the dictionary notes.**
   - **Where**: dictionary `relapsed`, `etiology_of_death`, `right_censor_time`.
   - **Repo says**: relapsed "Paper Table 1: 18 recipients (31.6%) relapsed"; etiology "Infection/Sepsis=44.4%"; right_censor_time "consistent with ... Table 1 mean follow-up 145 [121] days".
   - **Evidence**: Table 1 has no relapse row (18 (31.6%) is the "known to be deceased" row); data has relapsed=yes for 16. Table 1 gives Infection/sepsis 4 (22.2%); data has 4 infection/sepsis deaths (Sepsis, septic shock, Sepsis/ARDS/GVHD, aGVHD/Infection). All four Table 1 etiology counts (GvHD 2, infection 4, relapse 8, respiratory 4) reproduce from the data. right_censor_time mean is 200.9 (SD 144.7; alive-only 171.9), which does not match 145 (121), so the stated consistency does not hold. Three deaths have NA etiology (CCHWVERY, DMEOOJFG, XI91FUC4).
   - **Impact**: DOCS (right_censor_time feeds end_observation, but no transformation depends on matching Table 1)
   - **Suggested fix**: Correct these notes. Flag the right_censor_time vs Table 1 follow-up mismatch as unexplained.
   - **Confidence**: high

9. **The `infection_prior_to_transplant` timing reference is wrong.**
   - **Where**: dictionary row `infection_prior_to_transplant`.
   - **Repo says**: "clinically documented infection in the period prior to transplant".
   - **Evidence**: Table S2 gives "Microbial Infection 30 Days Before Baseline 29 (50.9%)"; data yes = 29. The window is the 30 days before the baseline stool sample, which was taken 0-7 days before conditioning. It is not the whole pre-transplant period.
   - **Impact**: DOCS (not harmonized; but see finding 1)
   - **Suggested fix**: "Microbial infection in the 30 days before the baseline (pre-conditioning) sample; details in infection_details."
   - **Confidence**: high

10. **Conditioning intensity: the dictionary label and the log's citation of the paper are wrong. The code mapping itself is supported.**
    - **Where**: dictionary `conditioning_intensity` and `chemotherapy_regimen` notes; log 2026-08-18 Conditioning "Liu Low → NMA"; R comment at lines 1189-1191.
    - **Repo says**: dict "Low intensity (reduced-intensity conditioning, RIC) ... High intensity (myeloablative conditioning, MAC)"; dict "myeloablative regimens = Bu/Cy or Cy/TBI; reduced-intensity = Flu-based"; log "The paper's Table 1 labels this group 'RIC (low)' parenthetically".
    - **Evidence**: Table 1 labels the levels only "Low / Intermediate / High". Methods calls them "low, reduced and high", which supports Intermediate→RIC and so the code's High→MAC / Intermediate→RIC / Low→NMA. Data cross-tab: Low = Flu/TBI 22 + Cy/ATG 2. Intermediate = Flu/Cy/TBI 9, Flu/Cy/Thio/TBI 7, Flu/Mel 5, Flu/Treo/TBI 3. High = Bu/Cy 7, Cy/TBI(12) 1, Flu/Cy/TBI(13G) 1. So Flu-based regimens appear at all three levels (one is High), contrary to the dictionary. The dictionary also says the paper skipped adjustment for regimen "due to collinearity with prophylaxis". The paper says it did not adjust for prophylaxis and stem cell source because both are paired with conditioning intensity.
    - **Impact**: DOCS
    - **Suggested fix**: Remove the "RIC" gloss on Low in the dictionary. Correct the log sentence to say the RIC label came from the dictionary, not the paper. Replace the regimen-to-intensity note with the cross-tab.
    - **Confidence**: high

11. **The decision log's transplant_type verification counts and donor description do not match the data.**
    - **Where**: log 2026-08-18 transplant_type, "Source value cross-tabulation" and "Liu donor rows".
    - **Repo says**: "Liu: pbsc (n=38), marrow (n=14), cord+cord (n=3)"; "Liu includes 22 bone marrow donor samples".
    - **Evidence**: Data donor_source: pbsc 33, cord+cord 21, marrow 3 (matches Table 1 33/3/21). The donors are HLA-matched sibling stem cell donors, sampled "0–7 days before administration of hematopoietic growth factors". Their recipients' grafts are 24 PBSC and 2 marrow among related-donor recipients (Table 1 sub-cohort: PBSC 21, marrow 1). They are not "bone marrow donors". The code maps by string, so outputs are unaffected.
    - **Impact**: DOCS
    - **Suggested fix**: Replace the counts with 33/3/21 and the donor description with "matched sibling stem cell donors (mostly PBSC)".
    - **Confidence**: high

12. **Wrong statements in the dictionary `donor_type` / `donor_source` notes.**
    - **Where**: dictionary rows `donor_type`, `donor_source`.
    - **Repo says**: "For cord+cord transplants, donor_type is always cord"; "The study's sub-cohort ... consists exclusively of recipients with related PBSC donors".
    - **Evidence**: donor_type × donor_source shows 2 cord+cord recipients coded `unrelated` (cord 19, unrelated 12, related 26; Table 1 prints cord 21, unrelated 9). Table 1 sub-cohort "Marrow 1 (4.55%)". Not currently harmonized, but relevant if a donor-relation covariate is added (the paper adjusts for "donor HLA-matched and related").
    - **Impact**: DOCS
    - **Suggested fix**: Correct both notes. If donor relation is ever harmonized, recode the 2 cord+cord/unrelated rows to cord.
    - **Confidence**: high

13. **The dictionary still cites Table 1 prophylaxis counts as cohort facts. The patient-level data, used by the code, are independently supported.**
    - **Where**: dictionary `cyclosporine` notes; R comment at lines 1110-1112; log "Liu label swap".
    - **Repo says**: dict "cyclosporine/MMF (N=21), tacrolimus/methotrexate (N=21), tacrolimus/MMF (N=13) per Table 1".
    - **Evidence**: Data: CsA/MMF 21, Tac/MMF 21, Tac/MTX 13, CsA/MTX 2. Extra support for the code's choice: (a) Tac/MMF pairs with Low intensity (21/21), as the Methods sentence "conditioning intensity is paired with GvHD prophylaxis" implies. (b) Related-donor recipients in the data have Tac/MTX 10, Tac/MMF 14, CsA/MTX 2. Table 1's sub-cohort Tac/MTX 12 cannot be a subset of 10, but the transposed reading (Tac/MMF 12, Tac/MTX 9) fits.
    - **Impact**: DOCS
    - **Suggested fix**: Update the dictionary note to the patient-level counts and add the sub-cohort argument to the log.
    - **Confidence**: high

14. **`agvhd_severity` dictionary note: the "Glucksberg grades 0/1-2/3-5" claim is unsupported, and the data explain Table 1's odd "3–5" bin.**
    - **Where**: dictionary `agvhd_severity`; `parse_liu_agvhd_grade()` (R lines 264-278).
    - **Repo says**: "Paper Table 1 reports Glucksberg grades 0/1-2/3-5".
    - **Evidence**: The paper says IBMTR grading (whose index is A–D) and never says Glucksberg. Data: Grade I 5 + Grade II 13 = 18 = Table 1 "Grade 1–2". Grade III 2 + Grade IV 1 + yes 8 + suspected 1 = 12 = Table 1 "Grade 3–5". The authors evidently put the 9 ungraded cases in a top "5" bin, which supports the code's decision to treat yes/suspected as ungraded (NA) rather than mild. The code is correct; only the note needs fixing.
    - **Impact**: DOCS
    - **Suggested fix**: Replace the note with the reconciliation above. Say the source values are Roman-numeral grades I–IV despite the IBMTR citation.
    - **Confidence**: medium-high

15. **The workbook contradicts the code on Liu (stale round-1 workbook).**
    - **Where**: harm/Harmonization_Summary.csv Liu rows 1-18; Value_Map.csv; Coverage.csv; README_Harmonization.csv.
    - **Repo says**: `gut_gvhd_stage` "unavailable, Set NA"; binaries "yes | no"; study "Liu2017"; `gut_gvhd` from `agvhd_gut`.
    - **Evidence**: The code emits 1/0, study "Liu", `gut_gvhd_stage` = overall grade for gut-positive recipients (gvhd_stage_note), `gut_gvhd` from `agvhd_organ`, and about 25 further Liu targets (timepoint, conditioning, prophylaxis, organ/cGVHD triples, engraftment, end_observation, BSI) that have no workbook rows. The log lists these as "workbook edits still owed".
    - **Impact**: DOCS (for the workbook; the R output is authoritative)
    - **Suggested fix**: Regenerate the Liu workbook rows from the code at C5. Flag that `gut_gvhd_stage` for Liu is an overall grade, not an organ stage.
    - **Confidence**: high

16. **BSI judgement call: "CNS" read as central nervous system rather than coagulase-negative staphylococci.**
    - **Where**: `liu_bsi_col1_map` (R lines 1009 and 1024); log uncertain-calls table.
    - **Repo says**: "CNS = central nervous system in context of other viruses, not CoNS bacteremia".
    - **Evidence**: The same source column uses "CNS bacteremia" (row "neutropenic fever, septic knee, CNS bacteremia, cellulitis"), so in this dataset's vocabulary "CNS" is an organism (CoNS). In both disputed strings ("CMV, CNS, rhinovirus"; "pneumonia, oral candida, CNS, rhinovirus") "CNS" sits in a list of organisms, and CoNS is usually reported from blood cultures. Two recipients affected. CoNS single cultures are often contaminants, so this stays a judgement call. The stated rationale, however, conflicts with the source's own usage.
    - **Impact**: VALUES (possible, 2 recipients)
    - **Suggested fix**: Ask Sophie. At minimum, correct the rationale in the log to say CNS likely means CoNS, call deliberately kept at 0 because no bloodstream site is named.
    - **Confidence**: low

17. **Minor: one aGVHD-positive recipient has no onset day while `time_to_cgvhd` carries 131.**
    - **Where**: harmonized `agvhd_day_rel_transplant` / `skin_gvhd_day_rel_transplant` (R line 1084).
    - **Evidence**: The only row where time_to_agvhd ≠ time_to_cgvhd is a recipient with agvhd_organ "skin, oral", Grade II, cGVHD Stage 3, time_to_agvhd NA, time_to_cgvhd 131. Both "oral" recipients carry a cGVHD stage (Stage 3, Stage 1); oral involvement is classically a chronic manifestation. Whether 131 is this patient's acute or chronic onset cannot be resolved from the paper.
    - **Impact**: VALUES (possible, 1 recipient; currently NA, which is the conservative choice)
    - **Suggested fix**: Leave NA. Note the row in the log.
    - **Confidence**: low

18. **Minor dictionary citation slips.**
    - **Where**: dictionary `gi_history_details`, `cgvhd_severity`, `time_to_agvhd`.
    - **Evidence**: The GI/hepatic association is in Supplementary File 3 Table S2 (P = 0.0035; 43 (75.4%) = 43 non-missing recipients in the data), not Supplementary File 4. cgvhd_severity lists a value "none" that does not exist (blank instead). time_to_agvhd says "NA if agvhd=0", but it is also NA for 1 of 30 aGVHD-positive recipients (finding 17).
    - **Impact**: DOCS
    - **Suggested fix**: Correct the wording.
    - **Confidence**: high

## Checked, no issue
- `gut_gvhd`: organ-list rule (gut + upper gut) gives 19 positive, 38 negative, 22 donor NA. This equals `agvhd_gut` and Table 1 "Gastrointestinal (primary outcome) 19 (33.3%)". Skin = 13 (Table 1 prints 12 but 22.8% = 13/57) and liver = 3 match Table 1.
- `agvhd`: 30 positive / 27 "None documented" = Table 1 Grade 0 27. The grade parse (no→0, I–IV→1–4, yes/suspected→NA) is supported by the Table 1 bins (finding 14).
- `death`: 18 deceased = Table 1. `death_day_rel_transplant` (17 non-missing, mean 272.0 / SD 206.2) = Table 1 272 (207). The NYYC95BI choice of 345 over 365 is sound.
- `cause_of_death` recodes: all Table 1 etiology counts reproduce from the source strings.
- `relapse` (16 yes) and `relapse_day_rel_transplant` masking: 3 relapsed recipients lack a day and stay NA.
- `age` (mean 57.7, SD 13.24), `sex` (39 male) and BMI ≥ 30 (18) match Table 1. `disease` counts match Table 1 exactly, and the abbreviation expansions (TCL, HD = Hodgkin) match the Table 1 legend.
- `transplant_type` mapping from `donor_source` (33/3/21 = Table 1).
- `gvhd_prophylaxis` / `_cni` from the one-hot columns (finding 13 adds support).
- `conditioning_intensity` mapping, `conditioning_regimen` tokenization, and TBI/ATG flags against the regimen × intensity cross-tab.
- Engraftment flags and days: 55 yes with day; the 2 "no" (QOHVF823, XI91FUC4) have no day.
- `timepoint = pre-conditioning` for recipients (baseline = 0–7 days before conditioning). For donor rows this is a convention (donors were sampled before G-CSF, not before conditioning) already decided with Sophie (Liu/Orberg donor rule in CLAUDE.md), so not re-argued.
- `cgvhd_severity` is not a disguised gut stage, despite having 19 non-missing values = 19 gut-positive recipients. Cross-tab with agvhd_gut is 3/0/1 positive vs 6/5/4 negative for Stage 1/2/3.

## Limits
- I could not verify the CCHWVERY death day, the meaning of right_censor_time (its mean of 200.9 does not match Table 1's 145 follow-up), or the cGVHD instrument; the paper is silent on all three.
- The `sample_source` column decided in CLAUDE.md is not yet in the R code. I did not audit it because it is pending round 2 Phase C.
- I did not run the R harmonizer; code behaviour was checked by reading the code and reproducing the logic in pandas.
