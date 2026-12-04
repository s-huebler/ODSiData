# OrbergMO audit findings (round 2; dictionary sheet + Merging/CLAUDE.md "OrbergMO outcome and covariate coding")

Key evidence source used throughout: Source Data sheet "Fig. 5, ED Fig. 6" (supplement.md, `assets/supp_table/source-data-fig-5-ed-fig-6.csv`), one row per patient (78), with labelled centre, age, sex, diagnosis, donor type, conditioning, stem cell source, GI-GvHD (no/mild/severe), steroid response, OS status + time, competing events GvHD/death and TRM/relapse. Times are "Days after d21 post Tx" (so day post-Tx = Time + 21; verified: death days match the TSV exactly for 11 patients, e.g. M-AC 179, M-AD 284, M-AG 74, R-AI 112, R-BA 40). All 74 TSV patients join to this sheet by `Patient` = `ID`; age matches 74/74 exactly, sex 74/74, so the ID mapping is solid. The 4 sheet-only patients are M-AA, M-AW, M-AX, R-AQ.

TSV counts below are patients (74) unless stated.

---

1. **Graft_type code 1 is bone marrow, not undefined**
- **Where**: dictionary row `Graft_type`; CLAUDE.md Covariates bullet; harmonized `transplant_type`
- **Repo says**: "1 = other graft type ... not defined in the paper"; CLAUDE.md "`Graft_type` 0 -> PBSC; 1 is undefined -> NA"
- **Evidence**: Source Data Fig. 5/ED Fig. 6 "Stem cell source" vs TSV: code 0 = PBSC 60/60, code 1 = BM 13/13, 0 off-diagonal. Supp. Table 1 lists only two sources (PBSC, BM): MUC 24/1, REG 40/13; TSV MUC 20/1, REG 40/12.
- **Impact**: VALUES (13 patients, 45 samples go NA -> "bone marrow"; `transplant_type_levels` already has "bone marrow")
- **Suggested fix**: map 1 -> "bone marrow"; clear the UNCERTAIN; update the CLAUDE.md bullet.
- **Confidence**: high

2. **POST / Day 35 is a "day >= 35" bin, not day 35**
- **Where**: dictionary rows `Day`, `Timepoint`; harmonized `sample_day_rel_transplant` (23 POST samples); CLAUDE.md M-AV override ("gut day = 35 ... Day 35 is the sample day, an upper bound on onset")
- **Repo says**: "POST = Day 35"; "Timepoint and Day are in perfect 1:1 correspondence"
- **Evidence**: (a) 7 patients have 2 or 3 POST samples, all with Day 35 (M-AP 3; M-AI, M-AO, R-AS, R-BI, R-BS, R-BZ 2 each). (b) Regensburg title suffixes follow the weekly schedule (1 = COND, 3 = d7, 5 = d21, 6 = d28, 7 = POST) and 3 POST samples carry suffix 8, i.e. a later visit. (c) 10 of the 14 samples coded active GvHD more than 3 days before `Onset_days` are POST samples of patients with onset at day 48 (M-AI), 56 (R-BI), 99 (M-AK), 106 (M-AP ×3), 176 (R-AS); they make sense only if those samples were taken at or after onset. (d) Methods, Study Design: sampling until Day +35 "or when patients were discharged, whichever occurred later", plus weekly sampling during GI-GvHD "until resolution of GI-GvHD or death"; Fig. 4d Source Data columns run 'd -7' … 'd ≥35'.
- **Impact**: VALUES. `sample_day_rel_transplant` = 35 is wrong for the 23 POST samples (timepoint stays "follow-up", unaffected). M-AV's only sample is POST, so 35 is a lower bound on the sample day, not an upper bound on onset.
- **Suggested fix**: treat POST like DONOR/IDX: day NA, timepoint "follow-up". For M-AV set `gut_gvhd_day_rel_transplant` NA (the paper gives no onset: Comp1 = 0, Time 709). Note in the `Day` row that the other days are nominal (Methods: "obtained on one to two days around the specified time-points").
- **Confidence**: high (bin), medium (exact later days unknown)

3. **1-year death / relapse / TRM in the TSV disagree with the paper's per-patient outcomes for 11 patients**
- **Where**: dictionary rows `survival_1yr_overall`, `survival_1yr_days`, `Relapse`, `Relapse_days`, `TRM_1yr`; harmonized `death`, `death_day_rel_transplant`, end of observation, `relapse`, `relapse_time_rel_transplant`, `cause_of_death`; CLAUDE.md "Death and end of observation", "Relapse", "cause_of_death" bullets
- **Repo says**: code 0 = alive at 1 year; code 2 = "lost to follow up"; M-AS death day 365; M-AG relapse day "use 74"; "M-AO ... is the only death outside the relapse/TRM split"
- **Evidence** (paper day = Time + 21; all events below are ≤ 365 unless noted):

  | Patient | TSV | Paper Source Data |
  |---|---|---|
  | M-AF | alive at 365, no TRM | died d72, TRM d72 |
  | M-AJ | alive at 365, no relapse | relapse d29, died d53 |
  | R-BG | alive at 365, no TRM | died d186, TRM d186 (GvHD d71) |
  | M-AO | died d88, TRM 0, relapse 0 | TRM d88 |
  | M-AS | died d365, TRM 1, relapse 0 (Relapse_days 150) | relapse d256, died d316 (not TRM) |
  | M-AR | died d204, TRM 1 | died d172, TRM d172 |
  | M-AG | relapse 1, day NA | relapse d31, died d74 |
  | M-AI | code 2, last contact d335 | alive, followed to d623 |
  | M-AQ | code 2, last contact d305, no relapse | relapse d360, died d434 |
  | R-AV | no relapse | relapse d266 |
  | R-AW | relapse d59 | relapse event at d688 (= its last follow-up) |
  | R-AK | relapse d153 | relapse d146 |

  Cross-tabs (TSV vs paper, within 365 days): deaths 13 vs 16 (3 paper-only, 0 TSV-only); relapse 9 vs 12 (4 paper-only: M-AJ, M-AQ, M-AS, R-AV; 1 TSV-only: R-AW); TRM 10 vs 12 (3 paper-only: M-AF, M-AO, R-BG; 1 TSV-only: M-AS). The paper rows hang together (OS, Comp1 and Comp2 give the same day for M-AF, M-AJ, R-BG). The baseline covariates of these patients match exactly, so the IDs are not misaligned.
- **Impact**: VALUES (death for 3 patients, death day for 2, relapse for 5, relapse day for 2, cause_of_death for 4, end of observation for 2). The "lost to follow up" label for M-AI and M-AQ is contradicted, because the paper follows both past day 365.
- **Suggested fix**: Sophie decides which source wins. Recommended: take the 1-year outcomes from the published Source Data sheet (day = Time + 21, events ≤ 365), or at least for these 12 patients, and log `meta_clinical4.csv` as superseded. M-AO then becomes TRM, so the "only death outside the split" log line goes away. M-AG relapse day becomes 31, not 74.
- **Confidence**: high that the two sources disagree; medium on which is correct (the paper is the published 2-year record; the provenance of meta_clinical4.csv is unknown)

4. **M-AR is "severe" in the paper but GVHD_Grade 1 in the TSV**
- **Where**: dictionary row `GVHD_Grade`; harmonized `gut_gvhd_stage` / `agvhd_grade`
- **Repo says**: GVHD_Grade 1 = GI grade 1 -> stage "1"
- **Evidence**: Source Data GI-GvHD vs TSV GVHD_Grade: 0 = no 34/34, 2 = severe 17/17, 1 = mild 21/22. The one off-diagonal is M-AR (TSV 1, paper severe, TRM d172). It also explains the Munich counts: Supp. Table 1 gives 3 mild in Munich, but the TSV has 4 Munich patients coded 1.
- **Impact**: VALUES (1 patient: stage "1" -> "2+")
- **Suggested fix**: override M-AR to "2+" from the paper and log it next to the M-AV override.
- **Confidence**: high

5. **M-AV override: the value is right but the stated reason is contradicted**
- **Where**: CLAUDE.md M-AV override; dictionary `Current_GVHD_Grade` meaning
- **Repo says**: "Sophie reads Munich's code 2 as a severity, not just 'active'"; dictionary "2 = severe GI-GvHD active"
- **Evidence**: Munich never uses code 1 (MUC samples: 0 = 73, 2 = 17), and code 2 occurs in Munich patients that the TSV and the paper both call mild (M-AN d21, M-AO d35/POST). In Regensburg the code tracks the patient grade exactly (code 1 only in grade 1 patients, 36 samples; code 2 only in grade 2 patients, 19). So Munich code 2 means "active GI-GvHD", while Regensburg codes 1/2 give the grade. M-AV is nonetheless "severe" / "refractory" in the paper's Source Data, which supports "2+" directly.
- **Impact**: DOCS (the M-AV stage value stands; its gut day is covered in finding 2)
- **Suggested fix**: cite the Source Data as the reason for M-AV = "2+". Reword the `Current_GVHD_Grade` row: REG 1/2 = active grade 1 / grade 2-4; MUC 2 = active, grade not encoded. Extend the "coded before onset" log line: 8 of the 14 anomalies are Regensburg samples (R-AS ×2, R-BI ×2 POST; R-BG d14/21/28, R-BO d21), not only 6 Munich samples, and 10 of the 14 are POST samples (finding 2).
- **Confidence**: high

6. **Donor_type, Steroidrefractory, Conditioning_Regimen keys are confirmed, so the UNCERTAIN flags can be cleared**
- **Where**: dictionary rows `Donor_type`, `Steroidrefractory`, `Conditioning_Regimen`
- **Repo says**: keys "inferred from clinical epidemiology" / "inferred from cross-tabulation"
- **Evidence**: Source Data vs TSV, all with 0 off-diagonal cells. Donor_type 0 = unrelated 52, 1 = sibling 9, 2 = haploidentical 12. Steroidrefractory 0 = responsive 19, 1 = refractory 21, 2 = "no steroids" 33 (M-AV NA = refractory in paper). Conditioning 0 = RIC 64, 1 = "Standard" (myeloablative) 9. Supp. Table 1 by centre also matches (unrelated/sibling/haplo MUC 14/2/5 vs paper 18/2/5; REG 38/7/7 vs 39/7/7).
- **Impact**: DOCS (not harmonized, or already coded correctly)
- **Suggested fix**: replace the UNCERTAIN notes with "confirmed against Source Data Fig. 5/ED Fig. 6". Steroidrefractory code 2 is "no steroids given (no GI-GvHD)".
- **Confidence**: high

7. **`batch` = MO is not a Munich batch**
- **Where**: dictionary row `batch`
- **Repo says**: "constant 'MO' (Munich cohort 16S batch) ... the SJ (Regensburg) batch is processed separately as OrbergSJ2024"
- **Evidence**: the MO TSV holds 52 Regensburg patients (179 samples, all `R-` IDs, Center REG) and 22 Munich patients (90 samples).
- **Impact**: DOCS, plus a merge risk: if SJ is described as "Regensburg", its patients may overlap the 52 REG patients already in MO.
- **Suggested fix**: describe MO as an ENA sequencing batch spanning both centres. Check OrbergSJ patient IDs against MO's R- IDs before pooling.
- **Confidence**: high

8. **Antiviral_therapy: agents and meaning are documented**
- **Where**: dictionary row `Antiviral_therapy`
- **Repo says**: "specific antiviral agents and the window definition are not documented in available sources"
- **Evidence**: Supp. Table 6: AV = therapeutic antivirals (Foscavir, Ganciclovir, Valganciclovir), Munich 0 (0%), Regensburg 8 (15%). TSV: MUC 0 patients coded 1, REG 4 patients (7 samples). Prophylactic Letermovir/(Val)acyclovir belongs to the site standard (Supp. Table 2), not to this column.
- **Impact**: DOCS
- **Suggested fix**: 1 = therapeutic antiviral (Foscavir/Ganciclovir/Valganciclovir) at the sample; drop the UNCERTAIN.
- **Confidence**: high

9. **Prophylaxe: code 0 is 3 samples, and the regimens are in Supp. Table 2**
- **Where**: dictionary row `Prophylaxe`; `Center` MERGE NOTE
- **Repo says**: "0 = no prophylaxis (3 MUC patients)"; "exact drug regimens ... not in local files"; Center note calls Prophylaxe "antifungal prophylaxis standards"
- **Evidence**: code 0 occurs in 3 samples (M-AH COND, M-AP COND, M-AI IDX). All later samples of those same patients are code 1, so 0 means "not yet started" (pre-conditioning or start of conditioning), not a patient with no prophylaxis. Supp. Table 2 lists the full standards: Regensburg (code 2) includes **Rifaximin intestinal decontamination**, fluconazole, acyclovir and UDCA only if liver enzymes rise; Munich (code 1) has no decontamination, micafungin then posaconazole, valacyclovir and UDCA from the start of conditioning.
- **Impact**: DOCS. Rifaximin decontamination at one site is a microbiome-relevant MERGE NOTE.
- **Suggested fix**: correct the code 0 wording; summarise the Supp. Table 2 regimens; add a rifaximin MERGE NOTE to `Center` / `Prophylaxe`.
- **Confidence**: high

10. **Antibiotic_therapy is not cumulative in 5 Munich patients**
- **Where**: dictionary row `Antibiotic_therapy`
- **Repo says**: "cumulative: once started, all subsequent samples of that patient are labeled 'ABX'"
- **Evidence**: this is the paper's stated rule (Methods, Antibiotics), but M-AH, M-AK, M-AO, M-AP and M-AY go ABX -> "No ABX" at POST samples. Patient-level: MUC 22/22 ever ABX (paper 100%); REG 48/52 (paper 50/53, 3 never).
- **Impact**: DOCS (not harmonized)
- **Suggested fix**: add a note that 5 POST samples break the cumulative rule as deposited.
- **Confidence**: high

11. **Patient counts in the dictionary describe meta_clinical4 (77/78 patients), not this TSV (74)**
- **Where**: rows `Center` (says 23 MUC / 51 REG), `Steroidrefractory`, `survival_1yr_overall`, `GVHD_Grade`, `GVHD`, `Onset_days` note (34/36)
- **Evidence**: TSV: MUC 22 / REG 52 patients. GVHD_Grade 34/22/17 + 1 NA. Steroidrefractory 19/21/33 + 1 NA. survival 59/13/2. Onset 365 in 32 of 34 grade 0 patients.
- **Impact**: DOCS
- **Suggested fix**: recompute counts on the TSV (CLAUDE.md already uses the TSV counts).
- **Confidence**: high

12. **HCT_CI missingness is the whole Munich centre**
- **Where**: dictionary row `HCT_CI`
- **Repo says**: "90 missing samples reflect patients for whom the HCT-CI was not assessed"
- **Evidence**: all 22 MUC patients (90 samples) are NA; all 52 REG patients have a value.
- **Impact**: DOCS
- **Suggested fix**: say "not recorded for Munich".
- **Confidence**: high

---

## Checked, no issue
- `Male_Sex` 1 = male (Source Data 42/42 male, 32/32 female).
- `Patient_Age` = age at Tx (74/74 exact match).
- `Conditioning_Regimen` 0 = RIC, 1 = MAC (see 6); `conditioning_intensity` mapping in CLAUDE.md is correct.
- `GVHD_Grade` key 1 = mild (GI grade 1), 2 = severe (grade 2-4): agrees with the Source Data for 72/73 coded patients (M-AR excepted, see 4). Regensburg counts 24/18/10 match Supp. Table 1 (25/18/10, R-AQ "no" not in the TSV).
- `GVHD` binary, and `Onset_days` as onset day for GvHD patients: 23/38 exact vs the paper; the other 15 differ only because the paper's landmark truncates onsets before d21 to d21.
- `Disease`: the paper's category grouping agrees (MM/Myelom -> NHL group; CML, CMML, MPS, OMF, Myelofibrose -> MDS/MPS; sAA, CAEBV, BPDCN, Myelosarkom -> other; T-PLL -> acute leukaemia).
- `Antifungal_therapy` = therapeutic antifungals (Supp. Table 6 MUC 52%, REG 42%; TSV 11/22, 20/52).
- DONOR samples ERR10966696 (R-AG-0) and ERR10966712 (R-AL-0) carry suffix 0, consistent with the settled donor rule.
- `TRM_1yr` dictionary wording (death without prior relapse) is consistent with the paper's relapse-vs-TRM competing-risk set-up.

## Limits
- I could not see `meta_clinical4.csv`, `meta_clinical1.xlsx` or `mapping_wsm.xlsx` (not in the uploads), so I could not tell whether the outcome disagreements in finding 3 come from the source file or from parsing.
- Real sampling days for POST samples are not in the paper or the TSV.
- M-AG has duplicate samples at day 0 and day 14 (6 samples in total; some have NA Prophylaxe/Antiviral/Antifungal). I did not check whether these are re-sequenced runs of the same stool.
- No harmonizer code exists yet for OrbergMO, so finding 1-5 impacts are on the planned rules in CLAUDE.md.
