--============================================================
--Project: 10_NHTSA_early_warning
--File name: q4d_holdout_eval.sql
--Table(s): cluster_month_panel, recall_events (from q4a)
--Tables created here: poisson_crit (rebuilt), flags_holdout, episodes_holdout,
--                     episodes_holdout_scored, base_rate_holdout, months_holdout_scored
--Business question: On data not used for tuning, how often does a recall
--                   follow a complaint spike, and how much lead time is there?
--Purpose: Evaluate p = 0.1% and r = 1.5 on the holdout (2019-01 to 2026-09):
--         episodes (spec 7.3), hits and lead time (7.1, 7.2, 8), family base
--         rates and lift (7.4), the volume-only benchmark and the share of
--         recalls with a prior episode (amendment of 2026-12-21). Exports the
--         CSVs that python/q4d_bootstrap.py reads.
--Author: J.Glenn (queries run with Claude, 2026-12-21)
--============================================================

-- Notes
-- Committed the 2026-12-21 spec amendment before running this.
-- rule = 'spike' is the pre-registered signal. rule = 'volume' is the benchmark: eligible
--   clusters at or above that month's 90th percentile of t12.
-- Scored: start month on or before 2025-09, so the 12-month horizon ends by 2026-09-30.
-- Episodes restart at 2019-01: no development flag is carried over.
-- Run from the project root:  .read sql/q4d_holdout_eval.sql

.maxrows 60


-- A) Critical counts, rebuilt over every panel month (same rule as q4b).
CREATE OR REPLACE TABLE poisson_crit AS
WITH mus AS (
    SELECT DISTINCT t12
    FROM cluster_month_panel
    WHERE t12 >= 3
),
ks AS (
    SELECT t12
    , t12 / 12.0 AS mu
    , UNNEST(generate_series(0, CAST(t12 / 12.0 + 12 * sqrt(t12 / 12.0) + 30 AS INT))) AS k
    FROM mus
),
pm AS (
    SELECT t12
    , k
    , exp(k * ln(mu) - mu - lgamma(k + 1)) AS pmf
    FROM ks
),
tails AS (
    SELECT t12
    , k
    , SUM(pmf) OVER (PARTITION BY t12 ORDER BY k DESC) AS upper_tail
    FROM pm
),
ps AS (
    SELECT UNNEST([0.01, 0.005, 0.001]) AS p
)
SELECT t.t12
, ps.p
, MIN(t.k) AS crit
FROM tails t
CROSS JOIN ps
WHERE t.upper_tail <= ps.p
GROUP BY t.t12
, ps.p
;


-- B) Flagged cluster-months, both rules.
CREATE OR REPLACE TABLE flags_holdout AS
WITH elig AS (
    SELECT make
    , model
    , family
    , month_num
    , month_start
    , c
    , t12
    , base12
    FROM cluster_month_panel
    WHERE t12 >= 5
    AND month_start BETWEEN DATE '2019-01-01' AND DATE '2026-09-01'
),
cut AS (
    SELECT month_start
    , quantile_cont(t12, 0.9) AS t12_p90
    FROM elig
    GROUP BY month_start
)
SELECT 'spike' AS rule
, e.make
, e.model
, e.family
, e.month_num
, e.month_start
FROM elig e
JOIN poisson_crit pc
ON pc.t12 = e.t12
AND pc.p = 0.001
WHERE e.c >= pc.crit
AND e.c >= 1.5 * e.base12
UNION ALL
SELECT 'volume' AS rule
, e.make
, e.model
, e.family
, e.month_num
, e.month_start
FROM elig e
JOIN cut
ON cut.month_start = e.month_start
WHERE e.t12 >= cut.t12_p90
;


-- C) Episodes (start rows only). Two or more unflagged months start a new one.
CREATE OR REPLACE TABLE episodes_holdout AS
WITH f AS (
    SELECT rule
    , make
    , model
    , family
    , month_num
    , month_start
    , month_num - LAG(month_num) OVER (PARTITION BY rule, make, model, family ORDER BY month_num) AS gap
    FROM flags_holdout
)
SELECT rule
, make
, model
, family
, month_start
FROM f
WHERE gap IS NULL
OR gap >= 3
;


-- D) Scored episodes: hit flag and lead time to the earliest qualifying recall.
CREATE OR REPLACE TABLE episodes_holdout_scored AS
WITH first_recall AS (
    SELECT e.rule
    , e.make
    , e.model
    , e.family
    , e.month_start
    , MIN(x.rcdate) AS first_rcdate
    FROM episodes_holdout e
    LEFT JOIN recall_events x
    ON x.make = e.make
    AND x.model = e.model
    AND x.family = e.family
    AND x.rcdate >= e.month_start + INTERVAL 1 MONTH
    AND x.rcdate < e.month_start + INTERVAL 13 MONTH
    WHERE e.month_start <= DATE '2025-09-01'
    GROUP BY e.rule
    , e.make
    , e.model
    , e.family
    , e.month_start
)
SELECT rule
, make
, model
, family
, month_start
, CASE WHEN first_rcdate IS NULL THEN 0 ELSE 1 END AS hit
, date_diff('day', last_day(month_start), first_rcdate) AS lead_days
FROM first_recall
;


-- E) Base rate per family (holdout, eligible months with a full horizon).
--    months_holdout_scored keeps the flagged months for the month-by-month comparison.
CREATE OR REPLACE TABLE months_holdout_scored AS
WITH elig AS (
    SELECT make
    , model
    , family
    , month_start
    FROM cluster_month_panel
    WHERE t12 >= 5
    AND month_start BETWEEN DATE '2019-01-01' AND DATE '2025-09-01'
),
followed AS (
    SELECT DISTINCT e.make
    , e.model
    , e.family
    , e.month_start
    FROM elig e
    JOIN recall_events x
    ON x.make = e.make
    AND x.model = e.model
    AND x.family = e.family
    AND x.rcdate >= e.month_start + INTERVAL 1 MONTH
    AND x.rcdate < e.month_start + INTERVAL 13 MONTH
)
SELECT e.make
, e.model
, e.family
, e.month_start
, CASE WHEN h.make IS NULL THEN 0 ELSE 1 END AS hit
FROM elig e
LEFT JOIN followed h
ON h.make = e.make
AND h.model = e.model
AND h.family = e.family
AND h.month_start = e.month_start
;

CREATE OR REPLACE TABLE base_rate_holdout AS
SELECT family
, COUNT(*) AS eligible_months
, SUM(hit) * 1.0 / COUNT(*) AS base_rate
FROM months_holdout_scored
GROUP BY family
;


-- F) Headline: episodes, precision, lift and lead time, both rules.
-- Result: spike 1,525 episodes, 337 hits, precision 22.1%, lift 1.81, lead days Q1 66, median 141, Q3 237.
-- volume 877 episodes, 202 hits, precision 23.0%, lift 1.76, lead days Q1 69, median 158, Q3 269.
SELECT s.rule
, COUNT(*) AS episodes
, SUM(s.hit) AS hits
, ROUND(SUM(s.hit) * 1.0 / COUNT(*), 3) AS prec
, ROUND(SUM(b.base_rate), 1) AS expected_hits
, ROUND(SUM(s.hit) / SUM(b.base_rate), 2) AS lift
, quantile_cont(s.lead_days, 0.25) AS lead_q1
, median(s.lead_days) AS lead_median
, quantile_cont(s.lead_days, 0.75) AS lead_q3
FROM episodes_holdout_scored s
JOIN base_rate_holdout b
ON b.family = s.family
GROUP BY s.rule
ORDER BY s.rule
;


-- G) Month-by-month precision and lift, both rules.
-- Result: spike 2,301 flagged months, precision 26.2%, lift 2.12. volume 19,193, precision 22.0%, lift 1.74.
SELECT f.rule
, COUNT(*) AS flagged_months
, ROUND(SUM(m.hit) * 1.0 / COUNT(*), 3) AS prec
, ROUND(SUM(m.hit) / SUM(b.base_rate), 2) AS lift
FROM flags_holdout f
JOIN months_holdout_scored m
ON m.make = f.make
AND m.model = f.model
AND m.family = f.family
AND m.month_start = f.month_start
JOIN base_rate_holdout b
ON b.family = f.family
GROUP BY f.rule
ORDER BY f.rule
;


-- H) Share of recall campaigns with a prior spike episode (RCDATE 2020-01 to 2026-09).
-- Result: 325 of 6,047 campaigns (5.4%); of 1,616 testable campaigns, 20.1%.
WITH rec AS (
    SELECT campno
    , make
    , model
    , family
    , rcdate
    FROM recall_events
    WHERE rcdate BETWEEN DATE '2020-01-01' AND DATE '2026-09-30'
),
caught AS (
    SELECT DISTINCT x.campno
    FROM rec x
    JOIN episodes_holdout e
    ON e.rule = 'spike'
    AND e.make = x.make
    AND e.model = x.model
    AND e.family = x.family
    AND x.rcdate >= e.month_start + INTERVAL 1 MONTH
    AND x.rcdate < e.month_start + INTERVAL 13 MONTH
),
testable AS (
    SELECT DISTINCT x.campno
    FROM rec x
    JOIN cluster_month_panel pn
    ON pn.make = x.make
    AND pn.model = x.model
    AND pn.family = x.family
    AND pn.t12 >= 5
    AND x.rcdate >= pn.month_start + INTERVAL 1 MONTH
    AND x.rcdate < pn.month_start + INTERVAL 13 MONTH
),
camp AS (
    SELECT DISTINCT campno
    FROM rec
)
SELECT COUNT(*) AS campaigns
, COUNT(c.campno) AS caught
, ROUND(1.0 * COUNT(c.campno) / COUNT(*), 3) AS share_all
, COUNT(t.campno) AS testable_campaigns
, ROUND(1.0 * COUNT(c.campno) / COUNT(t.campno), 3) AS share_testable
FROM camp
LEFT JOIN caught c
ON c.campno = camp.campno
LEFT JOIN testable t
ON t.campno = camp.campno
;


-- I) Checks.
-- I1) Scored starts stay inside 2019-01 to 2025-09; lead time is at least 1 day.
SELECT MIN(month_start) AS first_start
, MAX(month_start) AS last_start
, MIN(lead_days) AS min_lead
, MAX(lead_days) AS max_lead
FROM episodes_holdout_scored
;


-- J) Exports for the bootstrap (data/processed, ignored by git).
COPY (
    SELECT s.make
    , s.model
    , s.family
    , s.month_start
    , s.hit
    , s.lead_days
    , b.base_rate
    FROM episodes_holdout_scored s
    JOIN base_rate_holdout b
    ON b.family = s.family
    WHERE s.rule = 'spike'
    ORDER BY s.make
    , s.model
    , s.family
    , s.month_start
)
TO 'data/processed/q4d_episodes.csv' (HEADER)
;
