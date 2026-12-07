--============================================================
--Project: 10_NHTSA_early_warning
--File name: q3_event_dates.sql
-- Table(s): complaints, recalls, c_scope (from q2c)
-- Tables created here: none
-- Business question: Which complaint date and which recall date
--                    should define an event in the spike analysis?
--Purpose: Profile LDATE vs DATEA on complaints and RCDATE, ODATE
--         and DATEA on recalls, plus recall initiator counts.
--Author: J.Glenn (queries run with Claude, 2026-12-06)
--============================================================

-- A) Complaints in scope: how often does DATEA (date added to file) differ from LDATE (date received)?
-- Result: 1,374,480 of 1,377,067 are same-day (99.8%). 2,571 have DATEA after LDATE (median 2 days,
-- p90 15, max 346); 16 have DATEA before LDATE. YYYYMM differs on 541 rows (0.04%).
SELECT COUNT(*) AS n
, SUM(CASE WHEN c.DATEA = c.LDATE THEN 1 ELSE 0 END) AS same_day
, SUM(CASE WHEN c.DATEA > c.LDATE THEN 1 ELSE 0 END) AS datea_after
, SUM(CASE WHEN c.DATEA < c.LDATE THEN 1 ELSE 0 END) AS datea_before
, SUM(CASE WHEN SUBSTR(c.DATEA, 1, 6) <> SUBSTR(c.LDATE, 1, 6) THEN 1 ELSE 0 END) AS month_differs
FROM c_scope s
JOIN complaints c
ON s.CMPLID = c.CMPLID
;

-- A2) Where do the 212,864 LDATE <> DATEA rows in the README sit?
-- Result: 210,033 are received before 2010; 2,831 are in the window (0.19% of 1,511,009).
SELECT CASE WHEN LDATE < '20100101' THEN 'before 2010'
            WHEN LDATE <= '20261028' THEN 'in window'
            END AS part
, COUNT(*) AS n
, SUM(CASE WHEN LDATE <> DATEA THEN 1 ELSE 0 END) AS differ
FROM complaints
GROUP BY 1
ORDER BY 1
;

-- B) Complaints in scope: gap between incident (FAILDATE) and received (LDATE)
-- Result: 0 blank or unparseable FAILDATE in scope. 11 incidents dated after receipt.
-- 179,165 (13.0%) were received more than a year after the incident.
WITH dates AS (
    SELECT TRY_STRPTIME(c.FAILDATE, '%Y%m%d')::DATE AS fd
    , TRY_STRPTIME(c.LDATE, '%Y%m%d')::DATE AS ld
    FROM c_scope s
    JOIN complaints c
    ON s.CMPLID = c.CMPLID
)
SELECT COUNT(*) AS n
, SUM(CASE WHEN fd IS NULL THEN 1 ELSE 0 END) AS failure_missing
, SUM(CASE WHEN fd > ld THEN 1 ELSE 0 END) AS failure_after_received
, SUM(CASE WHEN DATE_DIFF('day', fd, ld) > 365 THEN 1 ELSE 0 END) AS received_gt_1yr_after
FROM dates
;

-- C) Recalls (V): is each date constant within a campaign?
-- Result: 0 of 13,731 campaigns have more than one RCDATE, ODATE or DATEA.
WITH camp_dates AS (
    SELECT CAMPNO
    , COUNT(DISTINCT RCDATE) AS n_rc
    , COUNT(DISTINCT ODATE) AS n_od
    , COUNT(DISTINCT DATEA) AS n_da
    FROM recalls
    WHERE RCLTYPECD = 'V'
    GROUP BY CAMPNO
)
SELECT COUNT(*) AS campaigns
, SUM(CASE WHEN n_rc > 1 THEN 1 ELSE 0 END) AS multi_rcdate
, SUM(CASE WHEN n_od > 1 THEN 1 ELSE 0 END) AS multi_odate
, SUM(CASE WHEN n_da > 1 THEN 1 ELSE 0 END) AS multi_datea
FROM camp_dates
;

-- D) Recalls (V), one row per campaign: how far apart are the three recall dates?
-- RCDATE = Part 573 report received; ODATE = manufacturer notified owners; DATEA = record created.
-- Result: ODATE missing on 295 campaigns and earlier than RCDATE on 494. Median ODATE is 40 days
-- after RCDATE (p90 106). DATEA is a median 1 day after RCDATE (p90 5), earlier on 141 campaigns.
WITH camp AS (
    SELECT CAMPNO
    , TRY_STRPTIME(MIN(RCDATE), '%Y%m%d')::DATE AS rd
    , TRY_STRPTIME(MIN(NULLIF(TRIM(ODATE), '')), '%Y%m%d')::DATE AS od
    , TRY_STRPTIME(MIN(DATEA), '%Y%m%d')::DATE AS da
    FROM recalls
    WHERE RCLTYPECD = 'V'
    GROUP BY CAMPNO
)
SELECT COUNT(*) AS campaigns
, SUM(CASE WHEN od IS NULL THEN 1 ELSE 0 END) AS odate_missing
, SUM(CASE WHEN od < rd THEN 1 ELSE 0 END) AS odate_before_rcdate
, MEDIAN(DATE_DIFF('day', rd, od)) AS median_od_minus_rc
, QUANTILE_CONT(DATE_DIFF('day', rd, od), 0.9) AS p90_od_minus_rc
, MEDIAN(DATE_DIFF('day', rd, da)) AS median_datea_minus_rc
, SUM(CASE WHEN da < rd THEN 1 ELSE 0 END) AS datea_before_rcdate
FROM camp
;

-- E) Recalls (V): who initiated the campaign?
-- Result: MFR 12,269 (89.4%), ODI 1,353 (9.9%), OVSC 109 (0.8%).
SELECT INFLUENCED_BY
, COUNT(DISTINCT CAMPNO) AS campaigns
FROM recalls
WHERE RCLTYPECD = 'V'
GROUP BY INFLUENCED_BY
ORDER BY campaigns DESC
;
