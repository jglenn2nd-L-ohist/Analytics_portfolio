--============================================================
--Project: 10_NHTSA_early_warning
--File name: q5_tableau_export.sql
-- Table(s): cluster_month_panel, recall_events (from q4a), spike_flags_dev (q4b),
--           episodes_dev, episodes_dev_scored (q4c), flags_holdout,
--           episodes_holdout, episodes_holdout_scored (q4d)
-- Tables created here: tableau_monthly
-- Business question: For one make, model and component, how did complaints
--                    move, when did alerts fire and when were recalls filed?
--Purpose: One row per cluster and month for the Tableau Public dashboard,
--         using the committed rule (p = 0.1%, r = 1.5). No new results.
--Author: J.Glenn (queries run with Claude, 2026-12-22)
--============================================================

-- Notes
-- Clusters kept: eligible (t12 >= 5) in at least one month. Clusters with alerts and
--   without them are both kept, so missed recalls stay visible.
-- alert_outcome is filled only on the month an alert (episode) starts.
-- recalls_filed counts campaigns by RCDATE month, 2011-01 to 2026-09, from the
--   cluster's first complaint month on.
-- Run from the project root:  .read sql/q5_tableau_export.sql

CREATE OR REPLACE TABLE tableau_monthly AS
WITH keep AS (
    SELECT DISTINCT make
    , model
    , family
    FROM cluster_month_panel
    WHERE t12 >= 5
),
flags AS (
    SELECT make
    , model
    , family
    , month_start
    FROM spike_flags_dev
    WHERE p = 0.001
    AND r = 1.5
    UNION ALL
    SELECT make
    , model
    , family
    , month_start
    FROM flags_holdout
    WHERE rule = 'spike'
),
starts AS (
    SELECT make
    , model
    , family
    , month_start
    FROM episodes_dev
    WHERE p = 0.001
    AND r = 1.5
    UNION ALL
    SELECT make
    , model
    , family
    , month_start
    FROM episodes_holdout
    WHERE rule = 'spike'
),
scored AS (
    SELECT make
    , model
    , family
    , month_start
    , hit
    FROM episodes_dev_scored
    WHERE p = 0.001
    AND r = 1.5
    UNION ALL
    SELECT make
    , model
    , family
    , month_start
    , hit
    FROM episodes_holdout_scored
    WHERE rule = 'spike'
),
recalls_by_month AS (
    SELECT make
    , model
    , family
    , CAST(date_trunc('month', rcdate) AS DATE) AS month_start
    , COUNT(DISTINCT campno) AS recalls_filed
    , string_agg(DISTINCT campno, ', ') AS campaigns
    FROM recall_events
    GROUP BY ALL
)
SELECT p.make
, p.model
, p.family AS component
, p.month_start AS month
, CASE WHEN p.month_start < DATE '2019-01-01' THEN 'Development' ELSE 'Holdout' END AS period
, p.c AS complaints
, ROUND(p.base12, 2) AS baseline
, CASE WHEN p.t12 >= 5 THEN 1 ELSE 0 END AS testable
, CASE WHEN f.make IS NULL THEN 0 ELSE 1 END AS spike_month
, CASE
      WHEN s.make IS NULL THEN NULL
      WHEN x.hit = 1 THEN 'Recall followed within 12 months'
      WHEN x.hit = 0 THEN 'No recall within 12 months'
      ELSE 'Not scored'
  END AS alert_outcome
, COALESCE(rc.recalls_filed, 0) AS recalls_filed
, rc.campaigns
FROM cluster_month_panel p
JOIN keep k
ON k.make = p.make
AND k.model = p.model
AND k.family = p.family
LEFT JOIN flags f
ON f.make = p.make
AND f.model = p.model
AND f.family = p.family
AND f.month_start = p.month_start
LEFT JOIN starts s
ON s.make = p.make
AND s.model = p.model
AND s.family = p.family
AND s.month_start = p.month_start
LEFT JOIN scored x
ON x.make = p.make
AND x.model = p.model
AND x.family = p.family
AND x.month_start = p.month_start
LEFT JOIN recalls_by_month rc
ON rc.make = p.make
AND rc.model = p.model
AND rc.family = p.family
AND rc.month_start = p.month_start
;

-- Checks: one row per cluster and month; alert counts by period and outcome.
SELECT COUNT(*) AS rows
, COUNT(DISTINCT make || '|' || model || '|' || component) AS clusters
, COUNT(*) - COUNT(DISTINCT make || '|' || model || '|' || component || '|' || month) AS duplicate_rows
FROM tableau_monthly
;

SELECT period
, alert_outcome
, COUNT(*) AS alerts
FROM tableau_monthly
WHERE alert_outcome IS NOT NULL
GROUP BY period
, alert_outcome
ORDER BY period
, alert_outcome
;

COPY tableau_monthly
TO 'data/processed/q5_tableau_monthly.csv' (HEADER)
;
