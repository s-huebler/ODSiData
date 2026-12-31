"""Sampling timeline of the nine ODSiData cohorts relative to transplant.

Step 1 runs harmonize_all() (Merging/Metadata/Harmonization/harmonize_gvhd_metadata.R)
through Rscript to get each sample's day relative to transplant. Step 2 draws one band
per study, one lane per patient, with samples as dots.

Run from anywhere:  python3 "Claude outputs/sampling_timeline.py"
Writes sampling_timeline.png next to this script.
"""
import subprocess
import tempfile
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from matplotlib.lines import Line2D

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent  # ODSiData repo root

R_CODE = r'''
args <- commandArgs(trailingOnly = TRUE); R <- args[1]; out <- args[2]
suppressPackageStartupMessages({library(dplyr)})
suppressPackageStartupMessages(source(file.path(R, "Merging/Metadata/Harmonization/harmonize_gvhd_metadata.R")))
rd <- function(p) readr::read_tsv(file.path(R, p), show_col_types = FALSE, name_repair = "minimal")
hm <- harmonize_all(
  artacho_raw      = rd("Artacho2024/Metadata/artacho_meta_qiime.tsv"),
  damico_raw       = rd("DAmico2019/Metadata/damico_meta_qiime.tsv"),
  fujimoto_raw     = rd("Fujimoto2024/Metadata/fuji_meta_qiime.tsv"),
  ingham_raw       = rd("Ingham2019/Metadata/ingham_meta_qiime.tsv"),
  liu_raw          = rd("Liu2017/Metadata/liu_meta_qiime.tsv"),
  vallet_raw       = rd("Vallet2023/Metadata/vallet_meta_qiime.tsv"),
  jarosch_raw      = rd("Jarosch2023/Metadata/jarosch_meta_qiime.tsv"),
  orberg_raw       = rd("OrbergMO2024/Metadata/orbergMO_meta_qiime.tsv"),
  spindelboeck_raw = rd("Spindelboek2021/Metadata/spindelboek_meta_qiime.tsv"))$metadata
s <- rd("Spindelboek2021/Metadata/spindelboek_meta_qiime.tsv")
s_ub <- s %>% transmute(`sample-id`, ub = suppressWarnings(as.numeric(sub("^<", "", ifelse(grepl("^<", Time), Time, NA)))))
o <- rd("OrbergMO2024/Metadata/orbergMO_meta_qiime.tsv") %>% transmute(`sample-id`, o_day = as.character(Day))
x <- hm %>% mutate(d = as.numeric(sample_day_rel_transplant)) %>%
  select(`sample-id`, study, person, timepoint, sample_source, d) %>%
  left_join(s_ub, by = "sample-id") %>% left_join(o, by = "sample-id") %>%
  mutate(kind = case_when(
    sample_source == "control" ~ "control",
    sample_source == "donor" ~ "donor",
    !is.na(d) ~ "recorded",
    !is.na(ub) ~ "upper_bound",
    study == "Orberg" & o_day %in% "35+" ~ "day35plus",
    timepoint == "pre-conditioning" ~ "preconditioning_noday",
    TRUE ~ "unknown"))
readr::write_tsv(x %>% select(`sample-id`, study, person, timepoint, sample_source, d, ub, kind), out)
'''

# Colors from Functions/study_colors.R
COLORS = {"Artacho": "#E69F00", "DAmico": "#56B4E9", "Fujimoto": "#009E73", "Ingham": "#F0E442",
          "Jarosch": "#0072B2", "Liu": "#D55E00", "Orberg": "#882255", "Spindelboeck": "#999933",
          "Vallet": "#CC79A7"}
EST = {"preconditioning_noday": -14.0, "day35plus": 40.0}   # nominal days for samples with no recorded day
X0, XB, X1 = -40, 130, 620                                   # main panel, axis break, tail panel
H = 0.38                                                      # half-height of a study band


def load_timing():
    with tempfile.TemporaryDirectory() as tmp:
        rfile, out = Path(tmp) / "timing.R", Path(tmp) / "sample_timing.tsv"
        rfile.write_text(R_CODE)
        subprocess.run(["Rscript", str(rfile), str(ROOT), str(out)], check=True)
        return pd.read_csv(out, sep="\t")


def darker(h, f=0.6):
    return tuple(np.array(matplotlib.colors.to_rgb(h)) * f)


def main():
    plt.rcParams.update({"font.size": 9, "xtick.labelsize": 7, "ytick.labelsize": 7,
                         "xtick.direction": "out", "savefig.dpi": 400, "savefig.bbox": "tight"})
    t = load_timing()
    t["x"] = t["d"]
    t.loc[t.kind == "upper_bound", "x"] = t.loc[t.kind == "upper_bound", "ub"]
    for k, v in EST.items():
        t.loc[t.kind == k, "x"] = v
    t["estimated"] = t.kind.isin(["upper_bound", "preconditioning_noday", "day35plus"])
    pts = t[t.kind.isin(["recorded", "upper_bound", "preconditioning_noday", "day35plus"])].copy()
    don = t[t.kind == "donor"]
    studies = list(COLORS)
    nrow = len(studies)

    fig = plt.figure(figsize=(7.2, 7.1))
    gs = fig.add_gridspec(1, 3, width_ratios=[0.55, 5.0, 1.45], wspace=0.04,
                          left=0.17, right=0.985, top=0.80, bottom=0.095)
    axd, axm, axt = fig.add_subplot(gs[0]), fig.add_subplot(gs[1]), fig.add_subplot(gs[2])
    labels = []
    for i, s in enumerate(studies):
        yc = nrow - 1 - i
        p = pts[pts.study == s]
        order = p.groupby("person")["x"].min().sort_values().index.tolist()
        n = len(order)
        lane = {pid: (yc + H - (2 * H * r / (n - 1) if n > 1 else H)) for r, pid in enumerate(order)}
        col, edge = COLORS[s], darker(COLORS[s])
        for ax in (axm, axt):
            for pid, g in p.groupby("person"):
                if len(g) > 1:
                    ax.plot([g.x.min(), g.x.max()], [lane[pid]] * 2, color=col, lw=0.5, alpha=0.45,
                            zorder=1, solid_capstyle="butt")
            rec, est = p[~p.estimated], p[p.estimated]
            ax.scatter(rec.x, rec.person.map(lane), s=7, color=col, edgecolor=edge, linewidth=0.25, zorder=3)
            ax.scatter(est.x, est.person.map(lane), s=8, facecolor="white", edgecolor=edge, linewidth=0.6, zorder=3)
        dd = don[don.study == s]
        if len(dd):
            yy = np.linspace(yc + H, yc - H, len(dd)) if len(dd) > 1 else [yc]
            axd.scatter(np.zeros(len(dd)), yy, marker="D", s=9, color=col, edgecolor=edge, linewidth=0.3, zorder=3)
        for ax in (axd, axm, axt):
            ax.axhline(yc - 0.5, color="0.85", lw=0.5, zorder=0)
        npat = t[(t.study == s) & (t.sample_source == "patient")].person.nunique()
        nsam = (t.study == s).sum()
        labels.append(f"{s}{'*' if s == 'Jarosch' else ''}\n{nsam} samples · {npat} pts")

    # Phases follow the harmonizer's timepoint bins
    axm.axvspan(-7, -1, color="0.90", zorder=0, lw=0)
    axm.axvspan(14, 21, color="0.90", zorder=0, lw=0)
    axm.axvline(0, color="0.25", lw=0.9, zorder=2)
    ytop, grey = nrow - 0.5 + 0.1, "0.30"
    axm.text(-24, ytop, "Pre-\nconditioning", ha="center", va="bottom", fontsize=7, color=grey)
    for x, lab in [(-4.5, "Conditioning"), (0.8, "Transplant"), (7.5, "Pre-engraftment"), (17.5, "Engraftment")]:
        axm.text(x, ytop, lab, ha="center", va="bottom", rotation=90, fontsize=7, color=grey)
    axm.text(75, ytop, "Follow-up", ha="center", va="bottom", fontsize=7, color=grey)
    axt.text((XB + X1) / 2, ytop, "Late\nfollow-up", ha="center", va="bottom", fontsize=7, color=grey)
    axd.text(0, ytop, "Donor", ha="center", va="bottom", fontsize=7, color=grey)

    for ax in (axd, axm, axt):
        ax.set_ylim(-0.5, nrow - 0.5 + 0.02)
        ax.spines[["top", "right"]].set_visible(False)
    axm.set_xlim(X0, XB); axt.set_xlim(XB, X1); axd.set_xlim(-1, 1)
    axm.set_xticks([-30, -7, 0, 14, 21, 35, 60, 100]); axt.set_xticks([200, 400, 600])
    for ax in (axm, axt):
        ax.set_yticks([]); ax.spines["left"].set_visible(False)
    axd.set_xticks([]); axd.spines["bottom"].set_visible(False)
    axd.set_yticks([nrow - 1 - i for i in range(nrow)])
    axd.set_yticklabels(labels, fontsize=8)
    axd.tick_params(axis="y", length=0); axd.spines["left"].set_visible(False)
    bb = axm.get_position(); xb = bb.x1 + 0.0035
    for dx in (-0.004, 0.004):
        fig.add_artist(Line2D([xb + dx - 0.004, xb + dx + 0.004], [bb.y0 - 0.008, bb.y0 + 0.008], color="0.25",
                              lw=0.8, clip_on=False, transform=fig.transFigure))
    fig.supxlabel("Day of sample relative to transplant (day 0)", x=0.6, y=0.03, fontsize=9)
    fig.text(0.02, 0.975, "Sampling windows of the nine cohorts across the transplant course",
             ha="left", va="bottom", fontsize=9)
    handles = [Line2D([], [], marker="o", ls="", ms=3.5, mfc="0.45", mec="0.25", label="Day recorded"),
               Line2D([], [], marker="o", ls="", ms=3.5, mfc="white", mec="0.25", label="Day estimated"),
               Line2D([], [], marker="D", ls="", ms=3.2, mfc="0.45", mec="0.25", label="Donor stool"),
               Line2D([], [], color="0.45", lw=0.8, label="One patient, first to last sample")]
    fig.legend(handles=handles, loc="upper left", bbox_to_anchor=(0.015, 0.968), ncol=4, fontsize=7,
               handletextpad=0.3, columnspacing=1.2, frameon=False)
    fig.savefig(HERE / "sampling_timeline.png")
    plt.close(fig)


if __name__ == "__main__":
    main()
