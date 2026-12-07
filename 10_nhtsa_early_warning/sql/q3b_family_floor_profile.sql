--============================================================
--Project: 10_NHTSA_early_warning
--File name: q3b_family_floor_profile.sql
-- Table(s): c_scope (from q2c)
-- Tables created here: none
-- Business question: How many clusters in each family have enough
--                    trailing complaints to support a spike test,
--                    and how much of each family sits in the
--                    development period (to 2018-12-31)?
--Purpose: Support the eligibility floor in spec section 6. Uses
--         complaint counts only; no recall data is read.
--Author: J.Glenn (queries run with Claude, 2026-12-06)
--============================================================

-- A) Share of each family's complaints that fall in the development period
-- Result: LANE DEPARTURE 0.4%, FORWARD COLLISION AVOIDANCE 0.8%, COMMUNICATION 0.9% and
-- BACK OVER PREVENTION 1.3% are almost entirely in the holdout. The next family is at 33.7%.
SELECT family
, COUNT(*) AS total
, SUM(CASE WHEN LDATE <= '20181231' THEN 1 ELSE 0 END) AS dev
, ROUND(100.0 * SUM(CASE WHEN LDATE <= '20181231' THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_in_dev
FROM c_scope
GROUP BY family
ORDER BY pct_in_dev
;

-- B) Trailing 12-month complaint count per cluster (make x model x family), development period.
--    Counts use the 12 months BEFORE the month tested, never the month itself.
-- Result: across all families 29% of active cluster-months have a trailing count of 5 or more.
-- By family the share runs from 0% (COMMUNICATION, LANE DEPARTURE, BACK OVER PREVENTION)
-- to 42% (AIR BAGS). Median trailing count is 1 or 2 in nearly every family.
WITH monthly AS (
    SELECT make
    , model
    , family
    , (CAST(SUBSTR(ym, 1, 4) AS INT) - 2010) * 12 + CAST(SUBSTR(ym, 5, 2) AS INT) AS mi
    , COUNT(*) AS n
    FROM c_scope
    WHERE LDATE <= '20181231'
    GROUP BY ALL
),
clusters AS (
    SELECT DISTINCT make
    , model
    , family
    FROM monthly
),
months AS (
    SELECT range AS mi
    FROM range(1, 109)
),
panel AS (
    SELECT c.make
    , c.model
    , c.family
    , m.mi
    , COALESCE(mo.n, 0) AS n
    FROM clusters c
    CROSS JOIN months m
    LEFT JOIN monthly mo
    ON mo.make = c.make AND mo.model = c.model AND mo.family = c.family AND mo.mi = m.mi
),
rolling AS (
    SELECT *
    , SUM(n) OVER (PARTITION BY make, model, family ORDER BY mi ROWS BETWEEN 12 PRECEDING AND 1 PRECEDING) AS t12
    FROM panel
)
SELECT family
, COUNT(*) AS active_cluster_months
, QUANTILE_CONT(t12, 0.5) AS p50
, QUANTILE_CONT(t12, 0.9) AS p90
, ROUND(100.0 * SUM(CASE WHEN t12 >= 5 THEN 1 ELSE 0 END) / COUNT(*), 0) AS pct_ge5
FROM rolling
WHERE mi >= 13 AND t12 >= 1
GROUP BY family
ORDER BY active_cluster_months
;
