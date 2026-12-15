--============================================================
--Project: 10_NHTSA_early_warning
--File name: q4a_cluster_month_panel.sql
-- Table(s): c_scope, r_scope (from q2c), recalls
-- Tables created here: recall_events, cluster_month_panel
-- Business question: Which make x model x family clusters have enough
--                    trailing complaints in each month to be tested
--                    for a spike, and which recall campaigns land on
--                    each cluster?
--Purpose: Build the cluster-month panel the spike test (Q4) runs on:
--         recall events at cluster level, and the panel with trailing
--         6, 12 and 24 month counts (past months only). No spike
--         flag, p, r or recall outcome is computed here. Spec
--         sections 2 to 6.
--Author: J.Glenn (queries run with Claude, 2026-12-14)
--============================================================

-- Notes
-- Needs the make_norm macro and the c_scope and r_scope views from
-- q2c_scope_and_sparsity.sql in the open database. Run q2c's first
-- three statements (macro and two views) first if make_norm is missing.
-- Cluster = make x model x family (c_scope: make_norm(MAKETXT), UPPER(TRIM(MODELTXT)), family).
-- month_num = year * 12 + month - 1, so months are integers and "the 12 months before m"
--   is the 12 previous rows of a dense grid.
-- Panel = every cluster x every month from the cluster's first complaint month to 2026-09
--   (last complete month; October 2026 is partial and is not tested, spec section 7).
--   Zero-complaint months are present, so trailing counts and the 7.4 base rate see them.
-- Trailing windows use past months only: t6 = m-6..m-1, t12 = m-12..m-1, t24 = m-24..m-1.
-- Test months kept: 2011-01 to 2026-09 (first month with a full 12-month baseline).
-- Clusters with fewer than 3 complaints in the whole window are dropped. This is a size prune
--   only: the smallest floor in the spec (sensitivity 3) needs 3 trailing complaints, so those
--   clusters can never be eligible. Eligibility is decided by trailing counts alone.
-- Unusable model names are left out of the panel: NULL or blank, anything starting UNKNOWN
--   (UNKNOWN, UNKNOWN MANUFACTURER, UNKNOWN1) and OTHER. They cannot be assigned to a model
--   cluster, and pooled they would form fake clusters that no recall can match. c_scope and
--   its 1,377,067 are left as they are; the excluded count is reported in check 3a.
-- Run from the project root:  .read sql/q4a_cluster_month_panel.sql


-- 1) Recall events at cluster level (in-scope vehicle recalls from r_scope).
--    One row per campaign x make x model x family. ODATE and INFLUENCED_BY are carried for the
--    sensitivity runs (spec 7.5).
-- Result: (fill in after run) distinct campaigns; expect 13,713.
CREATE OR REPLACE TABLE recall_events AS
SELECT s.CAMPNO AS campno
, s.make
, s.model
, s.family
, MIN(CAST(try_strptime(s.RCDATE, '%Y%m%d') AS DATE)) AS rcdate
, MIN(CAST(try_strptime(r.ODATE, '%Y%m%d') AS DATE)) AS odate
, MIN(r.INFLUENCED_BY) AS influenced_by
FROM r_scope s
JOIN recalls r
ON r.RECORD_ID = s.RECORD_ID
GROUP BY s.CAMPNO
, s.make
, s.model
, s.family
;


-- 2) Cluster-month panel.
CREATE OR REPLACE TABLE cluster_month_panel AS
WITH monthly AS (
    SELECT make
    , model
    , family
    , CAST(substr(ym, 1, 4) AS INT) * 12 + CAST(substr(ym, 5, 2) AS INT) - 1 AS month_num
    , COUNT(*) AS c
    FROM c_scope
    WHERE model IS NOT NULL
    AND model <> ''
    AND model NOT LIKE 'UNKNOWN%'
    AND model <> 'OTHER'
    GROUP BY ALL
),
cluster_span AS (
    SELECT make
    , model
    , family
    , MIN(month_num) AS first_m
    FROM monthly
    GROUP BY make
    , model
    , family
    HAVING SUM(c) >= 3
),
grid AS (
    SELECT s.make
    , s.model
    , s.family
    , UNNEST(generate_series(s.first_m, 2026 * 12 + 8)) AS month_num
    FROM cluster_span s
),
filled AS (
    SELECT g.make
    , g.model
    , g.family
    , g.month_num
    , COALESCE(m.c, 0) AS c
    FROM grid g
    LEFT JOIN monthly m
    ON m.make = g.make
    AND m.model = g.model
    AND m.family = g.family
    AND m.month_num = g.month_num
),
rolled AS (
    SELECT f.make
    , f.model
    , f.family
    , f.month_num
    , f.c
    , COALESCE(SUM(f.c) OVER (PARTITION BY f.make, f.model, f.family ORDER BY f.month_num ROWS BETWEEN 6 PRECEDING AND 1 PRECEDING), 0) AS t6
    , COALESCE(SUM(f.c) OVER (PARTITION BY f.make, f.model, f.family ORDER BY f.month_num ROWS BETWEEN 12 PRECEDING AND 1 PRECEDING), 0) AS t12
    , COALESCE(SUM(f.c) OVER (PARTITION BY f.make, f.model, f.family ORDER BY f.month_num ROWS BETWEEN 24 PRECEDING AND 1 PRECEDING), 0) AS t24
    FROM filled f
)
SELECT make
, model
, family
, month_num
, make_date(month_num // 12, month_num % 12 + 1, 1) AS month_start
, c
, t6
, t12
, t24
, t6 / 6.0 AS base6
, t12 / 12.0 AS base12
, t24 / 24.0 AS base24
FROM rolled
WHERE month_num >= 2011 * 12
;


-- 3) Checks.
--Complaints with no usable model (NULL, blank, starting UNKNOWN, or OTHER) cannot be 
--assigned to a model cluster and are left out of the panel and the base rate: 53 complaints 
--(under 0.01% of the scoped total), of which 45 are in development. Scope counts above are 
--before this rule..
SELECT COUNT(*) AS scoped_complaints
, SUM(CASE WHEN model IS NULL OR model = '' OR model LIKE 'UNKNOWN%' OR model = 'OTHER'
           THEN 1 ELSE 0 END) AS unusable_model
, SUM(CASE WHEN (model IS NULL OR model = '' OR model LIKE 'UNKNOWN%' OR model = 'OTHER')
           AND LDATE <= '20181231' THEN 1 ELSE 0 END) AS unusable_model_dev
, ROUND(100.0 * SUM(CASE WHEN model IS NULL OR model = '' OR model LIKE 'UNKNOWN%' OR model = 'OTHER'
           THEN 1 ELSE 0 END) / COUNT(*), 2) AS pct_unusable
FROM c_scope
;

-- 3b) Recall campaigns in scope. Expect 13,713.
SELECT COUNT(DISTINCT campno) AS scoped_campaigns
, COUNT(*) AS campaign_cluster_rows
FROM recall_events
;

-- 3c) Panel size and range. First month 2011-01-01, last 2026-09-01.
SELECT COUNT(*) AS panel_rows
, COUNT(DISTINCT make || '|' || model || '|' || family) AS clusters
, MIN(month_start) AS first_month
, MAX(month_start) AS last_month
FROM cluster_month_panel
;

-- 3d) No look-ahead: t12 must equal the sum of the 12 previous months' c, never the current
--     month. Take the biggest cluster and read the rows by eye.
WITH big AS (
    SELECT make
    , model
    , family
    FROM cluster_month_panel
    GROUP BY make
    , model
    , family
    ORDER BY SUM(c) DESC
    LIMIT 1
)
SELECT p.make
, p.model
, p.family
, p.month_start
, p.c
, p.t12
FROM cluster_month_panel p
JOIN big b
ON b.make = p.make
AND b.model = p.model
AND b.family = p.family
WHERE p.month_start BETWEEN DATE '2015-01-01' AND DATE '2015-06-01'
ORDER BY p.month_start
;
