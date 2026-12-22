# 10 - Rules Spec (pre-registered before any results are run)

Author: J. Glenn
Date: November to December 2026
Status: Sections 1 to 8 filled.
Rule: Once decisions are filled in and committed, this file is not edited after results are seen. Changes go in a dated Amendments section at the bottom, with the reason.

## 1. Question and stakeholder
- Stakeholder / decision: Category manager (parts manager). Decides whether to act on a complaint alert or wait.
- One-sentence question: When complaints on a make, model and component spike, how often does a recall follow, and how much lead time does the spike give?

## 2. Unit of analysis (grain)
- Starting grain: make x model x component group x month
- Decision: make x model x component family x month. Component family is the 39-family crosswalk built in `sql/q2_component_crosswalk.sql`. Month is taken from the complaint date chosen in section 4.
- Why: Model is required. The stakeholder (a parts manager) acts on a specific model, so a make-level grain is not useful. At this grain the cells are sparse (`sql/q2c_scope_and_sparsity.sql`): median cell is 1 complaint, 57.7% of cells hold a single complaint, and 54.6% of complaints sit in cells of 5 or more. A single monthly cell cannot carry a spike test on its own, so section 6 sets a minimum-activity floor. `make x family x month` (median 3, 90.1% of complaints in cells of 5 or more) is run as a sensitivity check only.
- Model names: matched by UPPER(TRIM()) exact match. This finds the same model in the complaints table for 90 to 100% of recall campaigns by make (BMW 90.1%, MERCEDES-BENZ 91.9%, FORD 97.2%). No model crosswalk in this version.

## 3. Scope filters
- Analysis window (recalls file starts 2010-01-01): complaints received (LDATE) from 2010-01-01 to 2026-10-28 (end of the snapshot), applied in every script. Recalls: the full file (2010-01-01 to 2026-10-27).
- Recall types in scope (type-code field: vehicle / equipment / child restraint / tire): vehicle only. `RCLTYPECD = 'V'` on recalls and `PROD_TYPE = 'V'` on complaints (accepted 2026-11-29). In scope after all exclusions: 1,377,067 complaints and 13,713 recall campaigns. Removed from the 1,487,417 vehicle complaints in the window: 3,548 with unknown or NULL make, 18 with no component label, 106,138 in the unknown/other component family (7.1%), and 646 in the 8 complaint-only families.
- Recall initiator split (MFR vs ODI): primary analysis uses all initiators (vehicle campaigns: MFR 12,269, ODI 1,353, OVSC 109). ODI-only is a sensitivity run, not the headline.
- Thin families (fewer recall campaigns than the others): TRACTION CONTROL SYSTEM (8), INTERIOR LIGHTING (10), COMMUNICATION (11), LANE DEPARTURE (15) and CHILD SEAT (32). These are kept in scope and reported, flagged low-n with campaign counts shown, because they can still matter when the analysis is rerun with newer data.

## 4. Event definitions
- Recall event date (report received date, owner notification date, or record creation date): RCDATE, the Part 573 report received date. It is populated on every row and constant within every campaign (0 of 13,731 campaigns have more than one value). ODATE (date owners were notified) is a sensitivity run: it is missing on 295 campaigns, earlier than RCDATE on 494, and a median 40 days after RCDATE. Source: `sql/q3_event_dates.sql`.
- Complaint date used as "received" (LDATE, date received by NHTSA, or DATEA, date added to file): LDATE. In scope, DATEA is the same day for 99.8% of complaints and puts only 541 (0.04%) in a different month. The 212,864 rows where the two differ are almost all received before 2010 (210,033); 2,831 are in the window.
- Handling of blank failure dates (110,144 overall, all received before 2010; none in the analysis window): none in scope (0 of 1,377,067). The failure date is not used as an event date. 13.0% of in-scope complaints were received more than a year after the incident, which is why the received date is used. 11 complaints have an incident date after the received date; they are left as they are.
- Leakage rule (complaints counted only if received before the cluster's event date): a complaint counts toward a cluster's spike test for month m only if its LDATE is on or before the end of month m. A recall counts as a hit only if its RCDATE falls after the end of month m. Counts are as of the 2026-10-30 download; NHTSA's dictionary says CMPLID is updateable, so a complaint's data can change between downloads.

## 5. Component crosswalk
- Complaint component to recall component mapping level (top-level segment or finer): top-level label mapped to 39 families (`label_crosswalk`). 31 families appear on both sides, 8 are complaint-only and excluded, 0 are recall-only. Labels such as ENGINE / ENGINE AND ENGINE COOLING are merged because complaints adopted new-style labels in 2011 to 2012 and recalls kept the old ones.
- Handling of complaints that list more than one component: not needed. Each complaint carries one component field; 9 complaints (one label, a SERVICE BRAKES variant) contain a semicolon as part of the name, not as a separator.
- Make-name standardization rule: UPPER(TRIM(MAKETXT)); MERCEDES, MERCEDES BENZ and MERCEDES-BENZ are mapped to MERCEDES-BENZ. Not merged, as immaterial: the Thomas Built spellings, MERCEDES-MAYBACH and MERCEDES ROYALE. Excluded: UNKNOWN, UNKNOWN MANUFACTURER and NULL make (3,548 complaints) because they carry no make. Makes present in only one table are kept (complaint-only 0.34% of complaints; recall-only are body builders with no complaint stream, so they cannot produce a spike). Source: `sql/q2b_make_names_windowed.sql`.

## 6. Spike definition
- Baseline window per cluster: the trailing 12 months before the month tested (months m-12 to m-1), past months only. The baseline mean is the trailing count divided by 12. 12 months covers one full seasonal cycle (July and August hold about 9.3% of complaints against about 7.7% in the quietest months) and gives a typical cluster about 5 complaints, where 6 months would give about 3. Sensitivity runs: 6 and 24 months.
- Threshold (sigma multiple, or count-based / Poisson-style): Poisson upper tail. A cluster-month is a spike if its count c satisfies P(X >= c) <= p when X is Poisson with the baseline mean, and it passes the eligibility floor and the minimum ratio below. A sigma rule is not used because most baselines are near zero, where the standard deviation is unstable. The cutoff p is chosen from {1%, 0.5%, 0.1%} on the development period only (see below).
- Minimum monthly count floor (sparse cells make sigma unstable): one stability floor for all families. A cluster is eligible in a month only if its trailing 12-month count is at least 5 (a baseline of about 0.4 complaints a month). The floor is set from complaint counts alone, with no recall data. Sensitivity runs: 3 and 8. Coverage is reported for every family (the share of its cluster-months that are eligible); a family with none is reported as not testable in the period, and the floor is not lowered for it. Source: `sql/q3b_family_floor_profile.sql`.
- Handling of the natural complaint ramp-up as a model year ages: the 12-month trailing baseline absorbs most gradual growth (in 1,029 make-model-model-year cohorts from 2010 to 2018, 72.5% rise, with a median 1.7x increase from ages 0 to 1 to ages 3 to 5, and the rise varies by make; Toyota is flat). A spike must also be at least r times the baseline monthly mean, with r chosen from {1.5, 2, 3} on the development period only. The rule does not use vehicle age directly, so it adapts to makes with no ramp-up.
- Development and holdout split: development is complaints with LDATE on or before 2018-12-31 and recalls with RCDATE on or before 2018-12-31; the holdout is 2019-01-01 to 2026-10-28. The cutoff was fixed before any development results and is not revisited. It leaves 725,224 complaints and 6,718 campaigns in development, and 651,843 complaints and 6,995 campaigns in the holdout.
- Tuning: p and r are chosen on the development period only, using the primary horizon from section 7. Episodes whose outcome horizon runs past 2018-12-31 are right-censored in development, and recalls after the cutoff are not used. Selection criterion: among combinations of p and r that produce at least 100 episodes with a full horizon in development, choose the highest lift (7.4). Ties go to the smaller p, then the larger r. If no combination reaches 100, choose the one with the most full-horizon episodes.
- Holdout: evaluated once, after sections 6 to 8 and the chosen values are committed. No parameter is changed afterward; any change goes in Amendments. LANE DEPARTURE, FORWARD COLLISION AVOIDANCE, COMMUNICATION and BACK OVER PREVENTION have under 2% of their complaints in development, so they can only be tested in the holdout. They are reported there, flagged low-n.

## 7. Outcome match rule
- Hit: an episode is a hit if a recall (RCDATE) on the same cluster (make x model x family, matched as in section 2) falls after the end of the episode's first flagged month s and on or before the end of month s+12. Precision = hits ÷ scored episodes.
- Test months run from 2011-01 (the first month with a full 12-month baseline) to 2026-09 (the last complete month). October 2026 is partial and is not tested.

7.1 Primary horizon. The primary horizon is 12 months, chosen to match a parts manager's stocking and sourcing window, not from observed results. 6 and 24 months are sensitivity runs.

7.2 Right-censoring. An episode is scored only if its start date plus 12 months falls on or before the end of its evaluation period: 2018-12-31 for development, and 2026-09-30 (the end of the last complete month) for holdout. Episodes without a full horizon are excluded, and are counted neither as hits nor as misses. The same rule applies at 6 and 24 months with the horizon adjusted. For sensitivity (the share of recalls with a prior episode), recalls that occur before the first testable month (2011-01) are excluded from the denominator, because they had no baseline history to be flagged from.

7.3 Unit of analysis (episode). A flag is a single cluster-month passing the section 6 test. An episode starts at its first flag, and that date is used for the horizon and for lead time. An unflagged month is any month that fails the test or is below the floor. One unflagged month between flags continues the episode; two or more consecutive unflagged months followed by a flag start a new episode. Episodes are formed separately within development and holdout; an episode belongs to the period of its first flag, and the gap count restarts at 2019-01-01. Precision, lift and lead time are computed per episode. Gaps of 1 and 3 months are sensitivity runs.

7.4 Base-rate benchmark. The base rate is the share of eligible cluster-months (those passing the floor, with a full 12-month horizon) that are followed by at least one recall on the same cluster within 12 months, using RCDATE. It is calculated separately for each family, and separately in dev and holdout. For each episode, the expected outcome is its own family's base rate. Lift = observed episodes with a recall within 12 months ÷ the sum of the family base rates across all episodes. A secondary benchmark flags the top decile of clusters by trailing 12-month complaint count and scores them the same way, to test whether a spike adds anything beyond "this cluster has lots of complaints".

7.5 Sensitivity runs. Each is reported beside the primary result and never replaces it: ODATE as recall date; ODI-only recalls; baseline of 6 and 24 months; floor of 3 and 8; horizons of 6 and 24 months; make x family x month; episode gap of 1 and 3 months; the volume-only benchmark from 7.4.

## 8. Success criteria (set before results)
All tests are applied to the holdout only. Development is used only to choose p and r.
- Precision lift over base rate considered useful: lift (7.4) of at least 2.0, with the lower bound of a 95% cluster-bootstrap interval above 1.0, at least 30 scored episodes, and precision of at least 30%.
- Median lead time considered useful (IQR reported alongside): a median of at least 90 days and a lower quartile of at least 30 days, where lead time is RCDATE minus the last day of the episode's first flagged month. It is measured on hit episodes only, so it is capped at 12 months.
- Result that counts as "signal is not reliable enough to act on": **Actionable** if every test above passes. **Informative but not actionable** if the lower bound of the lift interval is above 1.0 but at least one other test fails. **Not reliable** otherwise, including families with fewer than 30 scored episodes, which are reported as not testable. The overall result across all families is the headline verdict; the per-family reliability table uses the same tests and is descriptive.

## 9. Out of scope
- Warranty cost savings (no cost data)
- Supplier-level fault attribution
- Inventory orders (no safety stock or minimum order data)
- NHTSA investigations (downloaded, not used in this version)

## Amendments
- 2026-12-14, tuning result (no decision changed). On development, using `sql/q4c_tuning_dev.sql`, the selection criterion in section 6 chose p = 0.1% and r = 1.5: 1,698 scored episodes, 418 hits, precision 24.6%, lift 1.91. All nine (p, r) combinations had at least 100 scored episodes. The holdout will use p = 0.1% and r = 1.5.
- 2026-12-21, definitions added before any holdout result was computed.
  - Lead time: if more than one recall falls in an episode's horizon, lead time uses the earliest one.
  - Bootstrap: resample clusters (make x model x family) with replacement from those with at least one scored episode, 2,000 draws, fixed seed 20261221. Family base rates are held fixed. Report 95% percentile intervals for lift and precision. Per-family intervals resample that family's clusters.
  - Unusable model names (NULL, blank, starting UNKNOWN, or OTHER) are left out of the panel and base rates: 53 scoped complaints, 45 of them in development.
  - Share of recalls with a prior episode (descriptive): campaigns with RCDATE 2020-01-01 to 2026-09-30. A campaign counts as caught if any of its clusters had a holdout episode whose 12-month horizon contains the RCDATE. Also reported for campaigns with at least one cluster eligible in the prior 12 months.
  - Volume-only benchmark: each month, flag eligible clusters (t12 >= 5) at or above the 90th percentile of t12 among that month's eligible clusters. Score as episodes under 7.3, and also report cluster-month precision and lift for both this rule and the spike rule.
- 2026-12-22, holdout result (no decision changed). Run once with p = 0.1% and r = 1.5 using `sql/q4d_holdout_eval.sql` and `python/q4d_bootstrap.py`: 1,525 scored episodes, 337 hits, precision 22.1% (95% interval 19.7% to 24.6%), lift 1.81 (1.63 to 1.99), median lead 141 days (quartiles 66 and 237). Section 8 verdict: **Informative but not actionable** (lift below 2.0, precision below 30%). By family, only FUEL met every test (122 episodes, precision 31.1%, lift 2.22); the family table is descriptive. Volume-only benchmark: lift 1.76 by episode and 1.74 by month, against 1.81 and 2.12 for the spike rule. A prior spike episode existed for 5.4% of recall campaigns (20.1% of testable ones).
