"""Log-additive DEBIAS-M batch correction for the merged GVHD cohorts.

The log counterpart of run_debiasm.py. Both read the same RAW counts from
debiasm-counts.csv and debiasm-meta.csv and write debiasm-corrected.csv; this
one CLR-transforms the counts itself (pseudocount 1, natural log), then fits
DebiasMClassifierLogAdd. Do not pass it counts that are already CLR values.

Usage:
    python run_logdebiasm.py DIR [--seed N]

Normally called by debiasm_correct(ps, log = TRUE) in Functions/debiasm.R. To
run it by hand (or on CHPC), write the inputs with
export_for_debiasm(ps, dir = DIR), run

    conda activate debiasm
    python Functions/run_logdebiasm.py DIR

and read the result back with import_debiasm(ps, dir = DIR).

OUTPUT SCALE: the corrected values are NOT relative abundances. transform()
adds each study's fitted shift to the CLR values, then divides each sample by
the sum of its ABSOLUTE values. The result has negative entries, rows whose
absolute values (not values) sum to 1, and zeros in the raw counts no longer
stand out as zeros. Use Euclidean distance on it, never Bray-Curtis or UniFrac.

See run_debiasm.py for why the seed is set here, and import_debiasm() for how
debiasm-run.txt guards against stale results.
"""

import argparse
import hashlib
import os
import sys
from datetime import datetime

import numpy as np
import pandas as pd
from debiasm import DebiasMClassifierLogAdd
from pytorch_lightning import seed_everything

# --- Working directory -------------------------------------------------------
parser = argparse.ArgumentParser(description="Log-additive DEBIAS-M batch correction")
parser.add_argument("dir", help="folder holding debiasm-counts.csv and debiasm-meta.csv")
parser.add_argument("--seed", type=int, default=1234)
args = parser.parse_args()
DIR = os.path.expanduser(args.dir)

counts_path = os.path.join(DIR, "debiasm-counts.csv")
meta_path = os.path.join(DIR, "debiasm-meta.csv")
corrected_path = os.path.join(DIR, "debiasm-corrected.csv")
run_manifest_path = os.path.join(DIR, "debiasm-run.txt")

for p in (counts_path, meta_path):
    if not os.path.exists(p):
        sys.exit(f"Missing input: {p}\nRun export_for_debiasm() in R first.")


def md5(path):
    h = hashlib.md5()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


# Hash the inputs BEFORE doing any work, so the manifest records exactly what
# was read even if something rewrites the CSVs while the fit is running.
counts_md5 = md5(counts_path)
meta_md5 = md5(meta_path)

counts = pd.read_csv(counts_path, index_col=0)

# Negative values mean the file already holds CLR or other log-scale data, and a
# second log transform would be silently wrong.
if (counts.values < 0).any():
    sys.exit(f"{counts_path} has negative values; this script expects raw counts.")

# CLR per sample: log(count + 1), centred on that sample's mean over taxa
log_counts = np.log(counts.values + 1.0)
clr = log_counts - log_counts.mean(axis=1, keepdims=True)

meta = pd.read_csv(meta_path)
meta = meta.set_index("sampleid").loc[counts.index]

# Map study labels to integer batch codes starting at 0
studies = meta["study"].unique()
study_to_int = {s: i for i, s in enumerate(sorted(studies))}
batch_codes = meta["study"].map(study_to_int).values.reshape(-1, 1)

# DEBIAS-M requires batch column first, then the CLR values
X_with_batch = np.hstack([batch_codes, clr])

# Encode the outcome as 0/1; training rows are samples with a non-missing value
outcome_raw = meta["outcome"]
train_mask = outcome_raw.notna()
y_train = outcome_raw[train_mask].astype(int).values
X_train = X_with_batch[train_mask.values]

# Fit on training subset; pass all samples as x_val so every study's
# batch shift is estimated
seed_everything(args.seed)
clf = DebiasMClassifierLogAdd(x_val=X_with_batch)
clf.fit(X_train, y_train)

# transform returns shifted CLR values, scaled so each row's absolute values sum
# to 1, with the batch column removed (see OUTPUT SCALE above)
corrected = clf.transform(X_with_batch)

assert corrected.shape[1] == counts.shape[1], (
    f"Expected {counts.shape[1]} taxa columns, got {corrected.shape[1]}"
)

corrected_df = pd.DataFrame(
    corrected,
    index=counts.index,
    columns=counts.columns,
)

corrected_df.index.name = "sampleid"
corrected_df.to_csv(corrected_path)

# --- Run manifest ------------------------------------------------------------
# Written last, so it only exists if the whole run succeeded. A crashed run
# leaves the previous manifest in place, which the R side then reports as stale
# rather than importing a half-written table.
with open(run_manifest_path, "w") as fh:
    fh.write("method=log\n")
    fh.write(f"counts_md5={counts_md5}\n")
    fh.write(f"meta_md5={meta_md5}\n")
    fh.write(f"n_samples={corrected_df.shape[0]}\n")
    fh.write(f"n_taxa={corrected_df.shape[1]}\n")
    fh.write(f"n_train={int(train_mask.sum())}\n")
    fh.write(f"seed={args.seed}\n")
    fh.write(f"studies={'|'.join(sorted(str(s) for s in studies))}\n")
    fh.write(f"run_at={datetime.now().astimezone().strftime('%Y-%m-%dT%H:%M:%S%z')}\n")

print("Corrected table shape:", corrected_df.shape)
print("Row sum of absolute values, min:", corrected_df.abs().sum(axis=1).min())
print("Row sum of absolute values, max:", corrected_df.abs().sum(axis=1).max())
print("Wrote:", corrected_path)
print("Wrote:", run_manifest_path)
