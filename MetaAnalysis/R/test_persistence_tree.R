# test_persistence_tree.R
# -----------------------------------------------------------------------------
# Covers:
#   * combine_models() across the six cases (abundance only, prevalence only,
#     both agreeing, both disagreeing, failed fit, nothing significant)
#   * persistence_tree_data() on combined output: directions, edge persistence
#   * persistence_tree_data() on a legacy-style call: unchanged node directions
#   * plot_persistence_tree() draws when every taxon is "Not significant"
#     under keep = "all"
# -----------------------------------------------------------------------------

suppressPackageStartupMessages({
  library(dplyr)
  library(tibble)
  library(tidyr)
  library(tidygraph)
  library(ggraph)
  library(ggplot2)
})

root <- Sys.getenv("ODSI_ROOT", unset = path.expand("~/Documents/ODSi/ODSiData"))
source(file.path(root, "Functions", "persistence_tree.R"))

# ---------------------------------------------------------------------------
# Toy lineage: Phylum -> ASV, with two phyla, seven ASVs
# ---------------------------------------------------------------------------
lineage <- tibble(
  feature = paste0("A", 1:7),
  Phylum  = paste0("P", c(1, 1, 1, 1, 2, 2, 2)),
  ASV     = paste0("A", 1:7)
)

# ---------------------------------------------------------------------------
# Toy results covering every case
# ---------------------------------------------------------------------------
results <- tribble(
  ~rank,    ~feature, ~model,      ~coef, ~pval,  ~q_outcome_combined, ~error,
  # A1 abundance only (linear sig, logistic not)
  "ASV",    "A1",     "linear",      1.5, 0.01,   0.05,  NA_character_,
  "ASV",    "A1",     "logistic",    0.3, 0.60,   0.80,  NA_character_,
  # A2 prevalence only (logistic sig, linear not)
  "ASV",    "A2",     "linear",     -0.2, 0.40,   0.60,  NA_character_,
  "ASV",    "A2",     "logistic",   -1.0, 0.02,   0.06,  NA_character_,
  # A3 both agree (positive)
  "ASV",    "A3",     "linear",      2.0, 0.005,  0.03,  NA_character_,
  "ASV",    "A3",     "logistic",    1.8, 0.015,  0.045, NA_character_,
  # A4 both disagree (linear + / logistic -)
  "ASV",    "A4",     "linear",      2.5, 0.003,  0.02,  NA_character_,
  "ASV",    "A4",     "logistic",   -2.0, 0.008,  0.035, NA_character_,
  # A5 linear would pass but errored; logistic not sig
  "ASV",    "A5",     "linear",      3.0, 0.001,  0.005, "fit failed",
  "ASV",    "A5",     "logistic",    0.5, 0.80,   0.95,  NA_character_,
  # A6 nothing sig
  "ASV",    "A6",     "linear",      0.1, 0.70,   0.85,  NA_character_,
  "ASV",    "A6",     "logistic",    0.2, 0.60,   0.80,  NA_character_,
  # A7 nothing sig
  "ASV",    "A7",     "linear",      0.1, 0.90,   0.95,  NA_character_,
  "ASV",    "A7",     "logistic",    0.1, 0.90,   0.95,  NA_character_,
  # P1 abundance sig
  "Phylum", "P1",     "linear",      1.0, 0.01,   0.05,  NA_character_,
  "Phylum", "P1",     "logistic",    0.3, 0.30,   0.50,  NA_character_,
  # P2 nothing sig
  "Phylum", "P2",     "linear",      0.0, 0.90,   0.95,  NA_character_,
  "Phylum", "P2",     "logistic",    0.0, 0.90,   0.95,  NA_character_
)

# ---------------------------------------------------------------------------
# 1) combine_models with p < 0.05
# ---------------------------------------------------------------------------
cat("--- combine_models (p < 0.05) ---\n")
combined <- combine_models(results, 0.05, "p")
print(combined, n = Inf)

expected <- tibble(
  rank          = c("ASV","ASV","ASV","ASV","ASV","ASV","ASV","Phylum","Phylum"),
  feature       = c("A1","A2","A3","A4","A5","A6","A7","P1","P2"),
  sig           = c(TRUE, TRUE, TRUE, TRUE, FALSE, FALSE, FALSE, TRUE, FALSE),
  models_passed = c("linear","logistic","linear,logistic","linear,logistic",
                    "","","","linear",""),
  direction     = c("Higher in aGVHD","Lower in aGVHD","Higher in aGVHD",
                    "Opposite directions", NA_character_, NA_character_,
                    NA_character_, "Higher in aGVHD", NA_character_)
) %>% dplyr::arrange(rank, feature)

got <- combined %>% dplyr::arrange(rank, feature) %>%
  dplyr::select(rank, feature, sig, models_passed, direction)
stopifnot(identical(as.data.frame(got), as.data.frame(expected)))
cat("combine_models: PASSED\n\n")

# ---------------------------------------------------------------------------
# 2) persistence_tree_data on combined output
# ---------------------------------------------------------------------------
cat("--- persistence_tree_data on combined output ---\n")
td_comb <- persistence_tree_data(lineage, combined,
                                 ranks = c("Phylum", "ASV"),
                                 direction_col = "direction",
                                 keep = "all")

nodes <- td_comb$graph %>% tidygraph::activate("nodes") %>% tibble::as_tibble()
dir_map <- stats::setNames(nodes$direction, nodes$id)
stopifnot(dir_map[["Phylum::P1"]] == "Higher in aGVHD")
stopifnot(dir_map[["Phylum::P2"]] == "Not significant")
stopifnot(dir_map[["ASV::A1"]]    == "Higher in aGVHD")
stopifnot(dir_map[["ASV::A2"]]    == "Lower in aGVHD")
stopifnot(dir_map[["ASV::A3"]]    == "Higher in aGVHD")
stopifnot(dir_map[["ASV::A4"]]    == "Opposite directions")
stopifnot(dir_map[["ASV::A5"]]    == "Not significant")  # failed fit -> not sig
stopifnot(dir_map[["ASV::A6"]]    == "Not significant")
stopifnot(dir_map[["ASV::A7"]]    == "Not significant")

edges <- td_comb$graph %>% tidygraph::activate("edges") %>% tibble::as_tibble()
node_ids <- nodes$id
edges$from_id <- node_ids[edges$from]
edges$to_id   <- node_ids[edges$to]
persist_lookup <- function(f, t) {
  i <- which(edges$from_id == f & edges$to_id == t)
  if (length(i) != 1) stop("Edge not found: ", f, " -> ", t)
  edges$persistent[i]
}
# P1 (Higher) -> A1 (Higher) and -> A3 (Higher): persistent
stopifnot(isTRUE(persist_lookup("Phylum::P1", "ASV::A1")))
stopifnot(isTRUE(persist_lookup("Phylum::P1", "ASV::A3")))
# P1 (Higher) -> A2 (Lower): not persistent (direction mismatch)
stopifnot(isFALSE(persist_lookup("Phylum::P1", "ASV::A2")))
# P1 (Higher) -> A4 (Opposite): not persistent (Opposite excluded)
stopifnot(isFALSE(persist_lookup("Phylum::P1", "ASV::A4")))
# P2 (Not sig) -> any child: never persistent
stopifnot(all(!edges$persistent[edges$from_id == "Phylum::P2"]))
# root -> P1 (Higher): no persistence (root has no direction)
stopifnot(isFALSE(persist_lookup("root", "Phylum::P1")))
cat("combined-tree directions and edges: PASSED\n\n")

# ---------------------------------------------------------------------------
# 3) Legacy call: unchanged output
# ---------------------------------------------------------------------------
cat("--- legacy persistence_tree_data (unchanged behaviour) ---\n")
legacy_results <- tribble(
  ~rank,    ~feature, ~coef, ~sig,
  "Phylum", "P1",      1.0,  TRUE,
  "Phylum", "P2",     -0.5,  FALSE,
  "ASV",    "A1",      1.5,  TRUE,
  "ASV",    "A2",     -1.5,  TRUE,
  "ASV",    "A3",      0.1,  FALSE
)
td_legacy <- persistence_tree_data(lineage, legacy_results,
                                   ranks = c("Phylum", "ASV"),
                                   keep = "all")
nodes_l <- td_legacy$graph %>% tidygraph::activate("nodes") %>% tibble::as_tibble()
dl <- stats::setNames(nodes_l$direction, nodes_l$id)
stopifnot(dl[["Phylum::P1"]] == "Higher in aGVHD")   # sig & coef > 0
stopifnot(dl[["Phylum::P2"]] == "Not significant")   # !sig
stopifnot(dl[["ASV::A1"]]    == "Higher in aGVHD")
stopifnot(dl[["ASV::A2"]]    == "Lower in aGVHD")
stopifnot(dl[["ASV::A3"]]    == "Not significant")
# Legacy taxa not in results (A4..A7) are "Not tested"
stopifnot(dl[["ASV::A4"]] == "Not tested",
          dl[["ASV::A7"]] == "Not tested")

edges_l <- td_legacy$graph %>% tidygraph::activate("edges") %>% tibble::as_tibble()
edges_l$from_id <- nodes_l$id[edges_l$from]
edges_l$to_id   <- nodes_l$id[edges_l$to]
pl <- function(f, t) edges_l$persistent[edges_l$from_id == f & edges_l$to_id == t]
# P1 (Higher) -> A1 (Higher): persistent  (same as before)
stopifnot(isTRUE(pl("Phylum::P1", "ASV::A1")))
# P1 (Higher) -> A2 (Lower): not persistent (same as before)
stopifnot(isFALSE(pl("Phylum::P1", "ASV::A2")))
cat("legacy call: PASSED\n\n")

# ---------------------------------------------------------------------------
# 4) plot_persistence_tree draws with no significant taxa, keep = "all"
# ---------------------------------------------------------------------------
cat("--- plot with no significant taxa ---\n")
null_results <- legacy_results %>% dplyr::mutate(sig = FALSE)
td_null <- persistence_tree_data(lineage, null_results,
                                 ranks = c("Phylum", "ASV"),
                                 keep = "all")
p_null  <- plot_persistence_tree(td_null, circular = TRUE)
# Build the gtable to force ggplot to resolve layers
null_tmp <- tempfile(fileext = ".png")
ggplot2::ggsave(null_tmp, p_null, width = 4, height = 4, dpi = 90)
stopifnot(file.exists(null_tmp), file.info(null_tmp)$size > 0)
cat("no-sig plot saved to ", null_tmp, "\n", sep = "")
cat("no-sig draw: PASSED\n\n")

cat("ALL CHECKS PASSED\n")
