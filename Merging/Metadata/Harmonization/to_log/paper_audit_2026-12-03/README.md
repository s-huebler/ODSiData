# Paper audit of the nine-study harmonization (2026-12-03)

Each study's dictionary sheet and harmonization rules (code, decision log,
workbook) were checked against its paper and supplement, using the
`gvhdcohort` paper skills, with counts recomputed from the `*_meta_qiime.tsv`
files. One findings file per study sits next to this README. Nothing in the
repo was changed by the audit. Items are worked through with Sophie one at a
time; record each decision in `Merging/CLAUDE.md` or the decision log as usual.

## Findings that change harmonized values

| # | Study | Finding | Confidence |
|---|---|---|---|
| 1 | OrbergMO | Paper Source Data (Fig. 5 / ED Fig. 6, 2-year follow-up, one row per patient) disagrees with the TSV's 1-year outcomes for 12 patients, e.g. M-AF died day 72 (TRM) and M-AJ relapsed day 29, died day 53, both alive in the TSV; M-AR is severe GI-GvHD (TSV grade 1) and died day 172 (TSV 204); M-AS relapsed day 256, died day 316 (TSV TRM, death 365). Needs a choice of source | high (conflict) |
| 2 | OrbergMO | `Graft_type` 1 = bone marrow (13/13 match to Source Data), not undefined | high |
| 3 | OrbergMO | Timepoint POST is "day 35 or later", not day 35: sample day should be NA for 23 POST samples; M-AV's onset day 35 no longer holds | high (bin), medium |
| 4 | Artacho | `Myelosuppression` is conditioning intensity (S1 footnote e: 0 complete, 1 reduced; Methods "conditioning intensity, either reduced or complete"), not a toxicity outcome | high |
| 5 | Artacho | `Parenteral.Nutrition` "No" mapped to `enteral` without support (126 samples) | high |
| 6 | Fujimoto | Supp. Table 2 gives real per-organ max stages; harmonizer copies the overall grade into organ stage columns (wrong for 11/14 gut and 11/14 skin patients) | high |
| 7 | Fujimoto | Patients 011 and 032 are one person (032 = 011 re-transplanted) | high |
| 8 | Liu | `bloodstream_infection` uses `infection_details`, which is infections in the 30 days before baseline: 5 recipients wrongly BSI = 1 | high |
| 9 | Liu | CCHWVERY gets death at day 100 (the follow-up landmark, not a death day); cGVHD blank = 0 for 3 early deaths | medium |
| 10 | Ingham | `cgvhd` coded 0 for all, but 5/30 had chronic GvHD (Table S1); P24 at day +187 (Fig. 6) | high |
| 11 | Ingham | ERR2666947 is the blank extraction control, not a patient sample | high |
| 12 | Ingham | `cause_of_death` left as EBMT codes although the legend is in the dictionary; workbook guesses invert it | high |
| 13 | Ingham | `X10Ab` counted as serotherapy (P17, P22) without support; disease mapping misses JMML, NHL and 5 others | medium / high |
| 14 | DAmico | Hand-coded pre-HSCT days wrong for 7/20 patients vs Fig. 1 (5 samples change timepoint bin) | high |
| 15 | DAmico | P6 died by day 100 but end of observation is "administrative"; mucositis "/" and blank coded 0; MAC asserted but not in the paper (P7 Cy/Flu/TBI) ; nutrition "mixed" for 3 group-assigned patients | high / medium |
| 16 | Vallet | "non myeloablative" mapped to NMA; source only splits MAC vs non-MAC (88 samples) | medium-high |
| 17 | Vallet | PG216 end of observation day 723 vs last contact 731; one granulocytic sarcoma mapped to AML | high / low |
| 18 | Spindelboek | K4389-26/27 are donor runs typed `patient` in ENA (28 donor runs = 14 specimens, matching the paper) | high |
| 19 | Spindelboek | Survivors' last observation is not discharge day (G and H have later samples; follow-up to 2019-12-31) | high |
| 20 | Spindelboek | `Infection` covers post-first-FMT only; G's NA means none (BSI = 0, not NA) | high |
| 21 | Jarosch | Same-day biopsies share one stool profile (46 profiles for 52 rows): the run-to-biopsy join is one-to-many | high |

Documentation-only findings (wording, counts, grading-system names, stale
workbook text) are in each study's file.
