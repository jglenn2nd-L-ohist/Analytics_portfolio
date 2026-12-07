--============================================================
--Project: 10_NHTSA_early_warning
--File name: q2b_make_names_windowed.sql
-- Table(s): complaints, recalls
-- Business question: Are make names spelled consistently across
--                    complaints and recalls, and do the differences
--                    matter for a make-level analysis?
--Purpose: Compare MAKETXT across the two tables, windowed to LDATE
--         2010-01-01..2026-10-28 and vehicle scope (V).
--Author: J.Glenn (queries run with Claude, 2026-12-06)
--============================================================

-- Shared CTEs used below: makes_c (complaints, in window) and makes_r (recalls)
-- 1) Top 20 each side, side by side. NULL = not in that table's top 20 (not "absent").
WITH makes_c AS (
    SELECT maketxt
    , COUNT(*) AS incidents
    FROM complaints
    WHERE PROD_TYPE = 'V' AND LDATE BETWEEN '20100101' AND '20261028'
    GROUP BY maketxt 
    ORDER BY incidents DESC 
    LIMIT 20
),
makes_r AS (
    SELECT maketxt
    , COUNT(DISTINCT campno) AS campaigns
    FROM recalls
    WHERE RCLTYPECD = 'V'
    GROUP BY maketxt 
    ORDER BY campaigns DESC 
    LIMIT 20
)
SELECT c.maketxt AS comp_makes
, c.incidents
, r.maketxt AS rec_makes
, r.campaigns
FROM makes_c c 
FULL OUTER JOIN makes_r r 
ON c.maketxt = r.maketxt
ORDER BY COALESCE(c.incidents, 0) DESC
, COALESCE(r.campaigns, 0) DESC;

-- 2) Share of volume in makes that appear on only one side.
-- Result: complaint-only 320 names / 5,099 complaints (0.34%); recall-only 547 names / 1,706 of
-- 16,074 make-campaign pairs (10.6%, bus/fire/ambulance/body builders with no complaint stream).
-- Note: campaigns summed by make double count (16,074 pairs vs 13,731 distinct campaigns).
WITH makes_c AS (
    SELECT maketxt
    , COUNT(*) AS incidents
    FROM complaints
    WHERE PROD_TYPE = 'V' AND LDATE BETWEEN '20100101' AND '20261028'
    GROUP BY maketxt
),
makes_r AS (
    SELECT maketxt
    , COUNT(DISTINCT campno) AS campaigns
    FROM recalls 
    WHERE RCLTYPECD = 'V' 
    GROUP BY maketxt
)
SELECT 
    CASE WHEN r.maketxt IS NULL THEN 'complaint_only'
         WHEN c.maketxt IS NULL THEN 'recall_only' ELSE 'both' 
         END AS side
,   COUNT(*) AS n_makes, SUM(c.incidents) AS incidents
,   SUM(r.campaigns) AS campaigns
FROM makes_c c 
FULL OUTER JOIN makes_r r 
ON c.maketxt = r.maketxt
GROUP BY 1 
ORDER BY 1
;

-- 3) Spelling variants hiding behind punctuation, spaces and case: group names by a
--    stripped uppercase key and list keys with more than one spelling.
-- Result: Mercedes-Benz has 4 spellings (MERCEDES-BENZ 18,696 / 514; MERCEDES BENZ 9,431 / 34;
-- MERCEDES-BENz 10 / 2; MERCEDES 7). Others are small RV/trailer/body-builder makes.
WITH c AS (
    SELECT maketxt, COUNT(*) incidents 
    FROM complaints
    WHERE PROD_TYPE='V' AND LDATE BETWEEN '20100101' AND '20261028' 
    GROUP BY 1
),
    r AS (
        SELECT maketxt, COUNT(DISTINCT campno) campaigns 
        FROM recalls 
        WHERE RCLTYPECD='V' 
        GROUP BY 1
),
    allm AS (
        SELECT COALESCE(c.maketxt, r.maketxt) maketxt
        , c.incidents
        , r.campaigns
        FROM c 
        FULL OUTER JOIN r 
        ON c.maketxt = r.maketxt
),
    keyed AS (
        SELECT *
        , regexp_replace(upper(maketxt), '[^A-Z0-9]', '', 'g') AS k 
        FROM allm
)
SELECT k
, maketxt
, incidents
, campaigns
FROM keyed
WHERE k IN (SELECT k FROM keyed GROUP BY k HAVING COUNT(*) > 1)
ORDER BY k
, COALESCE(incidents, 0) DESC
;

-- 4) Every name starting with a major make's stem (prefix match). Read by eye; do NOT
--    normalize by prefix (BLUECAR is not BLUE BIRD; FORETRAVEL is not FOREST RIVER).
-- Example for Mercedes:
SELECT maketxt
, COUNT(*) AS incidents
FROM complaints
WHERE PROD_TYPE='V' AND LDATE BETWEEN '20100101' AND '20261028' AND maketxt LIKE 'MERC%'
GROUP BY 1 
ORDER BY 2 DESC
;
