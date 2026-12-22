#============================================================
#Project: 10_NHTSA_early_warning
#File name: q4e_sensitivity.py
# Input: data/processed/q4e_episodes.csv (from sql/q4e_sensitivity.sql)
# Output: data/processed/q4e_sensitivity.csv
# Business question: Does any pre-registered alternative change the
#                    holdout conclusion?
#Purpose: Bootstrap each sensitivity variant the same way as the primary
#         (reuses evaluate() from q4d_bootstrap.py) and print one row per
#         variant. The tier shown is for comparison only.
#Author: J.Glenn (queries run with Claude, 2026-12-22)
#============================================================
import sys

import pandas as pd

sys.dont_write_bytecode = True  # keeps __pycache__ out of the repo
from q4d_bootstrap import evaluate

ORDER = ["primary", "odate", "odi_only", "base_6", "base_24", "floor_3", "floor_8",
         "horizon_6", "horizon_24", "gap_1", "gap_3", "make_family"]


def main():
    eps = pd.read_csv("data/processed/q4e_episodes.csv", keep_default_na=False, na_values=[""])
    rows = [evaluate(name, eps[eps["variant"] == name]) for name in ORDER]
    table = pd.DataFrame(rows).rename(columns={"family": "variant"})
    table.to_csv("data/processed/q4e_sensitivity.csv", index=False)
    print(table.to_string(index=False))


if __name__ == "__main__":
    main()
