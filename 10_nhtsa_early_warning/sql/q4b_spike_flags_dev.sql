--============================================================
--Project: 10_NHTSA_early_warning
--File name: q4b_spike_flags_dev.sql
-- Table(s): cluster_month_panel (from q4a)
-- Tables created here: poisson_crit, spike_flags_dev
-- Business question: Which cluster-months are spikes under each
--                    candidate p and r, in the development period?
--Purpose: Apply the section 6 spike rule to the development months
--         only (2011-01 to 2018-12) for every candidate p and r, so
--         p and r can be tuned. Complaint counts only; no recall data
--         is read. Holdout months are not touched here.
--Author: J.Glenn (queries run with Claude, 2026-12-14)
--============================================================

-- Notes
-- Spike rule (spec section 6): trailing 12 month count t12 >= 5 (floor), baseline mean mu = t12 / 12,
--   and the month's count c satisfies P(X >= c) <= p for X ~ Poisson(mu), and c >= r * mu.
-- DuckDB has no Poisson tail function, so poisson_crit holds, for every t12 and every p, the
--   smallest count crit with P(X >= crit) <= p. A cluster-month passes the Poisson test when c >= crit.
-- p in {1%, 0.5%, 0.1%}; r in {1.5, 2, 3}. Nine combinations, all kept in spike_flags_dev.
-- Only development months (month_start <= 2018-12-01) are used. Holdout flags are built after the
--   chosen p and r are committed.
-- t12 >= 3 is kept in poisson_crit so the floor sensitivity (3 and 8) can reuse it.
-- Run from the project root:  .read sql/q4b_spike_flags_dev.sql


-- A) Critical counts per t12 and p.
-- Result: (fill in after run) check below: t12 = 60 (mu = 5) gives 12, 13 and 14 for p = 1%, 0.5%, 0.1%.
CREATE OR REPLACE TABLE poisson_crit AS
WITH mus AS (
    SELECT DISTINCT t12
    FROM cluster_month_panel
    WHERE t12 >= 3
    AND month_start <= DATE '2018-12-01'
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


-- B) Spike flags, development months, all nine (p, r) combinations. Spike rows only.
CREATE OR REPLACE TABLE spike_flags_dev AS
WITH rs AS (
    SELECT UNNEST([1.5, 2.0, 3.0]) AS r
)
SELECT pn.make
, pn.model
, pn.family
, pn.month_num
, pn.month_start
, pn.c
, pn.t12
, pc.p
, rs.r
FROM cluster_month_panel pn
JOIN poisson_crit pc
ON pc.t12 = pn.t12
CROSS JOIN rs
WHERE pn.t12 >= 5
AND pn.month_start <= DATE '2018-12-01'
AND pn.c >= pc.crit
AND pn.c >= rs.r * pn.base12
;


-- C) Checks.
-- C1) Known values: Poisson(5) tail cutoffs are 12, 13 and 14 for p = 1%, 0.5% and 0.1%.
SELECT p
, crit
FROM poisson_crit
WHERE t12 = 60
ORDER BY p DESC
;

-- C2) Spike cluster-months and clusters flagged per (p, r). Should shrink as p falls and r rises.
SELECT p
, r
, COUNT(*) AS spike_months
, COUNT(DISTINCT make || '|' || model || '|' || family) AS clusters
FROM spike_flags_dev
GROUP BY p
, r
ORDER BY p DESC
, r
;

-- C3) Nothing outside the development period and nothing below the floor.
SELECT MIN(month_start) AS first_month
, MAX(month_start) AS last_month
, MIN(t12) AS min_t12
FROM spike_flags_dev
;
