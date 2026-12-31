# =============================================================================
# disease_group: a coarse disease grouping built on the harmonized `disease`
# column. Five drop-in pieces for the Project 1 harmonizer, plus tests.
#
#   PIECE 1  harmonize_gvhd_metadata.R  directly after harmonize_disease()
#   PIECE 2  harmonize_gvhd_metadata.R  target_cols, immediately after "disease"
#   PIECE 3  harmonize_gvhd_metadata.R  harmonize_all(), the bind_rows() pipe
#   PIECE 4  harmonize_gvhd_metadata.R  build_qa(), and its returned list()
#   PIECE 5  test_harmonize_gvhd_metadata.R  Part 1 (unit) and Part 2 (e2e)
# =============================================================================


# -----------------------------------------------------------------------------
# PIECE 1
# -----------------------------------------------------------------------------
# disease_group
#
# A coarse grouping of the spelled-out `disease` labels (decided with Sophie
# 2026-12-07). It starts from Fujimoto's four categories, the least detailed
# disease coding of any study (acute leukemia, malignant lymphoma, MDS/MPN,
# other disease), and splits it further in three ways:
#   * multiple myeloma / plasma cell disorder and CLL are their own groups
#     rather than falling into "other disease";
#   * CML joins MDS/MPN, which becomes "MDS/MPN/CML";
#   * "none" carries donor rows through unchanged.
#
# The input is the HARMONIZED disease value (lower-cased here), never a source
# label, so a grouping decision is made once per disease and holds for every
# study. Judgement calls (see the decision log for the reasoning):
#   * precursor T-lymphoblastic lymphoma/leukemia, leukemia unspecified
#     (Ingham), myeloid sarcoma (Vallet, Orberg) and blastic plasmacytoid
#     dendritic cell neoplasm (Orberg) -> acute leukemia;
#   * CMML with T-lymphoblastic lymphoma (Vallet "Dual Hemopathy"), CMML, JMML
#     and refractory cytopenia of childhood -> MDS/MPN/CML;
#   * T-cell prolymphocytic leukemia (Orberg, 1 patient) -> malignant lymphoma
#     (WHO mature T-cell neoplasm). PROVISIONAL, awaiting Sophie's decision.
#   * Liu "T-cell leukemia/lymphoma" (TCL, 5 patients) is deliberately NA.
#     The Liu paper lists TCL apart from both ALL and NHL in Table 1 and gives
#     no per-patient subtype, and the raw metadata only says "TCL", so these
#     patients cannot be put on either side of the acute leukemia / lymphoma
#     split. They are listed in disease_group_unresolved so QA can tell them
#     apart from a label nobody has grouped yet.
# A harmonized disease value that is neither grouped nor listed as unresolved
# returns NA and shows up in QA table ungrouped_disease_values.
# -----------------------------------------------------------------------------
disease_group_levels <- c(
  "acute leukemia",
  "malignant lymphoma",
  "MDS/MPN/CML",
  "multiple myeloma/plasma cell disorder",
  "CLL",
  "other disease",
  "none"
)

# Harmonized disease values that are grouped as NA on purpose (lower-cased).
disease_group_unresolved <- c(
  "t-cell leukemia/lymphoma"
)

harmonize_disease_group <- function(disease) {
  d <- str_to_lower(clean_chr(disease))
  case_when(
    is.na(d) ~ NA_character_,
    d == "none" ~ "none",

    d %in% c(
      "acute leukemia",                                   # Fujimoto category
      "acute lymphoblastic leukemia",
      "b-cell acute lymphoblastic leukemia",
      "t-cell acute lymphoblastic leukemia",
      "common (pre-b) acute lymphoblastic leukemia",
      "pro-b (null cell) acute lymphoblastic leukemia",
      "precursor t-lymphoblastic lymphoma/leukemia",      # same entity as T-ALL
      "acute myeloid leukemia",
      "acute myeloid leukemia, not otherwise specified",
      "acute myelomonocytic leukemia (fab m4)",
      "secondary acute myeloid leukemia following myelodysplastic syndrome",
      "secondary acute leukemia",
      "other acute leukemia",
      "biphenotypic acute leukemia",
      "myeloid sarcoma",                                  # extramedullary AML
      "blastic plasmacytoid dendritic cell neoplasm",
      "leukemia, unspecified"                             # Ingham pediatric
    ) ~ "acute leukemia",

    d %in% c(
      "malignant lymphoma",                               # Fujimoto category
      "hodgkin lymphoma",
      "non-hodgkin lymphoma",
      "b-cell non-hodgkin lymphoma",
      "t-cell non-hodgkin lymphoma",
      "diffuse large cell non-hodgkin lymphoma",
      "t-cell prolymphocytic leukemia"                    # PROVISIONAL
    ) ~ "malignant lymphoma",

    d %in% c(
      "myelodysplastic syndrome or myeloproliferative neoplasm",  # Fujimoto
      "myelodysplastic syndrome",
      "myelodysplastic syndrome, unspecified",
      "refractory cytopenia of childhood",                # pediatric MDS
      "myeloproliferative neoplasm",
      "myelodysplastic/myeloproliferative neoplasm",
      "chronic myelomonocytic leukemia",                  # WHO MDS/MPN
      "chronic myelomonocytic leukemia with t-lymphoblastic lymphoma",
      "juvenile myelomonocytic leukemia",                 # WHO MDS/MPN-type
      "myelofibrosis",
      "primary myelofibrosis",
      "post-essential thrombocythemia myelofibrosis",
      "chronic myeloid leukemia"
    ) ~ "MDS/MPN/CML",

    d %in% c(
      "multiple myeloma",
      "multiple myeloma or other plasma cell disorder"
    ) ~ "multiple myeloma/plasma cell disorder",

    d %in% c(
      "chronic lymphocytic leukemia"
    ) ~ "CLL",

    d %in% c(
      "other disease",                                    # Fujimoto category
      "aplastic anemia",
      "severe aplastic anemia",
      "bone marrow aplasia",
      "thalassemia major",
      "chronic granulomatous disease",
      "hemophagocytic lymphohistiocytosis",
      "familial hemophagocytic lymphohistiocytosis",
      "severe combined immunodeficiency (t-b- scid)",
      "cd40 ligand deficiency (hyper-igm syndrome)",
      "hurler syndrome (mucopolysaccharidosis type ih)",
      "malignant infantile osteopetrosis",
      "chronic active epstein-barr virus infection / immunodeficiency"
    ) ~ "other disease",

    # disease_group_unresolved and anything not yet grouped.
    TRUE ~ NA_character_
  )
}


# -----------------------------------------------------------------------------
# PIECE 2: target_cols, replace the "disease" entry with these lines
# -----------------------------------------------------------------------------
#   "disease",
#   # Coarse grouping of disease (harmonize_disease_group); levels in
#   # disease_group_levels. Liu TCL is deliberately NA.
#   "disease_group",


# -----------------------------------------------------------------------------
# PIECE 3: harmonize_all(), group once after all studies are bound
# -----------------------------------------------------------------------------
# Each study's to_schema() already adds disease_group as NA; it is filled here
# so the grouping lives in one place instead of nine transmute() calls (which
# also sidesteps the transmute() shadowing gotcha: Ingham and Liu have a raw
# column named `disease`).
#
#   metadata <- bind_rows(
#     ...
#   ) %>%
#     mutate(disease_group = harmonize_disease_group(disease)) %>%
#     select(all_of(target_cols))


# -----------------------------------------------------------------------------
# PIECE 4: build_qa(), next to noncanonical_disease_values
# -----------------------------------------------------------------------------
#   # Both empty when correct.
#   noncanonical_disease_group_values <- metadata %>%
#     distinct(study, disease_group) %>%
#     filter(!is.na(disease_group), !disease_group %in% disease_group_levels) %>%
#     arrange(study, disease_group)
#
#   ungrouped_disease_values <- metadata %>%
#     filter(!is.na(disease), is.na(disease_group),
#            !str_to_lower(disease) %in% disease_group_unresolved) %>%
#     count(study, disease, name = "n_samples")
#
#   # Informational: patients (not samples) per group and study.
#   disease_group_by_study <- metadata %>%
#     filter(sample_source == "patient", !is.na(person)) %>%
#     distinct(study, person, disease_group) %>%
#     count(study, disease_group, name = "n_patients")
#
# and add to the returned list():
#   noncanonical_disease_group_values = noncanonical_disease_group_values,
#   ungrouped_disease_values = ungrouped_disease_values,
#   disease_group_by_study = disease_group_by_study,


# -----------------------------------------------------------------------------
# PIECE 5: tests for test_harmonize_gvhd_metadata.R
# -----------------------------------------------------------------------------
# Part 1 (unit), after the disease block:
#
# cat("\n--- disease_group ---\n")
# check("disease_group follows disease in target_cols",
#       identical(target_cols[which(target_cols == "disease") + 1], "disease_group"))
# check("every canonical disease value is grouped or explicitly unresolved", {
#   g <- harmonize_disease_group(canonical_disease_values)
#   all(!is.na(g) | str_to_lower(canonical_disease_values) %in% disease_group_unresolved)
# })
# check("every group returned is a disease_group_levels value",
#       all(na.omit(harmonize_disease_group(canonical_disease_values)) %in%
#             disease_group_levels))
# check("unresolved values really return NA",
#       all(is.na(harmonize_disease_group(disease_group_unresolved))))
# check("grouping is case- and whitespace-insensitive; NA stays NA",
#       identical(harmonize_disease_group(c(" Acute Myeloid Leukemia ", NA, "none")),
#                 c("acute leukemia", NA, "none")))
# check("an ungrouped label returns NA",
#       is.na(harmonize_disease_group("not a disease")))
# check("decisions of 2026-12-07 hold", identical(
#   harmonize_disease_group(c(
#     "chronic myeloid leukemia", "chronic lymphocytic leukemia",
#     "multiple myeloma", "multiple myeloma or other plasma cell disorder",
#     "precursor T-lymphoblastic lymphoma/leukemia", "leukemia, unspecified",
#     "myeloid sarcoma", "blastic plasmacytoid dendritic cell neoplasm",
#     "chronic myelomonocytic leukemia with T-lymphoblastic lymphoma",
#     "T-cell leukemia/lymphoma")),
#   c("MDS/MPN/CML", "CLL",
#     "multiple myeloma/plasma cell disorder", "multiple myeloma/plasma cell disorder",
#     "acute leukemia", "acute leukemia", "acute leukemia", "acute leukemia",
#     "MDS/MPN/CML", NA)))
#
# Part 2 (e2e), after the disease QA checks:
#
# check("QA noncanonical_disease_group_values is empty",
#       nrow(qa$noncanonical_disease_group_values) == 0)
# check("QA ungrouped_disease_values is empty",
#       nrow(qa$ungrouped_disease_values) == 0)
# if (nrow(qa$ungrouped_disease_values) > 0) print(as.data.frame(qa$ungrouped_disease_values))
# check("disease_group is NA only where disease is NA or Liu TCL", {
#   na_g <- md[is.na(md$disease_group), ]
#   all(is.na(na_g$disease) |
#         (na_g$study == study_labels[["liu"]] & na_g$disease == "T-cell leukemia/lymphoma"))
# })
# check("each person has exactly one disease_group", {
#   pg <- unique(md[!is.na(md$person), c("study", "person", "disease_group")])
#   !any(duplicated(pg[, c("study", "person")]))
# })
# cat("\n  patients per disease_group and study:\n")
# print(as.data.frame(qa$disease_group_by_study), row.names = FALSE)
