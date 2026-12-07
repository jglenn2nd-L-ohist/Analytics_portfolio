--============================================================
--Project: 10_NHTSA_early_warning
--File name: q2c_scope_and_sparsity.sql
-- Table(s): complaints, recalls, label_crosswalk, unmatched_families (from q2)
-- Tables created here: none (macro and two views)
-- Business question: Which grain has enough complaints per cell to
--                    support spike detection?
--Purpose: Define the in-scope complaint and recall sets with the
--         agreed rules, then profile cell sparsity at four grains.
--Author: J.Glenn (queries run with Claude, 2026-12-06)
--============================================================

-- Make-name standardization: UPPER(TRIM()), plus Mercedes spellings -> MERCEDES-BENZ.
-- Thomas Built, MERCEDES-MAYBACH and MERCEDES ROYALE are left as they are.
CREATE OR REPLACE MACRO make_norm(m) AS
    CASE WHEN upper(trim(m)) IN ('MERCEDES BENZ', 'MERCEDES-BENZ', 'MERCEDES') THEN 'MERCEDES-BENZ'
         ELSE upper(trim(m)) END;

-- In-scope complaints: vehicle type, LDATE window, matched component families,
-- known make. Reconciliation: 1,487,417 V in window - 3,548 unknown/NULL make
-- - 18 NULL component - 106,138 EXCLUDED family - 646 complaint-only families = 1,377,067
CREATE OR REPLACE VIEW c_scope AS
SELECT c.CMPLID
, make_norm(c.MAKETXT) AS make
, upper(trim(c.MODELTXT)) AS model
, c.YEARTXT
, c.LDATE
, l.family
, substr(c.LDATE, 1, 6) AS ym
FROM complaints c
JOIN label_crosswalk l 
ON split_part(c.COMPDESC, ':', 1) = l.label
WHERE c.PROD_TYPE = 'V' AND c.LDATE BETWEEN '20100101' AND '20261028'
  AND l.family <> 'EXCLUDED' AND l.family NOT IN (SELECT family FROM unmatched_families)
  AND c.MAKETXT IS NOT NULL
  AND make_norm(c.MAKETXT) NOT IN ('UNKNOWN', 'UNKNOWN MANUFACTURER', '');

-- In-scope recalls: vehicle type, matched families. 220,135 rows / 13,713 campaigns.
CREATE OR REPLACE VIEW r_scope AS
SELECT r.RECORD_ID
, r.CAMPNO
, make_norm(r.MAKETXT) AS make
, upper(trim(r.MODELTXT)) AS model
, r.YEARTXT, r.RCDATE, l.family
FROM recalls r
JOIN label_crosswalk l 
ON split_part(r.COMPNAME, ':', 1) = l.label
WHERE r.RCLTYPECD = 'V' AND l.family <> 'EXCLUDED'
  AND l.family NOT IN (SELECT family FROM unmatched_families);

-- A) Complaints and recall campaigns per family (thin families: low campaign counts)
-- Result: TRACTION CONTROL SYSTEM 8, INTERIOR LIGHTING 10, COMMUNICATION 11, LANE DEPARTURE 15,
-- CHILD SEAT 32 campaigns.
WITH c AS (
  SELECT family
  , COUNT(*) complaints 
  FROM c_scope 
  GROUP BY 1
),
  r AS (
    SELECT family
    , COUNT(DISTINCT campno) campaigns 
    FROM r_scope 
    GROUP BY 1
)
SELECT COALESCE(c.family, r.family) AS fam
, c.complaints
, r.campaigns
FROM c 
FULL OUTER JOIN r 
ON c.family = r.family
ORDER BY r.campaigns
;

-- B) Cell sparsity at make x model x family x month (swap the grouping key for other grains)
-- Result: 471,553 non-empty cells; median 1; 57.7% of cells hold one complaint; only 54.6%
-- of complaints sit in cells with 5+. make x family x month: median 3, 90.1% in cells 5+.
WITH cells AS (
  SELECT make
  , model
  , family
  , ym
  , COUNT(*) n 
  FROM c_scope 
  GROUP BY ALL
),
tot AS (
  SELECT SUM(n) t 
  FROM cells
)
SELECT COUNT(*) AS nonempty_cells
, MEDIAN(n) AS median_count
, ROUND(100.0 * SUM(CASE WHEN n = 1 THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_cells_n1
, ROUND(100.0 * SUM(CASE WHEN n >= 5 THEN n ELSE 0 END) / (SELECT t FROM tot), 1) AS pct_complaints_in_cells_ge5
FROM cells
;

-- C) Series size (make x model x family over the whole window)
-- Result: 2,244 series have 100+ complaints and 24+ active months and hold 79.5% of complaints.
-- Caution: choosing series by full-window totals looks ahead (recalled series get a complaint
-- surge), which inflates hit rates. The eligibility floor must use trailing baseline counts.
WITH s AS (
  SELECT make
  , model
  , family
  , COUNT(*) n
  , COUNT(DISTINCT ym) active_months
  FROM c_scope 
  GROUP BY ALL
)
SELECT COUNT(*) AS series
, SUM(n) AS complaints
FROM s 
WHERE n >= 100 AND active_months >= 24
;

-- D) Do recall model names match complaint model names (exact, after UPPER/TRIM)?
-- Result: 90-100% of recall campaigns by make find an exact model match; BMW 90.1%,
-- MERCEDES-BENZ 91.9%, FORD 97.2%. Mismatches are mostly commercial or niche variants.
WITH rp AS (
  SELECT make
  , model
  , COUNT(DISTINCT campno) camps 
  FROM r_scope 
  GROUP BY 1, 2
),
  cp AS (
    SELECT DISTINCT make
    , model 
    FROM c_scope
)
SELECT rp.make
, ROUND(100.0 * SUM(CASE WHEN cp.model IS NOT NULL THEN camps ELSE 0 END) / SUM(camps), 1) AS pct_campaigns_model_found
FROM rp 
LEFT JOIN cp 
ON rp.make = cp.make AND rp.model = cp.model
GROUP BY 1 
ORDER BY SUM(camps) DESC
;
