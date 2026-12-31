# Claims primary-source check

Stage two of the claims network. `../claim-network/` records what each **review** says about a
microbial taxon and GVHD. This folder records what the **primary source** actually reports, and
gives every review claim a verdict against its own paper.

Started 2026-12-31. Nothing here is built yet beyond this note.

## Why it is separate from claim-network

The two stages answer different questions and need different rules. `claim-network/CODEBOOK.md`
forbids using any knowledge of the cited paper, which is exactly what this stage is for. Keeping
them apart lets each codebook stay internally consistent, and lets the review claims stand as the
rough draft they are.

## Inputs

- `../claim-network/reviews/claims_linked.csv`, the 767 review claim rows to be checked.
- `../../../paper-skills/<key>/skills/<skill>-paper/`, converted primary papers, installed as
  skills by `paper-skills/sync-skills.sh`.
- The ranked source list produced 2026-12-30: 116 unique primary papers behind 680 claim rows,
  of which 6 are already converted. The top 30 carry 73 percent of the rows.

## Planned layout

    claims-primary/
    ├── CODEBOOK.md              rules, verdict vocabulary, controlled values, changelog
    ├── papers/<paper_key>/
    │   ├── findings.json        pass 1, what the paper reports, written without seeing the claims
    │   ├── verdicts.json        pass 2, claim-by-claim comparison and decisions
    │   └── tables/              extracted result tables as CSV
    ├── scripts/                 validation, viewer, build
    └── output/

Two row types, unlike `claim-network`, which only has proposals:

- **Verification rows**, one per existing claim row, keyed on `(statement_id, ref_id)`. The 519
  statement IDs expand to 767 rows across cited references, so `statement_id` alone is not unique.
- **Discovery rows**, taxa a paper reports that no review mentioned. These need their own IDs.

## Open decisions, before the codebook is written

1. **Scope of discovery.** Proposed: bound it to the paper's own reporting, meaning every taxon
   the paper itself reports as associated with a GVHD outcome, plus every taxon in any table
   reporting GVHD-outcome associations, with non-significant rows kept as a flagged class. Not
   Claude's judgement about what is interesting.
2. **Shared vocabulary.** `direction`, `evidence` and the mechanism scheme must not drift between
   the two codebooks. Proposed: import them from `../claim-network/scripts/claimlib.py` rather
   than restating them here.

## Known data issue

Two claim rows from Ji 2024 point at the wrong reference records, a NEJM correspondence letter and
a BBMT meeting abstract rather than the Peled 2020 and Jenq 2012 articles. Those two papers cannot
be checked here until the citation dictionary is corrected. See the project note
`claude/duplicate-reference-ids.md`.
