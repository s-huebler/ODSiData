# Ingham audit findings

Sources: paper skill ingham2019-paper (paper.md, supplement.md Table S1, Figure S6 image), AUDIT/dict/Ingham.csv, AUDIT/harm/*.csv, harmonize_gvhd_metadata.R `harmonize_ingham()` (lines 807 to 980), harmonization_decisions.md, Merging/CLAUDE.md (no Ingham round 2 decisions). Data counts computed with pandas on ingham_meta_qiime.tsv (97 rows: 96 fecal samples from 30 patients plus 1 blank).

Table S1 has a separate column for the 30 patient subcohort with 16S data. The TSV matches that column on sex, age, donor type, stem cell source, ATG, TBI, aGvHD II to IV, deaths, NRM and relapse. So the subcohort column is the right comparator below.

## Findings

1. **cGVHD harmonized as a confirmed all-negative, but the paper reports cGVHD in this subcohort**
   - **Where**: dictionary row `cgvhd`; harmonized `cgvhd` (code l.829 `cgvhd_event`, l.937); log entry "2026-08-17 Time-to-event outcome blocks…", bullet "Ingham cGVHD is a real all-negative" (l.225) and per-study table l.178
   - **Repo says**: "constant 0 across the cohort, so Ingham contributes 96 confirmed cGVHD negatives"; dict "did the patient develop chronic GvHD (0 = no)"
   - **Evidence**: Table S1 "Chronic GvHD within 24 months": 8 of 37 overall, **5 of 30 in the subcohort**. Fig. 6 legend: "Patient P24 developed chronic GvHD on day + 187". In the TSV `cgvhd` is 0 for all 96 samples and also for P24. Whatever registry field this is, it is not "ever developed cGVHD".
   - **Impact**: VALUES. 96 samples are coded `cgvhd = 0`. At least 5 patients are wrong, and they cannot be identified except P24.
   - **Suggested fix**: Set Ingham `cgvhd` to NA, or set P24 = 1 with `cgvhd_day_rel_transplant = 187` and all other patients NA. Rewrite the log bullet and the dict meaning, for example "source flag contradicts Table S1, unreliable".
   - **Confidence**: high

2. **The "metadata-less row" is the negative extraction control, not a patient sample**
   - **Where**: harmonized output (all columns) for `ERR2666947`; code comments l.836 to 837, 873 ("one metadata-less row"); log l.402, 423, 459, 560 ("one genuinely missing row"); Harmonization_Summary row 3 ("One sample row has missing patient metadata"); Merging/CLAUDE.md `sample_source` rule ("Every other study: `patient`")
   - **Repo says**: the row is treated as a patient sample with missing clinical data
   - **Evidence**: TSV `sample_title` = `negative_control`, `library_name` = Sample98, and `patient` is NA. Methods: "DNA from fecal samples and a blank control were isolated…". The conversion notes say the R reports' 98 samples "include the negative extraction control".
   - **Impact**: VALUES. Under the round 2 rule this row gets `study = Ingham` and `sample_source = patient`, so it enters merged analyses as a fecal sample.
   - **Suggested fix**: Exclude it from the harmonized metadata, or give it its own `sample_source` level (for example `control`), and test for it. Correct the "metadata-less" wording in the code comments, log and workbook.
   - **Confidence**: high

3. **cause_of_death is left as raw codes because the "legend is absent", but the legend is in the dictionary and matches the paper**
   - **Where**: harmonized `cause_of_death` (code l.941 to 945); Harmonization_Summary row 15; Value_Map row "Ingham,cause_of_death" ("Clinical decoding intentionally deferred because the code legend is absent"); workbook sheet Ingham, row `cause_of_death`, notes
   - **Repo says**: Summary: "The coding legend is not present in the supplied dictionary." Workbook note: "70 may = GVHD, 10 = relapse/progression, 22 = infection, 900 = other/unknown"
   - **Evidence**: The dict row (from Explanation_of_data.docx) gives 10 = graft rejection or failure, 22 = fungal infection, 60 = chronic GvHD, 70 = recurrence or persistence of primary disease, 900 = other. The data and paper agree with that legend:
     - P24 has code 10, and the Fig. 6 legend says P24 "died on day + 784 due to graft rejection after re-transplantation".
     - P09, P10 and P30 have code 70 and all have `relapse = 1`. Fig. 6 says P30 "died on day + 192 after relapse on day + 77".
     - P02 has code 22, died on day 9, and is the only `tx_death = 1` (Table S1 subcohort NRM = 1).

     The workbook note's guesses (70 = GVHD, 10 = relapse) are the reverse of the legend.
   - **Impact**: VALUES. 6 deaths (19 sample rows) would get text labels instead of `EBMT_code_<n>`. Anyone using the workbook note would read relapse deaths as GVHD deaths.
   - **Suggested fix**: Decode 10 to "graft rejection or failure", 22 to "fungal infection", 70 to "relapse", 900 to "other". Delete the speculative workbook note. Also, the dict counts "10 (n=3)… 70 (n=14)" are sample counts. The patient counts are 10: 1, 22: 1, 70: 3, 900: 1.
   - **Confidence**: high on the legend fitting the data; medium on whether to decode (this was a round 1 call, but it rested on a factual error)

4. **conditioning_serotherapy includes the unexplained `X10Ab`, which adds 2 patients beyond the paper's ATG count**
   - **Where**: harmonized `conditioning_serotherapy` (code l.872 to 878); log conditioning per-study table l.591 ("`X10Ab` (anti-CD10)"); dict `X10Ab` (UNCERTAIN)
   - **Repo says**: serotherapy = `X197ATGmm == 1 | X10Ab == 1`
   - **Evidence**: Table S1 lists only "Anti-thymocyte globulin treatment" (23 of 30 in the subcohort). `X197ATGmm == 1` for exactly 23 patients (72 samples). `X10Ab == 1` for 10 patients, and P17 and P22 (both sibling-donor AML) have `X10Ab = 1` with no ATG. With the OR rule, serotherapy covers 25 patients (78 samples). Neither the paper nor the docx names an antibody agent. "Anti-CD10" in the log has no source.
   - **Impact**: VALUES. 6 samples (P17, P22) change from 1 to 0 if `X10Ab` is dropped.
   - **Suggested fix**: Derive serotherapy from `X197ATGmm` alone until field 10 is identified, or set P17 and P22 to NA. Remove "anti-CD10" from the log.
   - **Confidence**: medium

5. **P29's sampling dates contradict its timepoint by 14 days; P24 is off by 1 day**
   - **Where**: harmonized `sample_date` (l.922) against `sample_day_rel_transplant` (l.812, from `timepoint`), and `transplant_date`
   - **Repo says**: `sample_date` is parsed from `sampling_date`; the day comes from `timepoint`; the two are never cross-checked
   - **Evidence**: `sampling_date − transplant_date` differs from `timepoint` in 6 samples:
     - P29 (pre, w4, w5): `timepoint` −12, 31, 35; dates give −26, 17, 21.
     - P24 (pre, w3, w5): `timepoint` −19, 21, 34; dates give −20, 20, 33.

     For both patients `censor` places data extraction on 2016-10-06, the same date as every other patient, so `transplant_date` is internally consistent. Figure S6 (P29 panel) plots the samples at about −12, 31 and 35 with aGvHD onset at about day 20 (= `agvhd_date − transplant_date`). So the authors' timeline uses `timepoint`, and the harmonized `sample_day_rel_transplant` and `agvhd_day_rel_transplant` agree with the paper. The P29 `sampling_date` values look wrong. Sample titles w4 and w5 also fit 31 and 35, not 17 and 21.
   - **Impact**: VALUES. Three P29 `sample_date` values do not equal `transplant_date + sample_day`, which breaks the schema's "exactly derived" consistency. P24.w3 sits on the bin boundary: `timepoint` 21 gives follow-up, the dates give 20 (engraftment). The harmonizer uses 21, which matches the w3 window (days 18 to 24) and is fine.
   - **Suggested fix**: Add a QA check that `sample_date − transplant_date == sample_day_rel_transplant`. For P29, set `sample_date` to NA (or to `transplant_date + timepoint`) and log it. Leave P24 with a note.
   - **Confidence**: medium (P29 direction), high (that the inconsistency exists)

6. **Disease mapping misses labels that the vocabulary already covers**
   - **Where**: harmonized `disease`; `harmonize_disease()` l.327 (`key == "JMML"`) and l.353 (`key == "NHL"`), both exact matches; Value_Map lists only 5 of 16 labels
   - **Evidence**: I ran the function's regex chain on all 16 source labels. 7 labels (7 patients) fall through to lower-cased raw text:
     - `JMML (Juv CML) (Ph neg.)` (P24); the vocabulary has "juvenile myelomonocytic leukemia".
     - `NHL, diffuse large cell` (P10); the vocabulary has "non-Hodgkin lymphoma".
     - `Precurser T-lymphoblastic lymphoma/leukemia` (P30)
     - `Unspecified leukemia` (P06)
     - `Osteopetrosis…` (P12)
     - `CD40 ligand deficiency…` (P13, P14, P20)
     - `Hurler syndrom (IH)` (P15)
   - **Impact**: VALUES. 7 of 30 patients get non-canonical disease labels. The first two are clear misses.
   - **Suggested fix**: Change the JMML and NHL tests to `str_detect(key, "\\bJMML\\b")` and `str_detect(key, "^NHL\\b")`. Decide the vocabulary for T-LBL (ALL or lymphoma), unspecified leukemia, and the 3 non-malignant labels (add terms or map to "other"). List all 16 labels in Value_Map.
   - **Confidence**: high (the misses), judgement (the new terms)

7. **BMT.No: wrong count, and it conflicts with the paper's first-HSCT inclusion**
   - **Where**: dictionary row `BMT.No` (not harmonized)
   - **Repo says**: "2 = second allogeneic transplant … 5 patients with value 2"
   - **Evidence**: Only 1 patient (P03, SCID) has `BMT.No = 2`, across 5 samples. Methods: "We recruited 37 children … undergoing their **first** myeloablative allogeneic HSCT". The P03 samples are weekly w1 to w5 after `transplant_date` 13-09-2010.
   - **Impact**: DOCS. If the "second transplant" reading were correct, P03's day 0 and sample days would refer to a second transplant. That cannot be resolved from the paper.
   - **Suggested fix**: Correct the count to "1 patient (P03), 5 samples" and note the conflict with the paper's inclusion criterion.
   - **Confidence**: high (count), low (meaning)

8. **The conditioning open question cites TBI doses that are not in the data**
   - **Where**: log "2026-08-18 Conditioning variables", bullet "DAmico all MAC" (l.597), QA table `ingham_mac_tbi_dose_check`
   - **Repo says**: "3 such rows exist (P23, P25, P27 with doses 400–450 cGy single-fraction)"
   - **Evidence**: In the TSV, P23, P25 and P27 have `Total.dose.of.TBI.in.cGy = 200` and `FracTBI = 0` (single 2 Gy with Cy; all three have severe aplastic anemia). The only dose values in the data are 200 and 1200. The paper says "All patients received pretreatment with a myeloablative conditioning regimen". Table S1 groups these 3 under "TBI + CY".
   - **Impact**: DOCS. MAC is unchanged and is supported by the paper's own label.
   - **Suggested fix**: Correct the doses to 200 cGy and close the open question, citing Methods ("myeloablative conditioning … starting on day − 7").
   - **Confidence**: high

9. **The transplant_type verification counts in the log are wrong**
   - **Where**: log "2026-08-18 transplant_type", Verification (l.459)
   - **Repo says**: "Ingham: BM (n=56), PBSC (n=28), UC (n=9), BM_UC (n=3)"
   - **Evidence**: Sample counts in the TSV are BM 82, UC 12, PBSC 1, BM_UC 1 (the BM_UC sample is ERR2666891, P12). Patient counts are 25 / 3 / 1 / 1, which matches Table S1's subcohort exactly.
   - **Impact**: DOCS. The code mapping is correct.
   - **Suggested fix**: Replace the numbers.
   - **Confidence**: high

10. **Unsupported glosses in the log**
    - **Where**: log l.591
    - **Repo says**: "`X197ATGmm` (mouse ATG) or `X10Ab` (anti-CD10)"
    - **Evidence**: Neither gloss appears in the paper or the dict. The docx gives only "Anti-thymocyte globulin treatment as part of the conditioning". The "mm" suffix is unexplained.
    - **Impact**: DOCS
    - **Suggested fix**: Drop both glosses.
    - **Confidence**: high

11. **The workbook Ingham sheet and Harmonization_Summary are stale against the dict and the code**
    - **Where**: AUDIT/harm/Ingham.csv `meaning` and notes; Harmonization_Summary and Canonical_Schema
    - **Repo says** (examples):
      - `CMVab`: "serostatus of donor–recipient pair". The docx and dict say recipient's status, 1 = positive, 2 = negative, 3 = inconclusive.
      - `FracTBI`: "0 = single-dose (hyperfractionated or single-fraction)". "Hyperfractionated" is the opposite of single dose.
      - `Cell.dose.kg`: "(×10^6/kg)", which no source states.
      - The Summary and Schema name the target `relapse_time_rel_transplant`; the code uses `relapse_day_rel_transplant`.
      - The Summary has no Ingham rows for agvhd, cgvhd, conditioning, prophylaxis, engraftment or end of observation.
    - **Impact**: DOCS (due in the C5 workbook batch)
    - **Suggested fix**: When rebuilding the workbook, take Ingham `meaning` from the newer dict sheet, and fix the target name.
    - **Confidence**: high

12. **Small dictionary inaccuracies**
    - **Where**: dict rows `Karnofsky.d100`, `X284.3TotalDose`, `agvhd_grade`
    - **Repo says**:
      - Karnofsky.d100: "Missing for patients who died before day 100".
      - X284.3TotalDose: "Missing for patients not receiving fludarabine".
      - agvhd_grade: "Glucksberg scale".
    - **Evidence**:
      - Karnofsky.d100 is NA for 8 patients, but only P02 (day 9) and P10 (day 82) died before day 100.
      - X284.3TotalDose is 0, not missing, for all 74 samples with `X284.2Fludarab = 0`.
      - The paper gives grades 0 to IV and "no or mild (0–I)" / "moderate to severe (II–IV)" but never names the grading system.
    - **Impact**: DOCS
    - **Suggested fix**: Reword the three rows.
    - **Confidence**: high, high, medium

## Checked, no issue

- **`timepoint` / `sample_day_rel_transplant`**: these are days from transplant, and Figure S6 confirms the authors use them. The 5 samples at days −6 to −4 bin to "conditioning", which matches Methods ("five patients were sampled after the start of conditioning (between day − 6 and day − 4)"; conditioning starts on day −7).
- **Sex and age**: 18 male / 12 female; mean age 7.85 years (range 1.06 to 16.45), matching Table S1 (7.8, 1.1 to 16.5).
- **`Donor.sex` coding** (1 = male, 2 = female): female donor to male recipient gives 3 patients, matching Table S1 "Sex mismatch" for the subcohort (3). The reverse coding would give 15.
- **`donor` / `match`**: 6 sibling. 18 matched unrelated + 4 with 1 HLA mismatch = 22, matching Table S1 "HLA-matched unrelated donor (9/10 or 10/10)". 2 with 2 HLA mismatches, both cord blood, matching "mismatched UCB (8/10)" (2).
- **transplant_type mapping**: 25 BM / 3 UC / 1 PBSC / 1 BM+UC patients, matching Table S1.
- **`X197ATGmm`**: 23 patients, matching Table S1 ATG (23).
- **Conditioning**:
  - `conditioning_intensity` = MAC is supported by Methods.
  - TBI in 10 patients, matching Table S1 "TBI + CY / TBI + VP16" (10). Fludarabine in 8, matching "Fludarabine-based" (8); the remaining 12 match "Combinations of BU, CY, VP16 and MEL" (12).
  - TBI recovery from `Irrad = 0` covers 7 patients / 28 samples, as logged.
  - Busulfan level 2 is 1 patient (P05).
- **gvhd_prophylaxis**: P24 is coded "Cyclosporine + Corticosteroids", consistent with the paper ("P24 received corticosteroid-based GvHD prophylaxis"). cni-alone covers 4 patients / 8 samples, as logged.
- **agvhd / agvhd_grade / agvhd_day_rel_transplant**:
  - Sample counts 55 / 41 / 1, as logged.
  - 8 patients with grade II to IV, matching the Table S1 subcohort (8).
  - Their onset days are 9 to 21, inside the paper's range of +9 to +45 for II to IV.
  - Event masking is correct.
  - The organ columns are correctly left NA (the paper gives no organ breakdown).
- **death / death_day / end_observation**:
  - 6 deaths and 1 NRM (P02), matching the Table S1 subcohort (6 dead, NRM 1).
  - P24 (784), P26 (602) and P30 (192) death days match the Fig. 6 legend.
  - `censor` gives one common extraction date (2016-10-06) for all 30 patients, so it is administrative censoring, as documented.
- **relapse / relapse_day**: 7 patients, matching the Table S1 subcohort (7; the overall column says 6, a source inconsistency). P24 (548), P26 (442) and P30 (77) match Fig. 6.
- **`Sens.death.0.`**: 1 = alive, the complement of `death`, as described.
- **`tte_relapse`**: censored at the competing death (P02 = 9).
- **anc_engraftment**: flag counts 92 / 4 / 1, as logged.

## Limits

- I could not read Explanation_of_data.docx or Parsing_metadata.qmd; they are not in the uploads. Legends attributed to the docx are taken from the dict text and checked only for consistency with the data and the paper.
- The meaning of `X10Ab`, the meaning of `BMT.No = 2`, and which of P29's dates is correct cannot be settled from the paper.
- The other 4 cGVHD patients cannot be identified from the TSV.
- Re-transplantation is not in the data. The paper says P24 and P26 were re-transplanted after relapse, and day 0 stays at the first transplant, which is what the harmonizer uses.
- `Engraphment = 0` for P22, a survivor with grade II aGvHD from day 9, is unexplained. The flag definition is unknown.
- Table S1 is internally inconsistent: subcohort relapse 7 vs overall 6; re-transplantation 4 vs 3; sample-number bins sum to 31; malignant 17, while the docx DX rule gives 18 in the data. The TSV has 96 fecal samples where the text says 97. None of this changes a coding decision above.
