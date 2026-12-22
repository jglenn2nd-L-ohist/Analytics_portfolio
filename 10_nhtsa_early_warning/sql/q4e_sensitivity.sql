--============================================================
--Project: 10_NHTSA_early_warning
--File name: q4e_sensitivity.sql
-- Table(s): cluster_month_panel, recall_events (from q4a), c_scope (from q2c)
-- Tables created here: variants, sens_panel, sens_recalls, sens_crit, sens_elig,
--                      sens_episodes_scored, sens_base_rate
-- Business question: Does the holdout result change if a pre-registered
--                    choice is made differently?
--Purpose: Rerun the holdout test once per spec 7.5 sensitivity, changing one
--         setting at a time, with p = 0.1% and r = 1.5 held fixed. Exports the
--         scored episodes that python/q4e_sensitivity.py reads. Sensitivities
--         are reported beside the primary result and never replace it.
--Author: J.Glenn (queries run with Claude, 2026-12-22)
--============================================================

-- Notes (how each variant is applied, fixed before any sensitivity result)
-- odate: ODATE replaces RCDATE; recalls with no ODATE cannot be hits.
-- odi_only: only INFLUENCED_BY = 'ODI' recalls count, in hits and base rates.
-- base_6, base_24: only the baseline mean changes; the floor stays on the 12-month count.
--   A 6-month baseline of zero gives a mean of 0, so any complaint passes the Poisson test.
-- horizon_6, horizon_24: scored if start month plus the horizon ends by 2026-09.
-- split_diff: month difference between flags that starts a new episode
--   (primary 3 = two unflagged months; gap_1 = 2; gap_3 = 4).
-- make_family: the same rules at make x family x month.
-- The volume-only benchmark is already in q4d.
-- The 'primary' variant must reproduce q4d: 1,525 episodes, 337 hits, lift 1.81.
-- Run from the project root:  .read sql/q4e_sensitivity.sql

.maxrows 60


-- A) One row per variant.
CREATE OR REPLACE TABLE variants AS
SELECT *
FROM (VALUES
  ('primary',     'model',  'rcdate', FALSE, 12, 5, 12, 3)
, ('odate',       'model',  'odate',  FALSE, 12, 5, 12, 3)
, ('odi_only',    'model',  'rcdate', TRUE,  12, 5, 12, 3)
, ('base_6',      'model',  'rcdate', FALSE, 6,  5, 12, 3)
, ('base_24',     'model',  'rcdate', FALSE, 24, 5, 12, 3)
, ('floor_3',     'model',  'rcdate', FALSE, 12, 3, 12, 3)
, ('floor_8',     'model',  'rcdate', FALSE, 12, 8, 12, 3)
, ('horizon_6',   'model',  'rcdate', FALSE, 12, 5, 6,  3)
, ('horizon_24',  'model',  'rcdate', FALSE, 12, 5, 24, 3)
, ('gap_1',       'model',  'rcdate', FALSE, 12, 5, 12, 2)
, ('gap_3',       'model',  'rcdate', FALSE, 12, 5, 12, 4)
, ('make_family', 'family', 'rcdate', FALSE, 12, 5, 12, 3)
) AS v (variant, grain, date_field, odi_only, base_w, floor_n, horizon, split_diff)
;


-- B) Panel at both grains. model is 'ALL' at the family grain.
CREATE OR REPLACE TABLE sens_panel AS
WITH monthly AS (
    SELECT make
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
span AS (
    SELECT make
    , family
    , MIN(month_num) AS first_m
    FROM monthly
    GROUP BY make
    , family
),
grid AS (
    SELECT make
    , family
    , UNNEST(generate_series(first_m, 2026 * 12 + 8)) AS month_num
    FROM span
),
filled AS (
    SELECT g.make
    , g.family
    , g.month_num
    , COALESCE(m.c, 0) AS c
    FROM grid g
    LEFT JOIN monthly m
    ON m.make = g.make
    AND m.family = g.family
    AND m.month_num = g.month_num
),
rolled AS (
    SELECT make
    , family
    , month_num
    , c
    , COALESCE(SUM(c) OVER (PARTITION BY make, family ORDER BY month_num ROWS BETWEEN 6 PRECEDING AND 1 PRECEDING), 0) AS t6
    , COALESCE(SUM(c) OVER (PARTITION BY make, family ORDER BY month_num ROWS BETWEEN 12 PRECEDING AND 1 PRECEDING), 0) AS t12
    , COALESCE(SUM(c) OVER (PARTITION BY make, family ORDER BY month_num ROWS BETWEEN 24 PRECEDING AND 1 PRECEDING), 0) AS t24
    FROM filled
)
SELECT 'model' AS grain
, make
, model
, family
, month_num
, month_start
, c
, t6
, t12
, t24
FROM cluster_month_panel
WHERE month_start >= DATE '2019-01-01'
UNION ALL
SELECT 'family' AS grain
, make
, 'ALL' AS model
, family
, month_num
, make_date(month_num // 12, month_num % 12 + 1, 1) AS month_start
, c
, t6
, t12
, t24
FROM rolled
WHERE month_num >= 2019 * 12
;


-- C) Recall dates that count under each variant.
CREATE OR REPLACE TABLE sens_recalls AS
WITH both_grains AS (
    SELECT 'model' AS grain
    , make
    , model
    , family
    , rcdate
    , odate
    , influenced_by
    FROM recall_events
    UNION ALL
    SELECT 'family' AS grain
    , make
    , 'ALL' AS model
    , family
    , rcdate
    , odate
    , influenced_by
    FROM recall_events
)
SELECT DISTINCT v.variant
, b.make
, b.model
, b.family
, CASE WHEN v.date_field = 'odate' THEN b.odate ELSE b.rcdate END AS event_date
FROM variants v
JOIN both_grains b
ON b.grain = v.grain
WHERE NOT v.odi_only
OR b.influenced_by = 'ODI'
;


-- D) Eligible cluster-months per variant, with the baseline count it uses.
CREATE OR REPLACE TABLE sens_elig AS
SELECT v.variant
, v.base_w
, v.horizon
, p.make
, p.model
, p.family
, p.month_num
, p.month_start
, p.c
, CASE v.base_w WHEN 6 THEN p.t6 WHEN 24 THEN p.t24 ELSE p.t12 END AS base_count
FROM variants v
JOIN sens_panel p
ON p.grain = v.grain
AND p.t12 >= v.floor_n
;


-- E) Critical counts per baseline window and count, p = 0.1%.
CREATE OR REPLACE TABLE sens_crit AS
WITH mus AS (
    SELECT DISTINCT base_w
    , base_count
    , 1.0 * base_count / base_w AS mu
    FROM sens_elig
),
ks AS (
    SELECT base_w
    , base_count
    , mu
    , UNNEST(generate_series(0, CAST(mu + 12 * sqrt(mu) + 30 AS INT))) AS k
    FROM mus
    WHERE base_count > 0
),
pm AS (
    SELECT base_w
    , base_count
    , k
    , exp(k * ln(mu) - mu - lgamma(k + 1)) AS pmf
    FROM ks
),
tails AS (
    SELECT base_w
    , base_count
    , k
    , SUM(pmf) OVER (PARTITION BY base_w, base_count ORDER BY k DESC) AS upper_tail
    FROM pm
)
SELECT base_w
, base_count
, MIN(k) AS crit
FROM tails
WHERE upper_tail <= 0.001
GROUP BY base_w
, base_count
UNION ALL
SELECT base_w
, base_count
, 1 AS crit
FROM mus
WHERE base_count = 0
;


-- F) Flags, episodes, scoring.
CREATE OR REPLACE TABLE sens_episodes_scored AS
WITH flags AS (
    SELECT e.variant
    , e.make
    , e.model
    , e.family
    , e.month_num
    , e.month_start
    , e.horizon
    FROM sens_elig e
    JOIN sens_crit k
    ON k.base_w = e.base_w
    AND k.base_count = e.base_count
    WHERE e.c >= k.crit
    AND e.c >= 1.5 * e.base_count / e.base_w
),
gaps AS (
    SELECT variant
    , make
    , model
    , family
    , month_num
    , month_start
    , horizon
    , month_num - LAG(month_num) OVER (PARTITION BY variant, make, model, family ORDER BY month_num) AS gap
    FROM flags
),
episodes AS (
    SELECT g.variant
    , g.make
    , g.model
    , g.family
    , g.month_start
    , g.horizon
    FROM gaps g
    JOIN variants v
    ON v.variant = g.variant
    WHERE (g.gap IS NULL OR g.gap >= v.split_diff)
    AND g.month_num + g.horizon <= 2026 * 12 + 8
),
first_recall AS (
    SELECT e.variant
    , e.make
    , e.model
    , e.family
    , e.month_start
    , MIN(x.event_date) AS first_date
    FROM episodes e
    LEFT JOIN sens_recalls x
    ON x.variant = e.variant
    AND x.make = e.make
    AND x.model = e.model
    AND x.family = e.family
    AND x.event_date >= e.month_start + INTERVAL 1 MONTH
    AND x.event_date < e.month_start + to_months(CAST(e.horizon + 1 AS INTEGER))
    GROUP BY e.variant
    , e.make
    , e.model
    , e.family
    , e.month_start
)
SELECT variant
, make
, model
, family
, month_start
, CASE WHEN first_date IS NULL THEN 0 ELSE 1 END AS hit
, date_diff('day', last_day(month_start), first_date) AS lead_days
FROM first_recall
;


-- G) Base rate per variant and family.
CREATE OR REPLACE TABLE sens_base_rate AS
WITH elig AS (
    SELECT variant
    , make
    , model
    , family
    , month_start
    , horizon
    FROM sens_elig
    WHERE month_num + horizon <= 2026 * 12 + 8
),
followed AS (
    SELECT DISTINCT e.variant
    , e.make
    , e.model
    , e.family
    , e.month_start
    FROM elig e
    JOIN sens_recalls x
    ON x.variant = e.variant
    AND x.make = e.make
    AND x.model = e.model
    AND x.family = e.family
    AND x.event_date >= e.month_start + INTERVAL 1 MONTH
    AND x.event_date < e.month_start + to_months(CAST(e.horizon + 1 AS INTEGER))
)
SELECT e.variant
, e.family
, COUNT(h.variant) * 1.0 / COUNT(*) AS base_rate
FROM elig e
LEFT JOIN followed h
ON h.variant = e.variant
AND h.make = e.make
AND h.model = e.model
AND h.family = e.family
AND h.month_start = e.month_start
GROUP BY e.variant
, e.family
;


-- H) Check: the primary row must match q4d.
-- Result: primary 1,525 episodes, 337 hits, lift 1.81 (matches q4d).
-- Sensitivities (from q4e_sensitivity.py), lift (precision): odate 2.49 (30.8%), odi_only 2.45 (6.5%),
--   base_6 1.36 (16.3%), base_24 1.81 (21.8%), floor_3 1.98 (21.1%), floor_8 1.67 (22.6%),
--   horizon_6 1.91 (13.5%), horizon_24 1.78 (34.5%), gap_1 1.89 (23.2%), gap_3 1.80 (21.9%),
--   make_family 1.35 (50.5%). Only odate passes every section 8 test.
SELECT s.variant
, COUNT(*) AS episodes
, SUM(s.hit) AS hits
, ROUND(SUM(s.hit) / SUM(b.base_rate), 2) AS lift
FROM sens_episodes_scored s
JOIN sens_base_rate b
ON b.variant = s.variant
AND b.family = s.family
WHERE s.variant = 'primary'
GROUP BY s.variant
;


-- I) Export for the bootstrap (data/processed, ignored by git).
COPY (
    SELECT s.variant
    , s.make
    , s.model
    , s.family
    , s.month_start
    , s.hit
    , s.lead_days
    , b.base_rate
    FROM sens_episodes_scored s
    JOIN sens_base_rate b
    ON b.variant = s.variant
    AND b.family = s.family
    ORDER BY s.variant
    , s.make
    , s.model
    , s.family
    , s.month_start
)
TO 'data/processed/q4e_episodes.csv' (HEADER)
;
