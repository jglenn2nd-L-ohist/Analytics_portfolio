#============================================================
#Project: 10_NHTSA_early_warning
#File name: q4d_bootstrap.py
# Input: data/processed/q4d_episodes.csv (from sql/q4d_holdout_eval.sql)
# Output: data/processed/q4d_reliability.csv
# Business question: How certain is the holdout lift, and which tier
#                    does each family and the overall signal fall in?
#Purpose: Cluster bootstrap of lift and precision (spec 8 and the
#         2026-12-21 amendment), then apply the section 8 tests.
#Author: J.Glenn (queries run with Claude, 2026-12-21)
#============================================================
import numpy as np
import pandas as pd

DRAWS = 2000
SEED = 20261221


def evaluate(name, eps):
    """One row of the reliability table for a set of scored episodes."""
    clusters = (eps.groupby(["make", "model", "family"], sort=True)
                   .agg(n=("hit", "size"), hits=("hit", "sum"), expected=("base_rate", "sum")))
    k = len(clusters)
    idx = np.random.default_rng(SEED).integers(0, k, size=(DRAWS, k))
    n = clusters["n"].to_numpy()[idx].sum(axis=1)
    hits = clusters["hits"].to_numpy()[idx].sum(axis=1)
    expected = clusters["expected"].to_numpy()[idx].sum(axis=1)

    lift_draws = np.divide(hits, expected, out=np.full(DRAWS, np.nan), where=expected > 0)
    has_lift = np.isfinite(lift_draws).any()
    lift_lo, lift_hi = np.nanpercentile(lift_draws, [2.5, 97.5]) if has_lift else (np.nan, np.nan)
    prec_lo, prec_hi = np.percentile(hits / n, [2.5, 97.5])

    episodes = len(eps)
    precision = eps["hit"].mean()
    total_expected = eps["base_rate"].sum()
    lift = eps["hit"].sum() / total_expected if total_expected > 0 else np.nan
    lead = eps.loc[eps["hit"] == 1, "lead_days"]
    lead_q1, lead_median, lead_q3 = lead.quantile([0.25, 0.5, 0.75]) if len(lead) else (np.nan,) * 3

    passes = [lift >= 2.0, lift_lo > 1.0, precision >= 0.30, lead_median >= 90, lead_q1 >= 30]
    if episodes < 30:
        tier = "Not testable"
    elif all(passes):
        tier = "Actionable"
    elif lift_lo > 1.0:
        tier = "Informative but not actionable"
    else:
        tier = "Not reliable"

    return {"family": name, "episodes": episodes, "clusters": k,
            "precision": round(precision, 3), "prec_lo": round(prec_lo, 3), "prec_hi": round(prec_hi, 3),
            "lift": round(lift, 2), "lift_lo": round(lift_lo, 2), "lift_hi": round(lift_hi, 2),
            "lead_q1": lead_q1, "lead_median": lead_median, "lead_q3": lead_q3, "tier": tier}


def main():
    eps = pd.read_csv("data/processed/q4d_episodes.csv", keep_default_na=False, na_values=[""])
    rows = [evaluate("ALL FAMILIES", eps)]
    families = sorted(eps.groupby("family"), key=lambda g: -len(g[1]))
    rows += [evaluate(family, group) for family, group in families]
    table = pd.DataFrame(rows)
    table.to_csv("data/processed/q4d_reliability.csv", index=False)
    print(table.to_string(index=False))


if __name__ == "__main__":
    main()
