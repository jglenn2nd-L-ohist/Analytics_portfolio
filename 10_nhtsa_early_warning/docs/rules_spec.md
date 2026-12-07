# 10 - Rules Spec (pre-registered before any results are run)

Author: J. Glenn
Date: November 2026
Status: Sections 1 to 5 filled. Sections 6, 7 and 8 are open.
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
- Baseline window per cluster:
- Threshold (sigma multiple, or count-based / Poisson-style):
- Minimum monthly count floor (sparse cells make sigma unstable):
- Handling of the natural complaint ramp-up as a model year ages:

## 7. Outcome match rule
- A spike hits if a recall on the same cluster occurs within the primary horizon (6, 12, or 24 months):
- Right-censoring rule for spikes too close to the end of the data to have a full horizon:
- Base-rate comparison (how the random-flag benchmark is built):

## 8. Success criteria (set before results)
- Precision lift over base rate considered useful:
- Median lead time considered useful (IQR reported alongside):
- Result that counts as "signal is not reliable enough to act on":

## 9. Out of scope
- Warranty cost savings (no cost data)
- Supplier-level fault attribution
- Inventory orders (no safety stock or minimum order data)
- NHTSA investigations (downloaded, not used in this version)

## Amendments
(none)
