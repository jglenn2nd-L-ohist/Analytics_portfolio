#============================================================
#Project: 10_NHTSA_early_warning
#File name: q5_reliability_table.py
# Input: data/processed/q4d_reliability.csv (from python/q4d_bootstrap.py)
# Output: data/processed/q5_reliability_table.csv
# Business question: How reliable is an alert, overall and for each
#                    component family?
#Purpose: Format the holdout reliability results for the dashboard
#         table. Families below 30 episodes (Not testable) are left out.
#Author: J.Glenn (queries run with Claude, 2026-12-25)
#============================================================
import pandas as pd


def main():
    rel = pd.read_csv("data/processed/q4d_reliability.csv")
    rel = rel[rel["tier"] != "Not testable"]

    table = pd.DataFrame({
        "Component family": rel["family"],
        "Alerts": rel["episodes"].map("{:,}".format),
        "Precision": rel["precision"].map("{:.1%}".format),
        "Lift (95% interval)": [f"{r.lift:.2f} ({r.lift_lo:.2f} to {r.lift_hi:.2f})"
                                for r in rel.itertuples()],
        "Median lead days": ["no hits" if pd.isna(d) else f"{d:.0f}" for d in rel["lead_median"]],
        "Verdict": rel["tier"],
    })
    table.to_csv("data/processed/q5_reliability_table.csv", index=False)
    print(table.to_string(index=False))


if __name__ == "__main__":
    main()
