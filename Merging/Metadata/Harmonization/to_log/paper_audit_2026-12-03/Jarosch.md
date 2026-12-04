# Jarosch audit findings (round 2: dictionary sheet + Merging/CLAUDE.md "Jarosch outcome and covariate coding")

Sources checked: AUDIT/dict/Jarosch.csv; Merging/CLAUDE.md lines 240-299; jarosch2023-paper skill (paper.md STAR Methods "Description of the study cohort", "Clinical data", "16S rRNA sequencing", Results p.4, Table S1 legend, Table S4, Conversion notes); TSV jarosch_clinical_16s.tsv (52 rows, 39 patients). All counts below computed on the TSV (claude-science runs run_09kjrzx7..., run_bth77cdf..., run_h2k5pax8...). Jarosch is not in harmonize_gvhd_metadata.R or harmonization_decisions.md yet (only a passing mention at R line 725), so no code/log/workbook rule to check.

1. **16S unit is a stool sample, not a biopsy: several biopsy rows share one 16S profile, and the Biopsy join will be one-to-many**
   - **Where**: dictionary row `Biopsy` ("1:1 with the row (one biopsy = one clinical observation unit)"); CLAUDE.md "Jarosch is not clean, accepted. Join key is `Biopsy`. 53 runs vs 52 biopsy rows"
   - **Repo says**: one biopsy row per 16S sample; 52 rows vs 53 runs
   - **Evidence**: STAR Methods: "Stool samples were taken at least in the week of biopsy, for most of the samples on the same day". TSV: 52 rows carry only 46 distinct (Richness, Simpson, Shannon) triples. Shared triples: Patient 61 day 27 (biopsy_c39-c42, 4 rows, Richness 22), Patient 59 day 33 (c34-c36, 3 rows, Richness 24), Patient 65 day 160 (c49-c50, 2 rows, Richness 115). Conversely two patient-days carry two DIFFERENT profiles: Patient 56 day 154 (biopsy_17 Richness 342 vs biopsy_c30 177) and Patient 60 day 14 (biopsy_09 44 vs biopsy_c38 5), so the 16S link is not simply per patient-day either. 44 patient-days, 46 profiles.
   - **Impact**: VALUES (row count and per-row covariates of the merged table). If one run maps to 4 biopsy rows (Patient 61) the merge will duplicate that run or silently keep one biopsy; at most 46 of the 53 runs can carry clinical data, so at least 7 runs are unmatched (consistent with the "roughly 8 NA" expectation).
   - **Suggested fix**: write the mapping contract (step B) as run -> stool sample -> one or more biopsies; collapse biopsy-level fields per run (e.g. Origin list, max Lerner) or pick one biopsy by a stated rule. Fix the `Biopsy` dictionary note.
   - **Confidence**: high (counts); medium on the cause of the two same-day differing profiles.

2. **CLAUDE.md conditioning-intensity patient counts are wrong (biopsy count quoted as patients)**
   - **Where**: CLAUDE.md Jarosch "Covariates": "`conditioning_intensity`: RIC -> RIC (31 patients); "Standard" -> MAC (8; undefined in the legend, all TBI-based)"
   - **Evidence**: TSV patient level (39): RIC 32, Standard 7. Biopsy level: RIC 44, Standard 8 (the 8 is the biopsy count). The 7 Standard patients are TBI (8 Gy)/Flud 3, TBI/CY2 2, TBI (12 Gy)/Flud 1, TBI/VP16 1, so "all TBI-based" is correct and no RIC regimen contains TBI.
   - **Impact**: DOCS (expected-count check in tests/log would fail; values unaffected)
   - **Suggested fix**: "RIC (32 patients); Standard -> MAC (7)".
   - **Confidence**: high

3. **Clinical Glucksberg columns behave like patient-level grades, not grade at the biopsy**
   - **Where**: dictionary rows `clinical GvHD total` ("concurrent with biopsy collection") and `clinical GvHD GI` ("concurrent with biopsy"); CLAUDE.md "every value is status at a biopsy"
   - **Evidence**: The paper does say "clinical GvHD at the time of biopsy was graded according to the Glucksberg grading system" (STAR Methods) and Table S1 legend says Screening = "No clinical GvHD". But in the TSV: 8 of 15 Screening biopsies have clinical total > 0 (e.g. Patient 58 biopsy_c32 total 4 / GI 4, steroid-refractory yes); 6 of 13 Screening-only patients have GI 1-4. Grades are identical across biopsies months apart (Patient 55: 4/4 on days 21, 56, 157; Patient 56: 3/2 on days 154 and 350; Patient 59: 3/3 on days 33 and 49); Patient 57 is the only within-patient change. The Screening/grade contradiction is most simply explained by the grade being the patient's (maximum) course grade. Grades are internally consistent with Glucksberg overall grade (GI 1 -> total 2, 9/9; GI 2-4 -> total 3-4, 30/30; total 1-2 with GI 0 = skin/liver only), so the scale itself is right.
   - **Impact**: DOCS for `agvhd`/`gut_gvhd`/grades (patient max is already the rule, values unchanged). Possible VALUES for `gut_gvhd_day_rel_transplant`: the "Onset biopsy day = upper bound" argument assumes GI involvement was present at that biopsy; if the GI stage is a later maximum, gut onset could be after the Onset biopsy. Cannot be resolved from the data.
   - **Suggested fix**: dictionary: "clinical Glucksberg grade as recorded in Table S1 (paper: at time of biopsy; data suggest patient-level maximum, see Screening rows with grade > 0)". Log the caveat on the gut event day.
   - **Confidence**: medium

4. **`clinical GvHD total` note misattributes the paper's mild/severe split**
   - **Where**: dictionary row `clinical GvHD total`, notes: "the paper groups grades 0-1 as 'mild' and 2-4 as 'severe' for analysis"
   - **Evidence**: STAR Methods: "mild (clinical GvHD score in the gastrointestinal tract 0-1) and severe (clinical GvHD score in the gastrointestinal tract 2-4)"; Results p.4 "GI GvHD severity ... grouped into mild (stages 0 and 1) and severe (stages 2-4)". The split is on `clinical GvHD GI`, not the total (CLAUDE.md states it correctly).
   - **Impact**: DOCS
   - **Suggested fix**: move the note to the `clinical GvHD GI` row; on the total row say the split is GI-based.
   - **Confidence**: high

5. **`steroid refractory` UNCERTAIN note says the paper gives no definition; it does**
   - **Where**: dictionary row `steroid refractory`, notes "the paper does not state the definition or time window explicitly"; also `steroid treatment` meaning lacks the threshold
   - **Evidence**: STAR Methods "Clinical data": "Steroid refractory GvHD was defined as previously described (ref 80) (either no response to steroid therapy or inability to taper steroids without GvHD worsening)"; "Steroid treatment at the time of biopsy was defined as treatment with systemic steroids (>=7.5 mg/d prednisolone) at least 24 h before the biopsy". Data: the 5 refractory=yes / treatment=no rows are Patient 61 (4 same-day Onset biopsies, day 27) and Patient 56 biopsy_c30; Patient 58 is refractory=yes on a Screening biopsy. Only the time window is unstated.
   - **Impact**: DOCS (not harmonized)
   - **Suggested fix**: quote both definitions; keep UNCERTAIN only for the time window and the Screening/refractory contradiction.
   - **Confidence**: high

6. **`GvHD (Lerner)` coding key is not the Lerner gut scale and is not from the paper**
   - **Where**: dictionary row `GvHD (Lerner)`: "1 = focal epithelial cell apoptosis; 2 = widespread apoptosis; 3 = widespread apoptosis with crypt drop-out"
   - **Evidence**: The paper only cites Lerner et al. 1974 (ref 79) and gives no key. The Lerner gut grades are usually given as I single-cell apoptosis/necrosis of crypt epithelium, II loss of individual crypts (crypt abscess), III loss of contiguous crypts / focal mucosal denudation, IV diffuse denudation (my recall of the scale, not in the skill). The dictionary omits grade 4 (the scale is 0-4; observed max 3) and presents an invented key as fact. Values seen: 0 (15), 1 (13), 1.5 (1), 2 (5), 2.5 (3), 3 (15).
   - **Impact**: DOCS (not harmonized)
   - **Suggested fix**: "Lerner histologic grade (0-4; key not given in paper; half grades as printed)" or cite the Lerner key from the original source.
   - **Confidence**: medium

7. **`Donor type` "unrelated = matched unrelated donor" is wrong; one unrelated donor is coded HLA haplo**
   - **Where**: dictionary rows `Donor type`, `HLA`
   - **Evidence**: Table S1 legend: "missmatch = 1 or 2 allele and maximum 1 antigen missmatch in unrelated donors". TSV patient level: unrelated x HLA = ident 11, mismatch 12, haplo 1; i.e. half of unrelated donors are mismatched. Patient 17 (biopsy_10) is Donor type "unrelated" but HLA "haplo" with PTCy/Tacro/MMF, which explains HLA haplo 10 vs Donor type haplo 9 biopsies.
   - **Impact**: DOCS (no schema column)
   - **Suggested fix**: "unrelated (matched or 1-2 allele mismatched unrelated donor)"; flag Patient 17 as an internal inconsistency.
   - **Confidence**: high

8. **`Indoxylsulfate` meaning/notes: wrong mechanism and likely wrong direction**
   - **Where**: dictionary row `Indoxylsulfate [µmol/mmol creatinine]`: "marker of gut barrier integrity"; note "inversely correlated with antibiotic exposure and Treg infiltration (Figure 2H, S2E)"
   - **Evidence**: Results: "antibiotic exposure (ABX) and indoxyl sulfate levels were oppositely correlated with PC2 and Treg infiltration ... ABX and indoxyl sulfate were associated with low and high microbial diversity (ref 22), respectively"; ref 22 Weber 2015 "Low urinary indoxyl sulfate levels ... reflect a disrupted microbiome". Table S4 PC2 log2fc: ABX +0.45, Indoxylsulfate -0.94 (opposite signs). Since ABX goes with low Tregs, indoxyl sulfate goes with higher Treg infiltration, not inverse. It is a microbiome-activity marker, not a barrier marker. Figure refs are 2H, 2I, S2D (S2E is the ABX plot).
   - **Impact**: DOCS
   - **Suggested fix**: "urinary microbiome-derived tryptophan metabolite; marker of commensal microbiome; opposite to ABX on PC2 (Figure 2H/2I, S2D; Table S4)".
   - **Confidence**: medium (direction rests on reading "oppositely" plus Table S4 signs)

9. **Same-day label conflicts in the 16S set: example to log is Patient 60, not (only) Patient 64**
   - **Where**: CLAUDE.md "Event days": "Patient 64 has Screening (sigmoid, Lerner 0) and Onset (duodenum, Lerner 3) on day 210"
   - **Evidence**: Patient 64 has at most one row in the 16S TSV (the pair is from the full 83-row Table S1). Within the 16S set: Patient 60 day 14 has biopsy_09 (scRNAseq, Onset) and biopsy_c38 (ChipCytometry, Screening), both sigmoid, both Lerner 0, clinical 2/0; this patient's `agvhd_day_rel_transplant` = 14 comes from the Onset row while the same-day row says "no clinical GvHD". Patient 56 day 154: Onset (scRNAseq) vs Course (Chip), and also steroid treatment yes vs no and age 55-60 vs 50-54 on the same day. Both conflicts are scRNAseq row vs ChipCytometry row, matching the Conversion note that Patients 56 and 59 differ between the two datasets' rows.
   - **Impact**: DOCS (day 14 is still a valid upper bound for Patient 60)
   - **Suggested fix**: log Patient 60 and Patient 56 as the 16S-set cases; note the pattern is scRNAseq vs ChipCytometry rows of the same patient.
   - **Confidence**: high

10. **`GvHD` meaning column still describes a GvHD finding** (minor; notes already corrected)
   - **Where**: dictionary row `GvHD`, meaning "Binary indicator of GvHD at the biopsy (1 = GvHD, 0 = no GvHD)"
   - **Evidence**: TSV: GvHD = 1 for all 37 Onset/Course rows, 0 for all 15 Screening/Sceening rows. Notes say this, meaning does not.
   - **Impact**: DOCS
   - **Suggested fix**: meaning = "biopsy context flag (Onset/Course = 1, Screening = 0), duplicates Bx Timepoint".
   - **Confidence**: high

11. **Minor dictionary items**
   - `Bx Timepoint` note says the 'Sceening' biopsy is "not individually identified": it is biopsy_c13 (Patient 04, day 39). DOCS, high.
   - `Biopsy MAP`: paper cites Levine 2015 (ref 81, Ann Arbor score) as the ELISA method; MAP is conventionally "MAGIC algorithm probability" (Hartwell 2017), not "Prediction". Observed range 0.035-0.783. DOCS, low.
   - `Origin`: 'Colon asc' (ascending colon) not expanded. DOCS, low.

## Checked, no issue
- CLAUDE.md patient counts: `gut_gvhd` 28/11, `agvhd` 31/8, 15 gut and 17 aGVHD patients with an Onset biopsy, PBSC 33 / BM 6, prophylaxis CyA/MTX 25, PTCy/Tacro/MMF 10, CyA/MMF 3, CyA/Bortezomib 1, Patient 57 the only within-patient grade change (4/4 day 21, 3/3 day 22).
- `GvHD` = Bx Timepoint exactly; `GvHD (Lerner)` vs `GvHD` discordance 2 + 2 as stated.
- `clinical GvHD total` is consistent with Glucksberg overall grade given the GI stage (finding 3); legend quote correct.
- Bx Timepoint definitions match Table S1 legend and Results p.4.
- ABX definition matches STAR Methods (>=24 h before; "no" = none or stopped >=14 days before).
- Conditioning legend expansions (FBM, FTM, FLAMSA, VP16, Cy2) and "Standard" all TBI-based; age-band midpoint rule and Patient 56 = 52 (Patient 59's cross-dataset age conflict does not occur in the 16S set: all 4 of its rows are ChipCytometry, 50-54).
- Dataset/Type counts (37/10/5; FFPE 37 / SCS 15), steroid counts (treatment yes 37, refractory yes 29), gender, Diagnosis (incl. 'Hdogkin' x1), Donor age '50-55'/'50-54', d after aHSCT range 14-479, 16S from stool (V1-3, Ion Torrent, dada2 ASVs).
- Biomarkers ST2/Reg3a/MAP are serum, measured at onset and where available at biopsy (STAR Methods); 'Biopsy' prefix reading correct.

## Limits
- No run-to-biopsy mapping, so finding 1's effect on the merged table could not be computed.
- The Lerner key (finding 6) and MAP expansion rest on knowledge outside the skill; the paper gives neither.
- Whether clinical grades are at-biopsy or patient-maximum (finding 3) is inferred from the data pattern; the paper states at-biopsy.
