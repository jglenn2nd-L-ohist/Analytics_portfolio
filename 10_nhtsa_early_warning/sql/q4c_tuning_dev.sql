--============================================================
--Project: 10_NHTSA_early_warning
--File name: q4c_tuning_dev.sql
-- Table(s): spike_flags_dev (from q4b), cluster_month_panel (from q4a),
--           recall_events (from q4a)
-- Tables created here: episodes_dev, episodes_dev_scored, base_rate_dev
-- Business question: In the development period, which p and r give the
--                    highest precision lift over the family base rate?
--Purpose: Group dev spikes into episodes (spec 7.3), score each against
--         the 12-month recall horizon (7.1, 7.2), build the per-family
--         base rate (7.4) and compare the nine (p, r) combinations
--         under the section 6 selection criterion. Development period
--         only; holdout is not touched.
--Author: J.Glenn (queries run with Claude, 2026-12-14)
--============================================================

-- Notes
-- Episode (7.3): a flag starts an episode if it is the first for the cluster (for that p, r) or follows
--   two or more unflagged months (month_num gap >= 3). One unflagged month continues the episode.
-- Scored (7.2): an episode counts only if start month + 12 months ends on or before 2018-12-31,
--   i.e. month_start <= 2017-12-01. Others are dropped, not counted as hits or misses.
-- Hit (7.1): a recall_events row on the same make, model and family with RCDATE after the end of the
--   start month and on or before the end of start month + 12.
-- Base rate (7.4): per family, share of eligible cluster-months (t12 >= 5, full horizon) followed by a
--   recall within the same 12 month window. Lift = hits / sum of the base rate of each episode's family.
-- Selection criterion (spec section 6): among (p, r) with at least 100 scored episodes choose the highest
--   lift; ties go to the smaller p, then the larger r; if none reaches 100, choose the most episodes.
-- Run from the project root:  .read sql/q4c_tuning_dev.sql


-- A) Episodes (start rows only).
CREATE OR REPLACE TABLE episodes_dev AS
WITH f AS (
    SELECT make
    , model
    , family
    , p
    , r
    , month_num
    , month_start
    , month_num - LAG(month_num) OVER (PARTITION BY make, model, family, p, r ORDER BY month_num) AS gap
    FROM spike_flags_dev
)
SELECT make
, model
, family
, p
, r
, month_num
, month_start
FROM f
WHERE gap IS NULL
OR gap >= 3
;


-- B) Scored episodes with hit flag.
CREATE OR REPLACE TABLE episodes_dev_scored AS
SELECT e.make
, e.model
, e.family
, e.p
, e.r
, e.month_start
, CASE WHEN EXISTS (
        SELECT 1
        FROM recall_events x
        WHERE x.make = e.make
        AND x.model = e.model
        AND x.family = e.family
        AND x.rcdate >= e.month_start + INTERVAL 1 MONTH
        AND x.rcdate < e.month_start + INTERVAL 13 MONTH
    ) THEN 1 ELSE 0 END AS hit
FROM episodes_dev e
WHERE e.month_start <= DATE '2017-12-01'
;


-- C) Base rate per family (development period, full horizon).
CREATE OR REPLACE TABLE base_rate_dev AS
WITH elig AS (
    SELECT pn.family
    , CASE WHEN EXISTS (
            SELECT 1
            FROM recall_events x
            WHERE x.make = pn.make
            AND x.model = pn.model
            AND x.family = pn.family
            AND x.rcdate >= pn.month_start + INTERVAL 1 MONTH
            AND x.rcdate < pn.month_start + INTERVAL 13 MONTH
        ) THEN 1 ELSE 0 END AS hit
    FROM cluster_month_panel pn
    WHERE pn.t12 >= 5
    AND pn.month_start <= DATE '2017-12-01'
)
SELECT family
, COUNT(*) AS eligible_months
, SUM(hit) AS hit_months
, SUM(hit) * 1.0 / COUNT(*) AS base_rate
FROM elig
GROUP BY family
;


-- D) Precision and lift per (p, r), with the selection criterion applied.
-- Result: (fill in after run)
WITH res AS (
    SELECT s.p
    , s.r
    , COUNT(*) AS episodes
    , SUM(s.hit) AS hits
    , ROUND(SUM(s.hit) * 1.0 / COUNT(*), 3) AS prec
    , ROUND(SUM(b.base_rate), 1) AS expected_hits
    , ROUND(SUM(s.hit) / SUM(b.base_rate), 2) AS lift
    FROM episodes_dev_scored s
    JOIN base_rate_dev b
    ON b.family = s.family
    GROUP BY s.p
    , s.r
)
SELECT *
, CASE WHEN episodes >= 100 THEN 'yes' ELSE 'no' END AS meets_min_100
FROM res
ORDER BY CASE WHEN episodes >= 100 THEN 0 ELSE 1 END
, lift DESC
, p ASC
, r DESC
;


-- E) Checks.
-- E1) Scored episodes cannot start after 2017-12.
SELECT MAX(month_start) AS last_scored_start
, COUNT(*) AS scored_rows
FROM episodes_dev_scored
;

-- E2) Base rate by family (read for sanity: values between 0 and 1, families with few months flagged low-n).
SELECT family
, eligible_months
, ROUND(base_rate, 3) AS base_rate
FROM base_rate_dev
ORDER BY eligible_months DESC
;
