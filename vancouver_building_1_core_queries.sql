/* =========================================================================
   VANCOUVER BUILDING #1 RENTAL PORTFOLIO — TIER 1 CORE SQL QUERIES
   MySQL syntax. Data: monthly panel, 45 units x 84 months (Jan 2019-Dec 2025)

   These 9 queries use only: GROUP BY, WHERE, CASE WHEN, and basic
   aggregates (COUNT/SUM/AVG). No CTEs, window functions, or joins —
   this is the set to know cold before posting anything more advanced.
   ========================================================================= */


USE vancouver_building_1;


/* -------------------------------------------------------------------------
   STEP 0: DATA CLEANING VIEW
   Fixes two known issues: unit_type codes ('1'/'2' -> '1 Bed'/'2 Bed')
   and rent_paid typos/blanks ('Noo' -> 'No', blank -> NULL).
   ------------------------------------------------------------------------- */
CREATE OR REPLACE VIEW rent_roll_clean AS
SELECT
    unit_number,
    rent,
    CASE
        WHEN unit_type = '1' THEN '1 Bed'
        WHEN unit_type = '2' THEN '2 Bed'
        ELSE unit_type
    END AS unit_type,
    CASE
        WHEN TRIM(LOWER(rent_paid)) = 'yes' THEN 'Yes'
        WHEN TRIM(LOWER(rent_paid)) IN ('no', 'noo') THEN 'No'
        ELSE NULL
    END AS rent_paid,
    balance,
    late,
    nsf,
    ten_day,
    move_in,
    move_out,
    yr,
    month_name,
    month_num,
    vacant_flag,
    -- MySQL date-building (Postgres MAKE_DATE equivalent):
    STR_TO_DATE(CONCAT(yr, '-', LPAD(month_num, 2, '0'), '-01'), '%Y-%m-%d') AS snapshot_date
FROM master;


/* -------------------------------------------------------------------------
   1. VACANCY RATE BY MONTH
   Business question: Out of all units, what % were empty each month?
   ------------------------------------------------------------------------- */
SELECT
    snapshot_date,
    COUNT(*) AS total_units,
    SUM(vacant_flag) AS vacant_units,
    ROUND(100.0 * SUM(vacant_flag) / COUNT(*), 2) AS vacancy_rate_pct
FROM rent_roll_clean
GROUP BY snapshot_date
ORDER BY snapshot_date;


/* -------------------------------------------------------------------------
   2. VACANCY RATE BY UNIT TYPE
   Business question: Which unit types sit empty most often?
   ------------------------------------------------------------------------- */
SELECT
    unit_type,
    COUNT(*) AS unit_months,
    SUM(vacant_flag) AS vacant_months,
    ROUND(100.0 * SUM(vacant_flag) / COUNT(*), 2) AS vacancy_rate_pct
FROM rent_roll_clean
GROUP BY unit_type
ORDER BY vacancy_rate_pct DESC;


/* -------------------------------------------------------------------------
   3. VACANCY RATE BY UNIT TYPE, OVER TIME
   Business question: Has vacancy for a given unit type gotten better
   or worse year to year?
   ------------------------------------------------------------------------- */
SELECT
    yr,
    unit_type,
    ROUND(100.0 * SUM(vacant_flag) / COUNT(*), 2) AS vacancy_rate_pct
FROM rent_roll_clean
GROUP BY yr, unit_type
ORDER BY yr, unit_type;


/* -------------------------------------------------------------------------
   5. AVERAGE RENT BY UNIT TYPE, BY YEAR
   Business question: What was the average rent for each unit type,
   each year?
   ------------------------------------------------------------------------- */
SELECT
    yr,
    unit_type,
    ROUND(AVG(rent), 2) AS avg_rent,
    ROUND(MIN(rent), 2) AS min_rent,
    ROUND(MAX(rent), 2) AS max_rent
FROM rent_roll_clean
WHERE vacant_flag = 0
GROUP BY unit_type, yr
ORDER BY unit_type, yr;


/* -------------------------------------------------------------------------
   7. LATE PAYMENTS, NSFs, AND 10-DAY NOTICES PER MONTH
   Business question: How many late payments / bounced checks / 10-day
   notices happened each month?
   Note: rewritten from FILTER (Postgres-only) to CASE WHEN, which works
   the same way in MySQL.
   ------------------------------------------------------------------------- */
SELECT
    snapshot_date,
    SUM(CASE WHEN late = 'Yes' THEN 1 ELSE 0 END) AS late_count,
    SUM(CASE WHEN nsf = 'Yes' THEN 1 ELSE 0 END) AS nsf_count,
    SUM(CASE WHEN ten_day = 'Yes' THEN 1 ELSE 0 END) AS ten_day_count
FROM rent_roll_clean
GROUP BY snapshot_date
ORDER BY snapshot_date;


/* -------------------------------------------------------------------------
   8. RENT COLLECTION RATE PER MONTH
   Business question: Of the occupied units, what % actually paid rent?
   ------------------------------------------------------------------------- */
SELECT
    snapshot_date,
    SUM(CASE WHEN vacant_flag = 0 THEN 1 ELSE 0 END) AS occupied_units,
    SUM(CASE WHEN vacant_flag = 0 AND rent_paid = 'Yes' THEN 1 ELSE 0 END) AS paid_units,
    ROUND(100.0 * SUM(CASE WHEN vacant_flag = 0 AND rent_paid = 'Yes' THEN 1 ELSE 0 END)
          / NULLIF(SUM(CASE WHEN vacant_flag = 0 THEN 1 ELSE 0 END), 0), 2) AS collection_rate_pct
FROM rent_roll_clean
GROUP BY snapshot_date
ORDER BY snapshot_date;


/* -------------------------------------------------------------------------
   9. ARREARS — UNITS CARRYING A BALANCE, BY MONTH
   Business question: How many units owe money right now, and how much
   in total?
   ------------------------------------------------------------------------- */
SELECT
    snapshot_date,
    SUM(CASE WHEN balance > 0 THEN 1 ELSE 0 END) AS units_in_arrears,
    ROUND(SUM(CASE WHEN balance > 0 THEN balance ELSE 0 END), 2) AS total_arrears_amount,
    ROUND(AVG(CASE WHEN balance > 0 THEN balance END), 2) AS avg_arrears_per_unit
FROM rent_roll_clean
GROUP BY snapshot_date
ORDER BY snapshot_date;


/* -------------------------------------------------------------------------
   14. GROSS POTENTIAL RENT vs. ACTUAL COLLECTED (REVENUE LEAKAGE)
   Business question: If every unit were full and every tenant paid in
   full, how much would we have made -- and how far short did we fall?
   This is the strongest "so what" query in the set -- lead with this one.
   ------------------------------------------------------------------------- */
SELECT
    snapshot_date,
    ROUND(SUM(rent), 2) AS gross_potential_rent,
    ROUND(SUM(CASE WHEN vacant_flag = 0 AND rent_paid = 'Yes' THEN rent ELSE 0 END), 2) AS actual_rent_collected,
    ROUND(SUM(rent) - SUM(CASE WHEN vacant_flag = 0 AND rent_paid = 'Yes' THEN rent ELSE 0 END), 2) AS revenue_leakage
FROM rent_roll_clean
GROUP BY snapshot_date
ORDER BY snapshot_date;


/* -------------------------------------------------------------------------
   16. LATE PAYMENT vs. NSF CROSS-TAB
   Business question: Do tenants who pay late also tend to bounce checks?
   Note: this gives counts only, not a true correlation coefficient --
   that would need Excel's CORREL() function.
   ------------------------------------------------------------------------- */
SELECT
    late,
    nsf,
    COUNT(*) AS occurrences
FROM rent_roll_clean
WHERE late IS NOT NULL AND nsf IS NOT NULL
GROUP BY late, nsf
ORDER BY late, nsf;


/* =========================================================================
   NOT INCLUDED HERE -- SAVE FOR LATER

   Tier 2 (post in a few weeks -- adds HAVING, date functions, DISTINCT):
     Query 4  - Loss of rent from vacant suites (needs a type-average lookup)
     Query 10 - Top units by cumulative arrears (HAVING)
     Query 11 - Move-ins/move-outs per month (date truncation)
     Query 15 - Seasonality of move-outs (date functions + DISTINCT)

   Tier 3 (post once comfortable with CTEs/window functions):
     Query 6  - Year-over-year rent growth (CTE + LAG window function)
     Query 12 - Tenant turnover rate (two CTEs joined together)
     Query 13 - Average tenancy length (EXTRACT + DISTINCT)
   ========================================================================= */
