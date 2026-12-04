# Vallet (Vallet 2023, ALLOZITHRO substudy): audit findings

Sources: skill vallet2023-paper (paper.md, Table 1 parts 1 and 2, Tables S1 to S3), the parent trial paper (Bergeron et al., JAMA 2017, PMC5817485, read through WebFetch summaries, not verbatim full text), the TSV (118 samples, 50 patients, every non-sample column constant within patient), harmonize_vallet() (R lines 1296 to 1474), the decision log, and the workbook sheets.

Key cross-check: paper Table 1 counts **samples** (33+25+36+24 = 118). It reproduces the TSV sample counts exactly for DRI (6/41/71), disease status (28/39/51), donor (44/74), CMV D/R (35/26/18/39, donor first), stem cell source (105/6/7), conditioning (30/88), prophylaxis (28/84/6), aGVHD code (72/25/21), cGVHD grade (40/20/5, 53 none), nutrition (19/68/28/3 unknown) and female sex (34). So Table 1 describes these 118 sequenced samples. Table S1 describes 55 patients and 148 samples, a larger set than the TSV.

## Findings

1. **Conditioning intensity: "non myeloablative" is mapped to NMA, but the source only splits MAC from non-MAC**
   - **Where**: harmonized `conditioning_intensity`. Code lines 1400 to 1420 (`"non myeloablative" ~ "NMA"`, comment "No RIC patients present"). Log entry "2026-08-18, Conditioning variables", Vallet row ("non myeloablative → NMA; no RIC patients"). Dictionary row `conditioning`.
   - **Repo says**: code and log say "non myeloablative → NMA; no RIC patients". The dictionary says "non myeloablative = reduced-intensity or non-myeloablative conditioning", so the repo contradicts itself.
   - **Evidence**: the variable has only two levels (TSV: 30 samples / 15 patients myeloablative, 88 / 35 non myeloablative). Vallet Table 1 and Table S1 print only "Myeloablative / Non(-)myeloablative". The parent trial's Table 1 also has only "Myeloablative 30% / Nonmyeloablative 70%". By WebFetch's reading, "reduced-intensity" appears nowhere in that article and no footnote defines the category. A binary split like this is "MAC vs everything else", so RIC patients cannot be ruled out. On domain grounds, 70% true NMA in a 2014 to 2015 adult cohort (median age 55) would be implausible. Most of these patients are likely RIC.
   - **Impact**: VALUES. 88 samples (35 patients) are labelled NMA, which is more specific than the source supports. This biases any MAC/RIC/NMA comparison across studies.
   - **Suggested fix**: do not assert NMA. Either set non-MAC to NA for intensity and keep MAC, or add a canonical "non-MAC" level (RIC or NMA, unresolved). Record which you chose in the log and the Value_Map.
   - **Confidence**: medium-high. The data and tables are certain. The RIC content is inferred.

2. **Relapse horizon: harmonized relapse is any relapse to last follow-up, not the paper's 12-month endpoint**
   - **Where**: dictionary rows `relapse` and `relapse01`. Harmonized `relapse` and `relapse_day_rel_transplant` (code lines 1460 to 1465). Workbook Harmonization_Summary rows 17 and 18.
   - **Repo says**: "Binary indicator of whether the patient ever relapsed during follow-up". The horizon is never compared with the paper.
   - **Evidence**: the paper's outcome is "relapse at 12 months" (Results; Table 1: relapse 33, death before 12 months 9, no event 76 samples). Deriving a 12-month status from the TSV (`relapse==1` with dat.relapse minus dat.hsct ≤ 365) reproduces 33 / 9 / 76 exactly. `relapse01` is 1 for 44 samples (18 patients). Relapse days range from 22 to 662, and 4 of the 18 relapses fall after day 365.
   - **Impact**: DOCS. The rule matches the canonical "during available follow-up". It would become VALUES if the meta-analysis meant to use the authors' 12-month outcome.
   - **Suggested fix**: say in the dictionary and log that `relapse`/`relapse01` cover all follow-up (to day 662) and that Table 1's 12-month figure is a truncation at day 365. Follow-up is uneven: dat.lfu runs from day 62 to day 864, median 677.5.
   - **Confidence**: high.

3. **BOS is one patient, not two**
   - **Where**: dictionary rows `bos`, `dat_bos`, `vemsBos`. Log "Secondary post-transplant outcomes" ("Manuscript Table 1 confirms exactly 2 cases (both confirmed by the 2 'yes' values)"). Code comment at line 1407 ("manuscript Table 1 confirms exactly 2 cases").
   - **Repo says**: "Only 2 patients in this cohort developed BOS".
   - **Evidence**: both `bos == yes` rows are one patient, 002-2116-B-A (the same dat_bos 2016-03-07 and vemsBos "2,62"). Table 1 counts samples (0/0/1/1, that patient's 2 samples falling in enterotypes 3 and 4). Table S1 gives "Yes 1 (1.8)" of 55 patients.
   - **Impact**: DOCS. The 2/118 sample values are unchanged. The NA→0 rule is supported by Table S1, which shows 1 of 55 patients with BOS and so implies the rest are negative.
   - **Suggested fix**: change "2 patients" to "1 patient (2 samples)" in the dictionary, log and code comment.
   - **Confidence**: high.

4. **aGVHD with no date or grade is one patient, not three**
   - **Where**: code comment at lines 1347 and 1348. Log "Time-to-event outcome blocks…", bullet "Vallet: 3 patients have agvhd = 1 with no date and no grade".
   - **Repo says**: "Three patients have agvhd = 1 with no recorded date or grade".
   - **Evidence**: there are 3 samples, all from patient 002-2207-A-A. At patient level, agvhd = 1 for 31 patients, 30 of whom have a date.
   - **Impact**: DOCS.
   - **Suggested fix**: change to "1 patient (3 samples)".
   - **Confidence**: high.

5. **Wrong transplant_type source counts in the log**
   - **Where**: log "2026-08-18, transplant_type", bullets "Vallet csh_type = PBC… all 118 Vallet patients" and "Vallet: PBC (n=115), cord blood (n=2), bone marrow (n=1)".
   - **Evidence**: the TSV has PBC 105, cord blood 7 and bone marrow 6 samples (46 / 2 / 2 patients). Table 1 agrees (peripheral blood 105, bone marrow 6, cord blood 7).
   - **Impact**: DOCS. The mapping is correct and the harmonized values are right.
   - **Suggested fix**: correct the counts, and write "samples" instead of "patients".
   - **Confidence**: high.

6. **aGVHD grading system is stated as Glucksberg/Seattle without support**
   - **Where**: dictionary row `grad.agvhd` ("Glucksberg/Seattle grade"). Code comment at line 1338.
   - **Evidence**: Vallet 2023 never names a grading system. The parent trial's Methods, as summarised by WebFetch, say aGVHD and extrathoracic cGVHD were assessed "according to the NIH criteria … with a grading scale from 1 to 4 for acute GVHD". Its reference list cites the 1994 consensus conference (modified Glucksberg). The TSV holds overall grades 1 to 3 only: 11 / 38 / 20 samples.
   - **Impact**: DOCS. agvhd_grade is still the overall 1 to 4 grade, so values are unchanged.
   - **Suggested fix**: write "overall aGVHD grade (I–IV; trial cites NIH criteria / 1994 consensus); system not stated in Vallet 2023".
   - **Confidence**: medium. The trial text came through a WebFetch summary, not a verbatim read.

7. **Dictionary misdescribes dat.endstudy, and one patient's end of observation is shortened**
   - **Where**: dictionary row `dat.endstudy` (notes: "coincides … with dat.lfu for some alive patients (including some who relapsed, e.g., CS257)"). Harmonized `end_observation_day_rel_transplant` (code lines 1357 to 1385).
   - **Evidence**: dat.endstudy is present for 18 patients. For 17 it equals dat.death. All 17 deceased patients have it, and for all of them dat.lfu also equals dat.death. Only one alive patient has it: 002-2107-P-G (PG216, relapsed), with endstudy 2016-07-21 and lfu 2016-07-29. It does not match lfu for any alive patient. CS257 (002-1212-C-S) has dat.endstudy NA. In effect, the field is the death date plus one exit date.
   - **Impact**: DOCS, plus a minor VALUES effect on 1 patient. Because the code takes pmin, PG216's end of observation is day 723, not day 731 (the last contact), with reason EOS.
   - **Suggested fix**: rewrite the dictionary note with the 17 + 1 pattern. Decide whether PG216 should be censored at lfu (731).
   - **Confidence**: high on the facts. The value choice is low priority.

8. **The "non-null dat.relapse on code-2 rows" caveat describes rows that do not exist**
   - **Where**: dictionary row `relapse` ("dat.relapse may be non-null for rare patients coded as 2"). Workbook Harmonization_Summary row 18 caveat ("Rare non-null dat.relapse values on competing-event rows are ignored by design").
   - **Evidence**: all 12 relapse = 2 samples (5 patients) have dat.relapse NA and dat.death present. relapse = 1 has 44 samples (18 patients), 12 of whom later died. The relapse = 0 rows (27 patients) are all alive.
   - **Impact**: DOCS.
   - **Suggested fix**: delete the caveat.
   - **Confidence**: high.

9. **cGVHD = 0 includes deaths without cGVHD, and no competing-risk caveat says so**
   - **Where**: harmonized `cgvhd` (code lines 1352 to 1355). Log cGVHD rule.
   - **Evidence**: 22 patients have no cGVHD, and 11 of them died. Table 1 and Table S1 label this group "No event at the last follow-up". The aGVHD block documents its competing-death truncation (code 2 → 0). The cGVHD block has no matching caveat.
   - **Impact**: DOCS.
   - **Suggested fix**: add the same informative-censoring note to the cGVHD rule. The NIH mild/moderate/severe instrument is supported by the trial ("NIH criteria", global score mild/moderate/severe).
   - **Confidence**: high.

10. **One "Other malignancies" patient is harmonized to AML**
    - **Where**: harmonized `disease` from `diagnosis2`.
    - **Evidence**: one patient has diagnosis = "Other malignancies", diagnosis2 = "AML" and diag.other = "SARCOME GRANULOCYTAIRE" (myeloid/granulocytic sarcoma). Paper Table 1 counts AML as 23 samples, keeping this patient under Other malignancies. The harmonized output has 24 AML samples.
    - **Impact**: VALUES for 1 patient. This is a judgement call: WHO classes myeloid sarcoma as AML-equivalent, so the mapping is defensible.
    - **Suggested fix**: keep the mapping, but note it in the log, or map to "other hematologic disease" if paper concordance matters.
    - **Confidence**: low (it is a judgement call).

11. **Minor dictionary claims the sources do not support**
    - **Where**: dictionary row `donor_type` ("related = HLA-matched related; unrelated = HLA-matched unrelated").
    - **Evidence**: the trial footnote reports 9/10 HLA-mismatched unrelated donors (50 in the trial).
    - **Impact**: DOCS.
    - **Suggested fix**: drop "HLA-matched".
    - **Confidence**: medium.
    - Also: in `csh_type`, "(mobilised with G-CSF)" is unsourced. Remove it.

12. **Workbook rows for Vallet are stale (already known)**
    - **Where**: Harmonization_Summary and Value_Map (Vallet). Per-study sheet `harmonized_name`.
    - **Evidence**: the workbook still uses yes/no for death and relapse and names the column `relapse_time_rel_transplant`. It has no rows for timepoint, nutrition, transplant_type, conditioning, prophylaxis, the agvhd/cgvhd triples, end_observation or BOS. The code uses 1/0 and `relapse_day_rel_transplant`.
    - **Impact**: DOCS. This is already listed as "still owed" and batched for C5 in CLAUDE.md, so it is not a new decision. When that batch is applied, take findings 1, 3 and 4 into account rather than copying from the log.
    - **Confidence**: high.

## Checked, no issue
- `sex` from `gender`: 1 = male, 2 = female, confirmed by Table 1's 34 female samples matching gender == 2 (34).
- `person` from `allozithro_id` (50 IDs, one-to-one with sample_name_prefix).
- `sample_day_rel_transplant`: j.hsct equals sample.time minus dat.hsct for all 118 samples (0 mismatches); j.cond equals sample.time minus dat.cond. Range is -8 to 53, consistent with "week before to 6 weeks after".
- `timepoint` override: 13 samples fall before day -1. One is pre-conditioning (drawn 1 day before dat.cond) and 12 are conditioning. The final distribution is identical to the shared rule in this cohort.
- `agvhd`: code 1 → 1, codes 0 and 2 → 0 (72/46 samples). This matches Table 1 and the code-2 deaths (all 10 code-2 patients have dat.death).
- `agvhd_grade` (present only when agvhd = 1). `agvhd_day_rel_transplant` runs from day 10 to 101, with none negative.
- `cgvhd`, `cgvhd_stage`, `cgvhd_day_rel_transplant`: date and grade are present together (65 / 53). Day range is 41 to 712.
- `death` and `death_date`: dat.lfu equals dat.death for all 17 deceased patients. No death falls after lfu.
- End-observation reasons: no patient has lfu earlier than endstudy, so "lost to follow up" never fires (confirmed).
- `gvhd_prophylaxis` and `gvhd_prophylaxis_cni`: ciclosporin backbone confirmed by Tables S1 and 1. "Other" covers 6 samples / 2 patients. No PTCy (Table S1).
- `transplant_type` mapping, and `nutrition` ("parenterale" corresponds to Table 1 "Intravenous"; oral_supplementation collapses into oral, 8 samples). Nutrition is a patient-level exposure "during the procedure" (Table S2) and is applied to every sample, including pre-transplant ones. That reads the variable as an exposure, not as status at sampling.
- `disease` mappings for CMML, biphenotypic, myelofibrosis and Dual Hemopathy (diag.other: CMML with T-lymphoblastic lymphoma). Gut, skin and liver GVHD are correctly left NA (no organ data).
- Dictionary: `disease_status` (trial: CR1 / other CR / "any situation other than complete remission"), `dri`, and `cmvDR` (donor/recipient order confirmed against Table 1 counts).

## Limits
- I read the parent JAMA trial only through WebFetch summaries. The NIH aGVHD grading statement and the absence of any RIC category were not checked verbatim.
- Whether "non myeloablative" contains true NMA regimens cannot be settled without regimen-level data. Neither the TSV nor the paper has drug names.
- The paper does not state the onset definition of dat.agvhd or dat_cgvhd, the vemsBos timing, or the meaning of dat.azm_stop.
- The TSV has 50 patients and 118 samples against the paper's 55 and 148, so patient-level Table S1 counts cannot be reconciled one to one. Sample-level Table 1 reconciles exactly.
