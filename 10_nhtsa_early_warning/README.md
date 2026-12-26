# 10 - NHTSA Complaint Surge Early-Warning Test

## Business Context

Supplier-quality and category managers see a steady stream of consumer complaints. Most never turn into recalls. A few do, and catching those early protects parts supply and warranty reserves. The hard part is telling the two apart.

This project tests whether a spike in consumer complaints on a vehicle component is a reliable early warning of an NHTSA recall, and how much lead time it gives. The question is framed as a manager's decision: when a complaint alert fires, act or wait?

The result is a signal-reliability test, not an average lag: precision lift over the base rate, sensitivity, and lead time as median and IQR. A weak signal is reported as a weak signal.

---

## Result

**Informative but not actionable.** On 2019 to 2026 data that was not used for tuning, a complaint spike raised the odds of a recall within 12 months to 1.81 times the family base rate, but only 22 in 100 alerts were followed by one. Use an alert as a reason to watch, not to stock up.

---

## Analyst Questions

Numbered by dependency order: Q1-Q3 establish that the data supports a valid test (load, crosswalk, event dates). Q4-Q6 are the substantive questions that test makes possible.

| # | Question | Status |
|---|----------|--------|
| Q1 | Do the loaded raw tables reconcile to the source files (row counts, field counts, date ranges)? | Complete |
| Q2 | Can complaint components be mapped to recall components at a defensible level (the crosswalk)? | Complete |
| Q3 | Are the event dates and the leakage rule defined so that a spike only counts recalls filed after it? | Complete |
| Q4 | Which make-model-component clusters show a spike under the pre-registered rule? | Complete |
| Q5 | How often does a spike precede a recall within 6, 12, and 24 months (precision, lift over base rate), and what share of recalls had a prior spike (sensitivity)? | Complete |
| Q6 | For true positives, what is the lead-time distribution (median, IQR) by subsystem? | Complete |

Rules were set in [`docs/rules_spec.md`](docs/rules_spec.md) and committed before the results they govern. Later definitions and results are in its dated Amendments section.

---

## Findings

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

### Q2b: Make names (complete)

Query: [`sql/q2b_make_names_windowed.sql`](sql/q2b_make_names_windowed.sql). Details: [`docs/q2b_make_names_findings.md`](docs/q2b_make_names_findings.md). Vehicle scope, complaints in the analysis window.

- **The two tables spell the major makes the same way.** FORD, CHEVROLET, TOYOTA and the other large makes match exactly across complaints and recalls.
- **Makes that appear on one side only are small or irrelevant.** 320 complaint-only names hold 5,099 complaints (0.34%), led by UNKNOWN (3,487). 547 recall-only names hold 1,706 of 16,074 make-campaign pairs (10.6%), mostly bus, fire apparatus, ambulance and body builders. They have no complaint stream, so they cannot produce a spike. Campaigns summed by make double count: 16,074 pairs against 13,731 distinct vehicle campaigns.
- **The real problem is inside each table: Mercedes-Benz has four spellings.** MERCEDES-BENZ (18,696 complaints, 514 campaigns), MERCEDES BENZ (9,431, 34), MERCEDES-BENz (10, 2) and MERCEDES (7, none). Left unmerged, MERCEDES BENZ looks like heavy complaints with almost no recalls, which is the exact pattern this project tests for.
- **Rule.** UPPER(TRIM()) plus one Mercedes mapping. Prefix matching is unsafe (BLUECAR is not BLUE BIRD, FORETRAVEL is not FOREST RIVER). Thomas Built spellings, MERCEDES-MAYBACH and MERCEDES ROYALE are not merged because they are immaterial. UNKNOWN makes are excluded.

### Q2c: Scope and sparsity (complete)

Query: [`sql/q2c_scope_and_sparsity.sql`](sql/q2c_scope_and_sparsity.sql). Defines the `c_scope` and `r_scope` views.

- **In scope after every rule: 1,377,067 complaints and 13,713 recall campaigns.** Of 1,487,417 vehicle complaints in the window, 3,548 have an unknown or NULL make, 18 have no component label, 106,138 sit in the unknown/other component family (7.1%), and 646 sit in the 8 complaint-only families.
- **Make x model x family x month cells are sparse.** 471,553 non-empty cells with a median of 1 complaint; 57.7% hold a single complaint and only 54.6% of complaints sit in cells of 5 or more. Make x family x month is dense (median 3, 90.1%) but drops the model, which the stakeholder acts on. The grain keeps the model, and a minimum-activity floor handles the sparsity.
- **Model names line up across tables.** An exact UPPER(TRIM()) match finds 90 to 100% of recall campaigns by make (BMW 90.1%, MERCEDES-BENZ 91.9%, FORD 97.2%).
- **Five families have few recall campaigns:** TRACTION CONTROL SYSTEM (8), INTERIOR LIGHTING (10), COMMUNICATION (11), LANE DEPARTURE (15), CHILD SEAT (32). They are kept and reported, flagged low-n.
- **Series must not be chosen from full-window totals.** Keeping series with 100+ complaints looks ahead, because recalled series gain complaints. The eligibility floor has to use trailing baseline counts.

### Q3: Event dates (complete)

Query: [`sql/q3_event_dates.sql`](sql/q3_event_dates.sql).

- **Complaint date is LDATE (received).** DATEA is the same day for 99.8% of in-scope complaints and puts only 541 (0.04%) in a different month.
- **Recall event date is RCDATE (report received).** It is populated on every row and constant within every campaign. ODATE (owners notified) is a sensitivity run: it is missing on 295 vehicle campaigns, earlier than RCDATE on 494, and a median 40 days after it.
- **Initiators.** Vehicle campaigns are MFR 12,269, ODI 1,353 and OVSC 109. All initiators are the primary analysis; ODI-only is a sensitivity run.
- **Failure date.** None are blank in scope. 13.0% of complaints were received more than a year after the incident, which is why the received date is used.
- **Leakage rule.** A complaint counts toward a spike test for month m only if its LDATE is on or before the end of month m. A recall counts as a hit only if its RCDATE falls after the end of month m.

### Scope decisions recorded in the spec

Decided and recorded in `rules_spec.md` sections 2, 3, 4 and 5.

- Grain: make x model x component family x month.
- Analysis window: complaints received (LDATE) 2010-01-01 to 2026-10-28.
- Components are matched through the family crosswalk, not by label name.
- Vehicle scope on both sides: complaint product type V and recall type V.
- The EXCLUDED family, complaints with no component label, and families with no recall counterpart are dropped. Thin families are kept and reported.
- Make names: UPPER(TRIM()), Mercedes spellings merged, UNKNOWN makes dropped.
- Recall events are counted as distinct campaigns, dated by RCDATE.

### Q4: Spike rule (complete)

Queries: [`q4a`](sql/q4a_cluster_month_panel.sql), [`q4b`](sql/q4b_spike_flags_dev.sql), [`q4c`](sql/q4c_tuning_dev.sql).

- **A spike** is a month whose complaint count is improbably high under a Poisson model of the previous 12 months (p = 0.1%) and at least 1.5 times that average. A cluster needs 5 complaints in the previous 12 months to be tested.
- **Flags are grouped into episodes,** so a run of high months counts as one alert.
- **p and r were tuned on 2011 to 2018 only:** 1,698 scored episodes, precision 24.6%, lift 1.91.

### Q5: Holdout test, 2019 to 2026 (complete)

Queries: [`q4d`](sql/q4d_holdout_eval.sql), [`q4d_bootstrap.py`](python/q4d_bootstrap.py).

| Test (set before results) | Needed | Got |
|---|---|---|
| Lift over family base rate | at least 2.0 | 1.81 (fail) |
| Lower end of 95% lift interval | above 1.0 | 1.63 (pass; interval 1.63 to 1.99) |
| Scored episodes | at least 30 | 1,525 (pass) |
| Precision | at least 30% | 22.1% (fail) |
| Median lead time | at least 90 days | 141 days (pass) |
| Lower quartile lead time | at least 30 days | 66 days (pass) |

- **Most recalls had no alert.** 5.4% of recall campaigns from 2020 on had a spike episode in the 12 months before; 20.1% of those with enough complaints to be tested. No alert does not mean no recall is coming.
- **Against picking the highest-volume models:** by episode, lift is 1.81 for spikes and 1.76 for volume. Month by month it is 2.12 against 1.74. The gap has no interval, so it is not a tested difference.
- **By horizon:** precision is 13.5% at 6 months, 22.1% at 12 and 34.5% at 24; lift stays under 2.0 (1.91, 1.81, 1.78).

### Q6: Lead time and reliability by family (complete)

Holdout, families with at least 30 scored episodes. Lead time is measured on alerts that were followed by a recall, so it cannot exceed 12 months. The family table is descriptive; only the overall result is the verdict.

| Family | Episodes | Precision | Lift (95% interval) | Median lead, days (quartiles) | Tier |
|---|---|---|---|---|---|
| ENGINE | 232 | 16.8% | 1.85 (1.34 to 2.39) | 135 (83 to 257) | Informative but not actionable |
| ELECTRICAL SYSTEM | 201 | 35.8% | 1.96 (1.53 to 2.42) | 138 (41 to 230) | Informative but not actionable |
| POWER TRAIN | 145 | 22.8% | 1.55 (0.95 to 2.18) | 159 (52 to 275) | Not reliable |
| FORWARD COLLISION AVOIDANCE | 127 | 10.2% | 2.59 (1.12 to 4.28) | 166 (66 to 209) | Informative but not actionable |
| SERVICE BRAKES | 124 | 21.0% | 1.58 (1.01 to 2.20) | 174 (106 to 218) | Informative but not actionable |
| FUEL | 122 | 31.1% | 2.22 (1.55 to 2.87) | 173 (92 to 250) | Actionable |
| AIR BAGS | 86 | 31.4% | 1.46 (0.98 to 1.95) | 157 (80 to 224) | Not reliable |
| STEERING | 83 | 18.1% | 1.79 (0.93 to 2.83) | 150 (85 to 277) | Not reliable |
| STRUCTURE | 56 | 19.6% | 2.18 (0.87 to 3.57) | 193 (40 to 292) | Not reliable |
| VISIBILITY | 56 | 12.5% | 1.15 (0.43 to 1.95) | 85 (64 to 136) | Not reliable |
| EXTERIOR LIGHTING | 50 | 26.0% | 3.05 (1.55 to 4.79) | 159 (115 to 213) | Informative but not actionable |
| SUSPENSION | 50 | 16.0% | 2.96 (1.23 to 5.04) | 104 (48 to 194) | Informative but not actionable |
| VEHICLE SPEED CONTROL | 43 | 0.0% | 0.00 (0.00 to 0.00) | n/a (no hits) | Not reliable |
| BACK OVER PREVENTION | 39 | 66.7% | 1.66 (1.21 to 2.05) | 82 (52 to 218) | Informative but not actionable |
| LANE DEPARTURE | 35 | 8.6% | 5.03 (0.00 to 10.67) | 70 (70 to 120) | Not reliable |

FUEL is the only family to pass every test. It passes precision narrowly and did not in development, so it is not a headline.

### Sensitivity runs (complete)

Queries: [`q4e`](sql/q4e_sensitivity.sql), [`q4e_sensitivity.py`](python/q4e_sensitivity.py). One setting changes per run.

- **The lower end of the lift interval is above 1.0 in all 11 runs.** Ten give the same verdict (lift 1.35 to 2.45).
- **The exception is owner notification date (ODATE):** lift 2.49, precision 30.8%. A check made after seeing it showed that all 179 extra hits had a recall already filed by the end of the first flagged month, so they are not advance warning of a filing.

### Limitations

- One recall campaign can cover several models, so clusters are not fully independent and intervals may be somewhat narrow.
- Some spikes may be reactions to recalls already filed.
- Old-style ENGINE AND ENGINE COOLING complaint labels reappear in 2022 to 2025, cause unknown. NHTSA may also have relabeled components or names retroactively; untested.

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

| Deliverable | Description | Status |
|---|---|---|
| Early-warning dashboard | Tableau Public view of complaint curves with alerts and recall filings marked, filtered by make, model and component. Data: [`q5_tableau_export.sql`](sql/q5_tableau_export.sql). | [Live on Tableau Public](https://public.tableau.com/views/NHTSAComplaintSpikesEarlyWarningTest/Dashboard1) |
| One-page brief | Reliability by subsystem with a plain-language recommendation for a parts manager. | [PDF](deliverables/Can%20complaint%20spikes%20warn%20of%20a%20recall.pdf) |
| Case study | Project write-up. | [View](https://jglenn2nd-l-ohist.github.io/Analytics_portfolio/10_nhtsa_early_warning/deliverables/nhtsa_early_warning_case_study.html) |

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
  docs/              rules_spec.md, q2b_make_names_findings.md
  docs/data_dictionary/   NHTSA field layouts (CMPL.txt, RCL.txt)
  sql/               question-mapped queries (q1_, q2_, ...)
  python/            bootstrap intervals, section 8 tiers, dashboard table
  images/            dashboard screenshot
  deliverables/      one-page brief, case study
```

---

## How to Run

The database is DuckDB and is not in the repository. Start DuckDB from the project root so relative paths resolve, then read the query files in order:

```
duckdb data/10_nhtsa.duckdb
.read sql/q1_loaded_raw_tables.sql
.read sql/q2_component_crosswalk.sql
.read sql/q2b_make_names_windowed.sql
.read sql/q2c_scope_and_sparsity.sql
.read sql/q3_event_dates.sql
.read sql/q3b_family_floor_profile.sql
.read sql/q4a_cluster_month_panel.sql
.read sql/q4b_spike_flags_dev.sql
.read sql/q4c_tuning_dev.sql
.read sql/q4d_holdout_eval.sql
.read sql/q4e_sensitivity.sql
.read sql/q5_tableau_export.sql
```

Then, outside DuckDB, with pandas and NumPy installed:

```
python python/q4d_bootstrap.py
python python/q4e_sensitivity.py
python python/q5_reliability_table.py
```

Q1 loads the raw files from `data/raw/`. Q2 builds the `label_crosswalk` and `unmatched_families` tables. Q2c creates the `make_norm` macro and the `c_scope` and `r_scope` views that later queries use, so it must run after Q2.

---

## Status

Project complete. Analysis finished 2026-12-22 (Q1 to Q6 and the sensitivity runs). [Tableau dashboard](https://public.tableau.com/views/NHTSAComplaintSpikesEarlyWarningTest/Dashboard1) published 2026-12-25. [One-page brief](deliverables/Can%20complaint%20spikes%20warn%20of%20a%20recall.pdf) added 2026-12-25. [Case study](https://jglenn2nd-l-ohist.github.io/Analytics_portfolio/10_nhtsa_early_warning/deliverables/nhtsa_early_warning_case_study.html) added 2026-12-25.
