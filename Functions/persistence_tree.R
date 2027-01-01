# persistence_tree.R
# From Sophie Huebler
# Created 12 Oct 2026; combined-model support added 2026-12-31
# -----------------------------------------------------------------------------
# Draw differential abundance results from several taxonomic ranks on one
# taxonomy tree (root -> phylum -> ... -> genus -> species -> ASV), so that an
# effect that persists up a lineage shows as a run of highlighted nodes joined
# by highlighted edges.
#
#   td <- persistence_tree_data(lineage, results_all,
#                               ranks = c("Phylum", "Class", "Order", "Family",
#                                         "Genus", "Species", "ASV"))
#   plot_persistence_tree(td)
#
# Inputs are deliberately generic so the same tool works for any DA method:
#   lineage  one row per leaf; a column per rank holding the taxon label of that
#            leaf at that rank (lineage_labels() from agglomerate_rank.R, plus a
#            leaf column, by default "ASV" = the feature ID).
#   results  long table, one row per tested taxon: rank, feature (label),
#            effect, and a logical significance column. OR, when combining
#            MaAsLin3's abundance and prevalence streams, the output of
#            combine_models(): one row per taxon with a `direction` column.
#
# Edges are marked "persistent" when parent and child are both significant
# AND their directions agree. Unassigned placeholder groups ("X (unassigned
# Genus)") are skipped by default, so an ASV with no genus call hangs
# straight off its family; their results are still in `results`, just not
# drawn.
#
# outcome_label controls the "Higher in ..." / "Lower in ..." legend text
# (default "aGVHD"). Pass it to persistence_tree_data() for any non-aGVHD
# outcome; plot_persistence_tree() inherits it from the returned td unless
# overridden.
#
# Combining MaAsLin3's two models:
#   combined <- combine_models(results, 0.05, "p")   # or "q" for q_outcome_combined
#   td <- persistence_tree_data(lineage, combined, ranks, direction_col = "direction",
#                               keep = "all")
# A taxon marked "Opposite directions" (abundance and prevalence significant
# with opposite signs) never forms a persistent edge and gets its own color.
#
# check_monophyly() tests whether each taxon is a clade of the phylogeny, which
# is what makes collapsing to a rank equivalent to collapsing a clade.
#
# Uses ggraph/tidygraph rather than ggtree so the phyloseq/tidytree "phylo"
# class clash is not triggered.
# -----------------------------------------------------------------------------

library(dplyr)
library(tidyr)
library(ggplot2)
library(tidygraph)
library(ggraph)
library(tibble)

.is_unassigned <- function(x) grepl(" \\(unassigned [A-Za-z]+\\)$|^Unassigned ", x)

# -----------------------------------------------------------------------------
# combine_models: fold abundance + prevalence into one taxon-level verdict
# -----------------------------------------------------------------------------
#
#   results  long table with rank, feature, model, coef, pval, q_outcome_combined, error
#            (fit_maaslin() output)
#   cutoff   numeric threshold
#   which    "p" uses `pval`; "q" uses `q_outcome_combined`
#   outcome_label used in the "Higher in ..." / "Lower in ..." labels
#
# A fit with a non-NA `error` is treated as not significant regardless of its
# p / q. Returns one row per (rank, feature): rank, feature, sig (logical),
# direction (character, NA when not sig), models_passed (comma-separated list
# of model names that passed).
combine_models <- function(results,
                           cutoff,
                           which         = c("p", "q"),
                           outcome_label = "aGVHD") {
  which <- match.arg(which)
  p_col <- if (which == "p") "pval" else "q_outcome_combined"
  if (!p_col %in% names(results)) {
    stop("results is missing column '", p_col,
         "' required for which = '", which, "'", call. = FALSE)
  }
  needed <- c("rank", "feature", "model", "coef", "error", p_col)
  missing <- setdiff(needed, names(results))
  if (length(missing)) {
    stop("results is missing column(s): ", paste(missing, collapse = ", "),
         call. = FALSE)
  }

  higher_lab   <- paste0("Higher in ", outcome_label)
  lower_lab    <- paste0("Lower in ", outcome_label)
  opposite_lab <- "Opposite directions"

  r <- dplyr::mutate(results,
                     .p_val   = .data[[p_col]],
                     sig_this = !is.na(.data$.p_val) &
                                .data$.p_val < cutoff &
                                is.na(.data$error))

  dplyr::group_by(r, .data$rank, .data$feature) %>%
    dplyr::summarise(
      sig           = any(.data$sig_this, na.rm = TRUE),
      models_passed = paste(sort(as.character(.data$model[.data$sig_this])),
                            collapse = ","),
      .pos          = sum(.data$coef[.data$sig_this] > 0, na.rm = TRUE),
      .neg          = sum(.data$coef[.data$sig_this] < 0, na.rm = TRUE),
      .groups       = "drop"
    ) %>%
    dplyr::mutate(direction = dplyr::case_when(
      !.data$sig                              ~ NA_character_,
      .data$.pos  > 0 & .data$.neg == 0       ~ higher_lab,
      .data$.neg  > 0 & .data$.pos == 0       ~ lower_lab,
      .data$.pos  > 0 & .data$.neg  > 0       ~ opposite_lab,
      TRUE                                    ~ NA_character_
    )) %>%
    dplyr::select(-".pos", -".neg")
}

# -----------------------------------------------------------------------------
# persistence_tree_data
# -----------------------------------------------------------------------------
#
#   direction_col  NULL (default, legacy) means compute direction from effect
#                  sign ("Higher in ..." / "Lower in ..."). Pass a column name
#                  to use combine_models()' pre-computed direction instead;
#                  effect_col is then ignored.
#   outcome_label  used when direction is computed from effect sign. Also
#                  travels to plot_persistence_tree() via the returned td so
#                  the legend uses the same label without re-passing it.
persistence_tree_data <- function(lineage, results,
                                  ranks,
                                  leaf_col          = "ASV",
                                  leaf_from         = "feature",
                                  effect_col        = "coef",
                                  sig_col           = "sig",
                                  direction_col     = NULL,
                                  outcome_label     = "aGVHD",
                                  skip_unassigned   = TRUE,
                                  keep              = c("sig_lineages", "all")) {
  keep <- match.arg(keep)
  lineage <- as.data.frame(lineage)
  if (!leaf_col %in% names(lineage)) lineage[[leaf_col]] <- lineage[[leaf_from]]
  stopifnot(all(ranks %in% names(lineage)), tail(ranks, 1) == leaf_col)

  higher_lab   <- paste0("Higher in ", outcome_label)
  lower_lab    <- paste0("Lower in ", outcome_label)
  opposite_lab <- "Opposite directions"

  if (is.null(direction_col)) {
    res <- results %>%
      dplyr::transmute(
        rank      = as.character(.data$rank),
        label     = as.character(.data$feature),
        sig       = dplyr::coalesce(as.logical(.data[[sig_col]]), FALSE),
        effect    = .data[[effect_col]],
        direction = dplyr::case_when(
          .data$sig & .data$effect > 0 ~ higher_lab,
          .data$sig & .data$effect < 0 ~ lower_lab,
          is.na(.data$effect)          ~ "Not tested",
          TRUE                         ~ "Not significant"
        )
      )
  } else {
    res <- results %>%
      dplyr::transmute(
        rank      = as.character(.data$rank),
        label     = as.character(.data$feature),
        sig       = dplyr::coalesce(as.logical(.data[[sig_col]]), FALSE),
        direction = as.character(.data[[direction_col]])
      )
    # A row that is not significant and has no direction is "Not significant";
    # a row that was never tested (not in results at all) becomes "Not tested"
    # after the join below.
    res$direction <- ifelse(is.na(res$direction) & !res$sig,
                            "Not significant", res$direction)
  }

  long <- lineage %>%
    dplyr::select(dplyr::all_of(ranks)) %>%
    dplyr::mutate(.leaf = .data[[leaf_col]]) %>%
    tidyr::pivot_longer(dplyr::all_of(ranks),
                        names_to = "rank", values_to = "label") %>%
    dplyr::mutate(rank_idx = match(rank, ranks)) %>%
    dplyr::filter(!is.na(.data$label))
  if (skip_unassigned) long <- dplyr::filter(long, !.is_unassigned(.data$label))

  long <- long %>%
    dplyr::left_join(res, by = c("rank", "label")) %>%
    dplyr::mutate(
      sig       = dplyr::coalesce(.data$sig, FALSE),
      direction = dplyr::coalesce(.data$direction, "Not tested"),
      id        = paste(.data$rank, .data$label, sep = "::")
    )

  if (keep == "sig_lineages") {
    keep_leaves <- long %>%
      dplyr::group_by(.data$.leaf) %>%
      dplyr::summarise(any_sig = any(.data$sig)) %>%
      dplyr::filter(.data$any_sig) %>%
      dplyr::pull(.data$.leaf)
    if (!length(keep_leaves)) {
      stop("No significant taxa on any lineage; use keep = 'all'",
           call. = FALSE)
    }
    long <- dplyr::filter(long, .data$.leaf %in% keep_leaves)
  }

  edges <- long %>%
    dplyr::arrange(.data$.leaf, .data$rank_idx) %>%
    dplyr::group_by(.data$.leaf) %>%
    dplyr::mutate(from = dplyr::lag(.data$id, default = "root")) %>%
    dplyr::ungroup() %>%
    dplyr::distinct(.data$from, to = .data$id)

  nodes <- long %>%
    dplyr::distinct(id, rank, rank_idx, label, direction, sig) %>%
    dplyr::bind_rows(tibble::tibble(id        = "root",
                                    rank      = "root",
                                    rank_idx  = 0L,
                                    label     = "root",
                                    direction = "Not tested",
                                    sig       = FALSE)) %>%
    dplyr::mutate(height = length(ranks) - .data$rank_idx)

  if (anyDuplicated(nodes$id)) {
    stop("A taxon label maps to two lineages: ",
         paste(unique(nodes$id[duplicated(nodes$id)]), collapse = ", "),
         call. = FALSE)
  }

  # Persistent edge: both ends significant AND same direction AND that
  # direction is Higher/Lower (so "Opposite directions" or any mismatch never
  # propagates). Works for both the legacy path (direction from effect sign)
  # and the combined-model path.
  up_down <- c(higher_lab, lower_lab)
  edges <- edges %>%
    dplyr::left_join(dplyr::select(nodes, from = id,
                                   f_sig = sig, f_dir = direction),
                     by = "from") %>%
    dplyr::left_join(dplyr::select(nodes, to = id,
                                   t_sig = sig, t_dir = direction),
                     by = "to") %>%
    dplyr::mutate(persistent = .data$f_sig & .data$t_sig &
                               .data$f_dir == .data$t_dir &
                               .data$f_dir %in% up_down,
                  persistent = dplyr::coalesce(.data$persistent, FALSE)) %>%
    dplyr::select("from", "to", "persistent")

  list(graph         = tbl_graph(nodes = nodes, edges = edges, node_key = "id"),
       ranks         = ranks,
       leaf_col      = leaf_col,
       outcome_label = outcome_label)
}

# -----------------------------------------------------------------------------
# plot_persistence_tree
# -----------------------------------------------------------------------------
#
#   outcome_label  defaults to the label stored on td. Pass explicitly to
#                  override the "Higher in ..." / "Lower in ..." legend text.
#   colors         named vector keyed by direction label. The default includes
#                  the Higher/Lower pair (red/blue), "Opposite directions"
#                  (purple), and the two grey "no result" states.
plot_persistence_tree <- function(td,
                                  circular      = FALSE,
                                  label_ranks   = setdiff(td$ranks, td$leaf_col),
                                  label_size    = 3,
                                  outcome_label = NULL,
                                  colors        = NULL) {
  if (is.null(outcome_label)) {
    outcome_label <- if (!is.null(td$outcome_label)) td$outcome_label else "aGVHD"
  }
  if (is.null(colors)) {
    colors <- stats::setNames(
      c("#b2182b", "#21ac66", "#762A83", "grey70", "grey90"),
      c(paste0("Higher in ", outcome_label),
        paste0("Lower in ",  outcome_label),
        "Opposite directions",
        "Not significant",
        "Not tested")
    )
  }
  ranks <- td$ranks

  lay <- create_layout(td$graph, layout = "dendrogram", circular = circular,
                       height = height)
  if (!circular) {
    leaf_pos <- lay$x
    lay$x <- lay$rank_idx
    lay$y <- -leaf_pos
  }

  p <- ggraph(lay) +
    geom_edge_elbow(aes(edge_colour = persistent, edge_width = persistent),
                    flipped = !circular, show.legend = FALSE) +
    scale_edge_colour_manual(values = c(`FALSE` = "grey80", `TRUE` = "grey20")) +
    scale_edge_width_manual(values = c(`FALSE` = 0.3, `TRUE` = 1.1)) +
    geom_node_point(aes(filter = rank != "root", fill = direction,
                        size = sig), shape = 21, stroke = 0.3) +
    scale_fill_manual(values = colors, name = NULL, drop = FALSE) +
    scale_size_manual(values = c(`FALSE` = 1.2, `TRUE` = 3.5), guide = "none") +
    geom_node_text(aes(filter = sig & rank %in% label_ranks, label = label),
                   repel = TRUE, size = label_size, max.overlaps = Inf,
                   min.segment.length = 0, segment.colour = "grey60")

  if (!circular) {
    p <- p +
      scale_x_continuous(breaks = seq_along(ranks), labels = ranks,
                         expand = expansion(mult = 0.05)) +
      theme_minimal() +
      theme(panel.grid = element_blank(), axis.title = element_blank(),
            axis.text.y = element_blank(), legend.position = "bottom")
  } else {
    p <- p + coord_fixed() + theme_void() + theme(legend.position = "bottom")
  }
  p
}

# Is each taxon a clade of the phylogeny? Returns one row per rank x taxon.
# Single-leaf taxa are trivially monophyletic and reported as such.
check_monophyly <- function(tree, lineage, ranks, leaf_col = "feature") {
  if (!ape::is.rooted(tree)) warning("Tree is unrooted; monophyly is not well defined")
  lineage <- as.data.frame(lineage)
  lineage <- lineage[lineage[[leaf_col]] %in% tree$tip.label, , drop = FALSE]
  dplyr::bind_rows(lapply(ranks, function(r) {
    grp <- split(lineage[[leaf_col]], lineage[[r]])
    tibble::tibble(rank         = r,
                   label        = names(grp),
                   n_leaves     = lengths(grp),
                   unassigned   = .is_unassigned(names(grp)),
                   monophyletic = vapply(grp, function(tips)
                     length(tips) == 1 || ape::is.monophyletic(tree, tips), logical(1)))
  }))
}
