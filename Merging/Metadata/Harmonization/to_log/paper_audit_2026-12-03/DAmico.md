# Audit findings: DAmico (D'Amico et al. 2019, Nutrients)

Sources checked: paper.md (2.1, 3, Conversion notes), supplement.md (Table S2 and Abbreviations), Figure 1 (pixel-measured), dict/DAmico.csv, harm/DAmico.csv, Harmonization_Summary, Value_Map, Canonical_Schema, harmonize_damico() (R lines 569-709), decision log (all DAmico entries), Merging/CLAUDE.md, and the TSV (104 samples, 20 patients). The TSV's 18 patient-level columns match Table S2 exactly for all 20 patients.

Figure 1 method: I calibrated the axes from tick marks (top panel 6.725 px/day, day 0 at x=368; bottom panel 6.84 px/day, day 0 at x=365.75), then found the diamond centres by colour. All 84 post-HSCT samples fall within 0.5 day of the TSV `Timepoint` (overlapping diamonds excepted), so the calibration holds.

## Findings

### 1. Hand-coded pre-HSCT days disagree with Figure 1 for 7 of 20 patients
- **Where**: dictionary rows `Timepoint` and `second_num`; harmonized `sample_day_rel_transplant` and `timepoint` (R 571, 662, 668; log "New target column `timepoint`", DAmico row; workbook DAmico sheet `Timepoint`; Harmonization_Summary row 9).
- **Repo says**: the dictionary says PRE samples get "a per-patient estimated pre-transplant day (range -18 to -1.5) derived from study design". The workbook says "hand-coded lookup (pre_hsct_estimates in Parsing_metadata.qmd)".
- **Evidence**: the paper gives no pre-HSCT day anywhere except the Figure 1 diamonds. Figure 1 against the TSV (`Timepoint`):
  - E6: Figure 1 shows -5.1; TSV has -12.
  - P8: Figure 1 shows -4.9; TSV has -12.
  - P4: Figure 1 shows -5.0; TSV has -8.
  - P3: Figure 1 shows -14.9; TSV has -18.
  - P2: Figure 1 shows -3.9; TSV has -7.
  - P7: Figure 1 shows 0.0; TSV has -1.5. The conversion notes also say "P7's only pre-HSCT sample is plotted at day 0".
  - P6: Figure 1 shows -7.0; TSV has -8.
  - The other 13 patients agree within 0.6 day. E10 at -12 is correct, so E6 and P8 look like copy errors from E10.
- **What changes**: with the Figure 1 days, 5 samples move timepoint bin.
  - P4 (SRR10572405), P8 (SRR10572436), P6 (SRR10572452) and E6 (SRR10572462) move from pre-conditioning to conditioning.
  - P7 (SRR10572447) moves from conditioning to transplant.
  - Across the 20 PRE samples the bins go from 12 pre-conditioning / 8 conditioning to 8 / 11, plus 1 transplant.
- **Second problem**: the log's own Fujimoto precedent says that for an asserted pre-transplant label "sample_day_rel_transplant stays NA ... no fake day is manufactured". DAmico breaks that principle by releasing estimated days as numbers. Eight PRE samples also sit exactly on the -7 bin edge.
- **Impact**: VALUES (sample_day_rel_transplant for 7 samples; timepoint for 5 samples).
- **Suggested fix**: correct `pre_hsct_estimates` in Parsing_metadata.qmd to the Figure 1 readings (E6 -5, P8 -5, P4 -5, P3 -15, P2 -4, P7 0, P6 -7) and record that the source is Figure 1. Then either flag these days as figure-derived, or follow the Fujimoto precedent: day NA and an asserted pre-transplant label. Fix the dictionary's "derived from study design".
- **Confidence**: high for the discrepancy. Medium that Figure 1 is the better source (it is the authors' plot, ±0.5 day).

### 2. Mucositis: "/" and blank are coded 0 without support, and the counts are wrong
- **Where**: harmonized `mucositis` (R 609-619); log "Secondary post-transplant outcomes" (rule table and "DAmico mucositis "/" -> 0"); dictionary row `Mucositis_grade`.
- **Repo says**: "'/' (ungraded, n=5) → 0; NA (n=5) → 0 ... the source manuscript documents mucositis only as a graded adverse event". The log says "'/' (5 patients) ... NA (5 patients, separately)".
- **Evidence**:
  - Each value belongs to one patient (5 samples each): "/" is E2 only and NA is E5 only.
  - The paper never defines "/". It nowhere says mucositis was recorded only when graded.
  - The conversion notes say: "Mucositis grade is '/' for E2 and blank for E5; whether these mean the same is not stated."
  - In Table S2, blank cells mean "none" in the aGvHD and BSI columns. That supports E5 → 0 somewhat, but not E2's explicit "/".
- **Impact**: VALUES. 5 samples (E2), and arguably 5 more (E5).
- **Suggested fix**: E2 "/" → NA. E5 blank → NA, or 0 under a documented "blank = none" reading of Table S2. Fix the counts to "1 patient / 5 samples each" and remove the "documents mucositis only as a graded adverse event" rationale.
- **Confidence**: medium-high.

### 3. P6 died before day +100 but its end of observation is coded "administrative" at day 100
- **Where**: harmonized `end_observation_reason` and `end_observation_day_rel_transplant` (R 698-701); log "end_observation ..." DAmico row.
- **Repo says**: "Follow-up was administratively censored at day +100 for all subjects".
- **Evidence**:
  - Table S2 gives P6 "Outcome at +100 = d", so P6 died at or before day 100. Its last sample is day 36. The TSV has death = 1 for 5 samples, all P6.
  - The repo's Liu precedent (CCHWVERY: deceased, death day unknown) set reason = death.
  - Separately, P8 has a sample at day 120 (HostID BP8P120), which is beyond the stated end of observation (100). That is consistent only if end of observation refers to clinical outcomes alone.
- **Impact**: VALUES (5 P6 samples: reason; possibly day).
- **Suggested fix**: for P6, set reason = "death". Set the day to NA, or to 100 as an upper bound per the Liu CCHWVERY precedent, and document which. Note in the log that end of observation covers outcomes only (samples run to day 120).
- **Confidence**: high (reason); medium (day choice).

### 4. conditioning_intensity = MAC rests on a "myeloablative" label the paper does not contain
- **Where**: dictionary row `Conditioning_regimen` ("Myeloablative conditioning regimen ..."); harmonized `conditioning_intensity` (R 584-589, 669); log "Conditioning variables" (DAmico row and "DAmico all MAC").
- **Repo says**: "the data dictionary labels the column 'Myeloablative conditioning regimen' per Supplementary Table 2 ... we accept the manuscript's assertion".
- **Evidence**:
  - The Table S2 header is just "Conditioning regimen".
  - "myeloablative" appears nowhere in paper.md or supplement.md (searched). The manuscript makes no such assertion.
  - The 3-drug Bu-based and Treo/TT/Flu regimens are conventionally MAC (inference).
  - P7 (RCC, "EDX, FLUDARA, TBI", 5 samples) has no TBI dose. Cy/Flu/low-dose TBI for refractory cytopenia is often reduced intensity (inference).
- **Impact**: VALUES for P7's 5 samples (MAC → NA). DOCS for the other 99 (the rationale changes from "manuscript says so" to "regimen-based inference").
- **Suggested fix**: remove "Myeloablative" from the dictionary meaning. Set P7 to NA, or keep MAC flagged as an inference. Rewrite the code comment and log entry to say MAC is inferred from the drug combinations.
- **Confidence**: high that the provenance is false; medium on P7's value.

### 5. Nutrition: "mixed" drops the paper's group rule, and the dictionary invents an RCT
- **Where**: dictionary row `Nutritional_Regimen`; harmonized `nutrition` (R 645-654); log "nutrition".
- **Repo says**: the dictionary calls it "the primary study intervention (RCT allocation)", "Study randomisation variable — the two arms of the trial", and says patients with mixed regimens "crossed over mid-course".
- **Evidence**:
  - Section 2.1 shows the study is not randomized. PN patients "were chosen based on matching the ones in the EN group".
  - Groups are assigned by rule: "EN nutrition for more than 7 days post-HSCT in EN group and all patients who received total PN or EN feeding for less than 7 days ... in PN group".
  - P6 (EN +1/+4 then PN) and P9 (EN +2/+4 then PN) are PN-group patients who had brief EN first, not crossovers. E10 (EN 10 days, then PN) is in the EN group.
  - The token rule labels all three "mixed" (13 samples: E10 4, P6 5, P9 4). The study's own EN/PN groups, which every result in the paper uses, are lost.
  - The patient-level label is also applied to the 20 PRE samples, taken before nutritional support started (start days 0 to +6; E6 -2).
- **Impact**: VALUES (13 samples, if the paper's group rule is adopted) and DOCS (RCT and crossover wording).
- **Suggested fix**: map by the paper's criterion (E prefix → enteral, P prefix → parenteral), or keep "mixed" but add the study group as documented context. Remove the RCT, randomisation and crossover wording. Note that nutrition is a post-transplant exposure.
- **Confidence**: high (dictionary wording); medium (which coding to use is a judgement call).

### 6. Several count claims in the log are wrong
- **Where**: log "nutrition" (per-patient counts and verification table); "transplant_type" (source cross-tab); "Secondary post-transplant outcomes" (mucositis counts).
- **Repo says** / **Actual (TSV)**:
  - Nutrition per patient: log says "EN-only=10, PN-only=7, both (mixed)=3". Actual is enteral 9 (E1-E9), parenteral 8, mixed 3.
  - Nutrition per sample: log says parenteral 25 / enteral 47 / mixed 13, which sums to 85, not 104. Actual is 42 / 49 / 13.
  - Stem cell source: log says "BM (n=61), PBSC (n=43)". Actual is BM 95 / PBSC 9 samples (PBSC = E2 and P9 only, as the dictionary correctly says).
  - Mucositis: "5 patients" each for "/" and NA. Actual is 1 patient (5 samples) each.
- **Impact**: DOCS. The code computes the correct values; only the verification record is wrong.
- **Suggested fix**: replace with the counts above.
- **Confidence**: high.

### 7. Platelet engraftment: the source says "Not Obtained", and the dictionary miscounts
- **Where**: dictionary row `PLT_over_20000_day`; R comment 683-687; log "anc_engraftment and platelet_engraftment" (DAmico caveat).
- **Repo says**: the dictionary says "Missing (n=4) for patients who did not reach this milestone (E10 missing; 3 others)" and "without transfusion support". The log says "a missing PLT day ... cannot be distinguished from a patient who failed to achieve platelet recovery — the source records no separate flag".
- **Evidence**:
  - The 4 missing values are all E10's samples (1 patient).
  - Table S2 prints "Not Obtained" for E10, which explicitly supports platelet_engraftment = 0. The current value is therefore right, and the caveat can be closed.
  - "Without transfusion support" is not in the paper; the header is only "PLT > 20000 (day)".
  - The PLT day comes before the PMN day for P1 (12 vs 19) and P4 (7 vs 11), as also flagged in the supplement notes. Those values (12, 7) may mean "never fell below threshold" rather than recovery.
- **Impact**: DOCS. VALUES only if P1/P4 PLT days are to be treated as unreliable (low).
- **Suggested fix**: dictionary: "n=4 samples, all E10; Table S2 'Not Obtained'". Drop the "untransfused" claim for DAmico. Cite "Not Obtained" in the log. Optionally flag P1/P4.
- **Confidence**: high (DOCS); low (P1/P4 values).

### 8. Figure 1 and Table S2 disagree on which EN patient had aGvHD, and on three onset days
- **Where**: harmonized `agvhd`, organ outcomes and `*_day_rel_transplant`; dictionary `gvhd_day`.
- **Evidence**:
  - Figure 1 puts the aGvHD star on E8 (about day 18); Table S2 puts aGvHD on E9 (+18, Skin +, Liver ++). The TSV follows Table S2.
  - Star days also differ from Table S2: P10 about day 10 vs +15, P8 about 27 vs +21, E2 about 11 vs +14 (paper conversion notes; I confirmed the E8 star by eye).
  - Section 2.1's "five out of ten" per group holds either way.
- **Impact**: DOCS. Keep Table S2, but log the conflict. E8/E9 agvhd values (9 samples) depend on it.
- **Suggested fix**: add a caveat to the log and dictionary that the source conflicts for E8/E9 and three onset days; Table S2 is used.
- **Confidence**: high (that the conflict exists).

### 9. The log contradicts itself on serotherapy
- **Where**: log "Conditioning variables". The rule table says "`conditioning_serotherapy` NA — no ATG in source". The Notes say "DAmico's serotherapy=0 reflects no ATG in source".
- **Evidence**: the code leaves it NA (to_schema). The paper never mentions ATG or other serotherapy. 4 haploidentical BM transplants (E1, E5, E6, P2) make "no ATG" unverifiable.
- **Impact**: DOCS. NA is correct; do not change it to 0.
- **Suggested fix**: replace the Notes line with "NA: serotherapy not reported".
- **Confidence**: high.

### 10. Workbook DAmico rows are stale or unsupported
- **Where**: harm/DAmico.csv, Harmonization_Summary rows 10-13, Value_Map DAmico rows.
- **Repo says**:
  - yes/no coding (log changed it to 1/0).
  - `gvhd_day` mapped only to gut ("Overall aGVHD onset used only when gut stage > 0"); the code also feeds agvhd, skin and liver.
  - gut stage described as "Maximum gut organ stage". Table S2 does not say whether the "+" marks are stage at onset or maximum.
  - RCC carries "verify against Supplementary Table S2". The S2 Abbreviations already say "RCC= Refractory Citopenia of Childhood", so this is resolved.
- **Impact**: DOCS. Mostly known-owed C5 edits; the "maximum" wording and the RCC closure are new.
- **Suggested fix**: in the C5 batch, also drop "maximum" (use "organ stage per Table S2, timing not stated") and close the RCC caveat.
- **Confidence**: high.

### 11. Minor dictionary wording
- **Where**: dictionary rows `Age`, `Donor_Type`, `BSI`, `AvgSpotLen`, and the organ-stage columns.
- **Problems**:
  - Age: mean ages from Table S2 are 10.4 (EN) and 12.3 (PN), against 9.3 / 10.1 in Section 2.1. Worth one line, given that "age at transplant" is already UNCERTAIN.
  - Donor_Type: "Haploidentical = 5/10" is not in the paper.
  - BSI: "early post-transplant period" is wrong for P5 (+57) and P8 (+94). P6's E. coli (+2) occurred during its EN phase.
  - AvgSpotLen: "paired-end insert" conflicts with LibraryLayout = SINGLE. Reads were deposited pre-joined, and Methods 2.5 joins with PANDAseq.
  - Organ-stage columns: the timing reference (onset vs maximum) is not stated in the source; say so.
- **Impact**: DOCS.
- **Suggested fix**: reword as listed.
- **Confidence**: high.

### 12. (Open question, informational) agvhd_grade could be derived from the organ stages
- **Where**: log Open questions, "DAmico has no overall aGVHD grade ... not attempted".
- **Evidence**: the per-patient stages are complete. A stage-only Glucksberg composite (no performance-status criterion) gives:
  - Grade I: P9.
  - Grade II: E2, E10, P3, P10.
  - Grade III: E1, E6, E9, P8.
  - Grade IV: P5 (gut 4).
- **Impact**: VALUES only if Sophie opts in. Not an error.
- **Confidence**: medium (my composite calculation).

## Checked, no issue
- All 18 patient-level columns match Table S2 for all 20 patients: sex, age, diagnosis, donor type, stem cell source, conditioning, PMN, PLT, organ "+" counts → stages, aGvHD day, steroid resistance, mucositis, BSI, outcome.
- agvhd = 10 patients (E1, E2, E6, E9, E10, P3, P5, P8, P9, P10), 5 per group as in Section 2.1. Sample counts 59/46/39/21 for agvhd/gut/skin/liver match the log.
- Onset-day masking by the organ's own stage > 0 is correct. A single shared onset day across organs is the source's resolution.
- bloodstream_infection: 7 PN patients and 39 samples, matching "seven PN-treated patients"; the EN group has none. NA → 0 is supported.
- death: P6 only (5 samples), "d" per Table S2.
- anc_engraftment = 1 for all; PMN days 11-29.
- transplant_type mapping (BM/PBSC) is correct.
- disease mapping, including ALL B/T → ALL, TM, RCC, HLH, CGD, JMML and MDS.
- conditioning_regimen token mapping and the TBI flag (5 samples, P7) are correct. EDX = cyclophosphamide and L-PAM = melphalan per the S2 Abbreviations.
- GVHD prophylaxis NA is correct: the paper reports only anti-infective prophylaxis.
- All 84 post-HSCT `Timepoint` values match Figure 1.

## Limits
- Parsing_metadata.qmd is not in the uploads, so I could not see how `pre_hsct_estimates` was built.
- Figure 1 readings are accurate to about ±0.5 day. P5's PRE diamond overlaps a second mark.
- I did not run the R harmonizer. Its behaviour is inferred from the code and checked against counts computed in pandas from the TSV.
- The workbook was read from CSV exports.
