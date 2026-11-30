# 10 - NHTSA Complaint Surge Early-Warning Test

## Business Context

Supplier-quality and category managers see a steady stream of consumer complaints. Most never turn into recalls. A few do, and catching those early protects parts supply and warranty reserves. The hard part is telling the two apart.

This project tests whether a spike in consumer complaints on a vehicle component is a reliable early warning of an NHTSA recall, and how much lead time it gives. The question is framed as a manager's decision: when a complaint alert fires, act or wait?

The result is a signal-reliability test, not an average lag: precision lift over the base rate, sensitivity, and lead time as median and IQR. A weak signal is reported as a weak signal.

---

## Analyst Questions

Numbered by dependency order: Q1-Q3 establish that the data supports a valid test (load, crosswalk, event dates). Q4-Q6 are the substantive questions that test makes possible.

| # | Question | Status |
|---|----------|--------|
| Q1 | Do the loaded raw tables reconcile to the source files (row counts, field counts, date ranges)? | Complete |
| Q2 | Can complaint components be mapped to recall components at a defensible level (the crosswalk)? | Complete |
| Q3 | Are the event dates and the leakage rule defined so that no complaint filed after a recall is counted? | Not started |
| Q4 | Which make-model-component clusters show a spike under the pre-registered rule? | Not started |
| Q5 | How often does a spike precede a recall within 6, 12, and 24 months (precision, lift over base rate), and what share of recalls had a prior spike (sensitivity)? | Not started |
| Q6 | For true positives, what is the lead-time distribution (median, IQR) by subsystem? | Not started |

Rules are set in [`docs/rules_spec.md`](docs/rules_spec.md) before any spike or recall result is run. Section 1 (stakeholder and question) is recorded. The remaining sections will be filled and committed before any results are run.

---

## Findings So Far

### Q1: Load and reconcile (complete)

Both raw tables load into DuckDB and reconcile to the source files on row counts, field counts, and date ranges. Details are in [`data/README.md`](data/README.md). Query: [`sql/q1_loaded_raw_tables.sql`](sql/q1_loaded_raw_tables.sql).

### Q2: Component crosswalk (complete)

Query: [`sql/q2_component_crosswalk.sql`](sql/q2_component_crosswalk.sql).

- **Matching component labels by name is unsafe.** Complaints adopted new-style labels between September 2011 and mid 2012 (for example SERVICE BRAKES from 2011-09-19, FUEL/PROPULSION SYSTEM from 2012-05-11). Recalls kept the old labels: ENGINE has 140 recall campaigns against 641 for ENGINE AND ENGINE COOLING. A same-name join would miss roughly 80% of engine recalls.
- **The crosswalk maps top-level labels from both tables into 39 families.** 31 families appear on both sides, 8 appear only in complaints, and none appear only in recalls.
- **Exclusions.** The 8 complaint-only families (child-seat form labels, FIRERELATED, ROLLOVER) hold 2,138 complaints, about 0.14% of the analysis window. An EXCLUDED family (unknown or other labels, 107,033 complaints, about 7.1% of the window) is removed on both sides. 26 complaints with no component label drop out of the join. Family counts reconcile to the window total: 1,510,983 = 1,511,009 less those 26.
- **Rows are not events.** Recalls carry several rows per campaign (COMMUNICATION has 17,235 rows but 11 campaigns), so recall events are counted as distinct campaigns. Each campaign has exactly one recall type code.
- **Complaint rows are complaints.** Complaint IDs are unique across the window, and no complaint lists more than one component (9 rows contain a semicolon, all one component name).
- **Product type.** 25 of the 30 matched families are at least 97% vehicle complaints. Five are mixed (TIRES, EQUIPMENT, CHILD SEAT, TRAILER HITCHES, EQUIPMENT ADAPTIVE/MOBILITY). On the recall side, the vehicle share of campaigns is close to the complaint side for CHILD SEAT, TRAILER HITCHES, and EQUIPMENT ADAPTIVE/MOBILITY, somewhat apart for TIRES (50% of complaints, 62% of campaigns), and furthest apart for EQUIPMENT (56% of complaints, 84% of campaigns).
- **Complaint volume moves on its own.** Complaints per year fell from 83,369 (2010) to 57,915 (2012) and rose to 113,922 (2014). A spike rule has to allow for overall volume swings.

### Scope decisions carried into the spec

Working decisions from Q2. They will be committed to `rules_spec.md` before any results are run.

- Analysis window: complaints received 2010-01-01 to 2026-10-28.
- Components are matched through the family crosswalk, not by label name.
- Vehicle scope on both sides: complaint product type V and recall type V. Tire, equipment, and child-restraint products are out of scope.
- The EXCLUDED family and complaints with no component label are dropped. Families with no recall counterpart are dropped.
- Recall events are counted as distinct campaigns.

### Open questions

- Old-style ENGINE AND ENGINE COOLING complaint labels reappear in 2022 to 2025. Their cause is not yet known.
- NHTSA's 2021 system update may have retroactively relabeled components. Untested.
- Make-name spellings across the two tables.
- How sparse the make x model x family x month cells are, which sets the grain.
- Event dates and the leakage rule (Q3).

---

## Data

NHTSA Office of Defects Investigation bulk flat files, downloaded 2026-10-30. Provenance, row counts, field counts, date ranges, and known data caveats: [`data/README.md`](data/README.md). Field layouts: [`docs/data_dictionary/`](docs/data_dictionary/).

| Table | Source file | Rows | Role |
|---|---|---|---|
| complaints | FLAT_CMPL.txt | 2,261,650 | Core |
| recalls | FLAT_RCL_POST_2010.txt | 247,021 | Core (one row per campaign, vehicle, and component) |

The analysis window is 2010 to October 2026, set by the start of the recalls file. Raw files are not in the repository (the complaints file is 1.6 GB, over GitHub's 100 MB limit). `data/raw/` is gitignored.

---

## Deliverables

| Deliverable | Description |
|---|---|
| One-page brief | Signal-reliability table by subsystem (precision lift, sensitivity, median and IQR lead time) with a plain-language recommendation for a supplier-quality or category manager. |
| Early-warning dashboard | Tableau Public view of complaint curves with the recall date marked, filtered by make and subsystem. Built from aggregated monthly counts. |

---

## Out of Scope

- Warranty cost savings. The public data has no cost information.
- Supplier-level fault attribution. NHTSA files identify the vehicle manufacturer, not the part supplier.
- Inventory replenishment orders. The public data has no safety stock or minimum order information.
- NHTSA investigations (`FLAT_INV.txt`). Downloaded, not used in this version.

---

## Project Structure

```
10_nhtsa_early_warning/
  data/raw/          NHTSA flat files, untouched (gitignored)
  data/processed/    derived tables and exports
  docs/              rules_spec.md
  docs/data_dictionary/   NHTSA field layouts (CMPL.txt, RCL.txt)
  sql/               question-mapped queries (q1_, q2_, ...)
  python/            reserved, not used so far
  images/            charts
  deliverables/      one-page brief, dashboard export, case study
```

---

## How to Run

The database is DuckDB and is not in the repository. Start DuckDB from the project root so relative paths resolve, then read the query files in order:

```
duckdb data/10_nhtsa.duckdb
.read sql/q1_loaded_raw_tables.sql
.read sql/q2_component_crosswalk.sql
```

Q1 loads the raw files from `data/raw/`. Q2 builds the `label_crosswalk` and `unmatched_families` tables.

---

## Status

In progress. Q1 and Q2 are complete as of 2026-11-29. Next: make-name standardization, a sparsity profile to set the grain, then fill and commit `rules_spec.md` before any results are run, then Q3.