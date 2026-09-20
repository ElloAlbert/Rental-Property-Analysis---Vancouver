-- ================================================================
-- SQL FUNCTIONS & JOINS REFERENCE
-- Vancouver Building #1 Rental Portfolio (2019-2025)
-- ================================================================
-- Assumes rent_roll_clean already exists (see Setup / CREATE VIEW
-- in the main queries file). This reference adds one small lookup
-- table, unit_type_reference, purely to demonstrate joins -- it is
-- not part of the raw rent-roll data itself.
--
-- Syntax below is MySQL-flavored. Notes call out where SQLite,
-- PostgreSQL, or SQL Server differ.
-- ================================================================


-- ================================================================
-- SECTION 1: AGGREGATE FUNCTIONS
-- ================================================================

-- Total occupied unit-months and average rent across the whole portfolio
SELECT
    COUNT(*)              AS occupied_unit_months,
    ROUND(AVG(rent), 2)   AS avg_rent,
    MIN(rent)             AS min_rent,
    MAX(rent)             AS max_rent
FROM rent_roll_clean
WHERE vacant_flag = 0;

-- Total rent actually collected across the full 7-year period
SELECT SUM(rent) AS total_rent_charged
FROM rent_roll_clean
WHERE vacant_flag = 0 AND rent_paid = 'Yes';


-- ================================================================
-- SECTION 2: GROUP BY / HAVING
-- ================================================================
-- GROUP BY collapses rows into categories; HAVING filters on the
-- aggregated result (WHERE can't filter on an aggregate directly).

-- Average rent per unit type
SELECT
    unit_type,
    COUNT(*)             AS unit_months,
    ROUND(AVG(rent), 2)  AS avg_rent
FROM rent_roll_clean
WHERE vacant_flag = 0
GROUP BY unit_type
ORDER BY avg_rent DESC;

-- Only unit types with a meaningful sample size (HAVING filters the group, not the row)
SELECT
    unit_type,
    COUNT(*)             AS unit_months,
    ROUND(AVG(rent), 2)  AS avg_rent
FROM rent_roll_clean
WHERE vacant_flag = 0
GROUP BY unit_type
HAVING COUNT(*) >= 100
ORDER BY avg_rent DESC;


-- ================================================================
-- SECTION 3: STRING FUNCTIONS
-- ================================================================

-- UPPER / LOWER -- already used in the cleaning view (rent_paid normalization)
SELECT DISTINCT UPPER(unit_type) AS unit_type_upper
FROM rent_roll_clean;

-- CONCAT -- build a readable label from multiple columns
SELECT
    CONCAT('Unit ', unit_number, ' (', unit_type, ')') AS unit_label,
    rent
FROM rent_roll_clean
LIMIT 10;

-- TRIM -- already used in the cleaning view to strip whitespace from rent_paid
-- before comparing it ('  Yes ' -> 'Yes')

-- SUBSTRING / LEFT -- pull a fixed-length piece out of a string (e.g. month abbreviation)
SELECT
    month_name,
    LEFT(month_name, 3) AS month_abbr
FROM rent_roll_clean
LIMIT 5;


-- ================================================================
-- SECTION 4: DATE FUNCTIONS
-- ================================================================

-- EXTRACT / MONTH -- pull date parts out for grouping (snapshot_date is
-- already a proper DATE column from the cleaning view)
SELECT
    EXTRACT(MONTH FROM snapshot_date) AS calendar_month,
    COUNT(*)                          AS unit_months
FROM rent_roll_clean
GROUP BY EXTRACT(MONTH FROM snapshot_date)
ORDER BY calendar_month;

-- DATEDIFF -- move_in/move_out are stored as text (YYYY-MM-DD), so they need
-- STR_TO_DATE first. Example: how many days into their tenancy was a unit
-- when this snapshot was taken?
SELECT
    unit_number,
    move_in,
    DATEDIFF(snapshot_date, STR_TO_DATE(move_in, '%Y-%m-%d')) AS days_since_move_in
FROM rent_roll_clean
WHERE move_in IS NOT NULL
LIMIT 10;


-- ================================================================
-- SECTION 5: CASE WHEN (conditional logic)
-- ================================================================
-- Same technique already used twice in the cleaning view (unit_type and
-- rent_paid standardization). Here's a fresh example: bucket rent into
-- pricing tiers on the fly.

SELECT
    unit_number,
    rent,
    CASE
        WHEN rent < 1000  THEN 'Budget'
        WHEN rent < 1500  THEN 'Mid-range'
        WHEN rent < 2000  THEN 'Premium'
        ELSE 'Luxury'
    END AS rent_tier
FROM rent_roll_clean
WHERE vacant_flag = 0;


-- ================================================================
-- SECTION 6: NULL HANDLING
-- ================================================================

-- COALESCE -- substitute a default when rent_paid is missing (e.g. vacant months)
SELECT
    unit_number,
    COALESCE(rent_paid, 'N/A - Vacant') AS rent_paid_display
FROM rent_roll_clean;

-- IS NULL -- count how many rows have no balance recorded
SELECT COUNT(*) AS missing_balance
FROM rent_roll_clean
WHERE balance IS NULL;


-- ================================================================
-- SECTION 7: SUBQUERIES & CTEs
-- ================================================================

-- Subquery: units currently renting above the portfolio-wide average
SELECT unit_number, unit_type, rent
FROM rent_roll_clean
WHERE vacant_flag = 0
  AND rent > (SELECT AVG(rent) FROM rent_roll_clean WHERE vacant_flag = 0);

-- CTE (WITH clause): same idea, but more readable, compared against each
-- unit TYPE's own average rather than the whole portfolio's
WITH type_avg AS (
    SELECT unit_type, AVG(rent) AS avg_rent
    FROM rent_roll_clean
    WHERE vacant_flag = 0
    GROUP BY unit_type
)
SELECT r.unit_number, r.unit_type, r.rent, t.avg_rent
FROM rent_roll_clean r
JOIN type_avg t ON r.unit_type = t.unit_type
WHERE r.vacant_flag = 0 AND r.rent > t.avg_rent;


-- ================================================================
-- SECTION 8: WINDOW FUNCTIONS
-- ================================================================
-- Unlike GROUP BY, window functions keep every row while adding
-- calculated context from a group of related rows ("window").

-- RANK each unit's rent within its own unit type
SELECT
    unit_number,
    unit_type,
    rent,
    RANK() OVER (PARTITION BY unit_type ORDER BY rent DESC) AS rent_rank_in_type
FROM rent_roll_clean
WHERE vacant_flag = 0;

-- (A LAG()-based year-over-year rent growth query, combined with a CTE,
-- is another common window function example -- planned for a future
-- update to the main queries file.)


-- ================================================================
-- SECTION 9: JOINS
-- ================================================================
-- rent_roll_clean alone is a flat table, so a small lookup table is
-- created here purely to demonstrate joins meaningfully: mapping each
-- cleaned unit_type to a bedroom count and category.

CREATE TABLE unit_type_reference (
    unit_type VARCHAR(50) PRIMARY KEY,
    bedrooms  INT,
    category  VARCHAR(20)
);

INSERT INTO unit_type_reference (unit_type, bedrooms, category) VALUES
    ('Small bachelor', 0, 'Studio'),
    ('Bachelor',        0, 'Studio'),
    ('Large bachelor',  0, 'Studio'),
    ('Small 1 bed',     1, 'One Bedroom'),
    ('1 Bed',           1, 'One Bedroom'),
    ('Large 1 bed',     1, 'One Bedroom'),
    ('2 Bed',           2, 'Two Bedroom');

-- ---------------- INNER JOIN ----------------
-- Only rows with a match on BOTH sides. A unit_type not in the lookup
-- (e.g. a future new category, or a data-entry typo) is silently dropped.
SELECT r.unit_number, r.unit_type, u.bedrooms, u.category, r.rent
FROM rent_roll_clean r
INNER JOIN unit_type_reference u ON r.unit_type = u.unit_type
WHERE r.vacant_flag = 0;

-- ---------------- LEFT JOIN ----------------
-- Keeps every rent_roll_clean row regardless of match; an unmapped
-- unit_type gets NULL for bedrooms/category instead of disappearing.
-- Useful as a data-quality check: any NULLs here mean a unit_type
-- slipped through the cleaning view that this lookup doesn't know about.
SELECT r.unit_number, r.unit_type, u.bedrooms, u.category, r.rent
FROM rent_roll_clean r
LEFT JOIN unit_type_reference u ON r.unit_type = u.unit_type
WHERE r.vacant_flag = 0;

-- Anti-join pattern: unit types that exist in the data but have NO match
-- in the reference table at all (the actual "find what's missing" query)
SELECT DISTINCT r.unit_type
FROM rent_roll_clean r
LEFT JOIN unit_type_reference u ON r.unit_type = u.unit_type
WHERE u.unit_type IS NULL;

-- ---------------- RIGHT JOIN ----------------
-- Mirror of LEFT JOIN: keeps every row from unit_type_reference, even a
-- category with zero actual units that month. Example: which defined
-- unit types had NO occupied units in January 2020?
SELECT u.unit_type, u.category, r.unit_number
FROM rent_roll_clean r
RIGHT JOIN unit_type_reference u
    ON r.unit_type = u.unit_type
    AND r.snapshot_date = '2020-01-01'
    AND r.vacant_flag = 0;

-- ---------------- FULL OUTER JOIN ----------------
-- Not supported in MySQL -- emulate with LEFT JOIN UNION RIGHT JOIN.
-- Keeps unmatched rows from BOTH sides at once.
SELECT r.unit_type AS data_unit_type, u.unit_type AS reference_unit_type
FROM rent_roll_clean r
LEFT JOIN unit_type_reference u ON r.unit_type = u.unit_type
UNION
SELECT r.unit_type AS data_unit_type, u.unit_type AS reference_unit_type
FROM rent_roll_clean r
RIGHT JOIN unit_type_reference u ON r.unit_type = u.unit_type;

-- ---------------- CROSS JOIN ----------------
-- Every row from the left paired with every row from the right (cartesian
-- product) -- no ON condition. Generates a complete "every unit type x
-- every year" grid, which can then be LEFT JOINed against actual data
-- to spot year/type combinations with zero occupied units on record.
SELECT y.yr, u.unit_type
FROM (SELECT DISTINCT yr FROM rent_roll_clean) y
CROSS JOIN unit_type_reference u
ORDER BY y.yr, u.unit_type;

-- ---------------- SELF JOIN ----------------
-- Joins rent_roll_clean to itself to compare each unit's rent against
-- its OWN rent 12 months earlier (a row-level alternative to using
-- the LAG() window function for the same question).
SELECT
    curr.unit_number,
    curr.snapshot_date  AS current_month,
    curr.rent           AS current_rent,
    prior.snapshot_date AS same_month_last_year,
    prior.rent          AS rent_last_year,
    curr.rent - prior.rent AS rent_change
FROM rent_roll_clean curr
INNER JOIN rent_roll_clean prior
    ON curr.unit_number = prior.unit_number
    AND curr.yr = prior.yr + 1
    AND curr.month_num = prior.month_num
WHERE curr.vacant_flag = 0 AND prior.vacant_flag = 0;


-- ================================================================
-- QUICK REFERENCE: WHEN TO USE WHICH JOIN
-- ================================================================
-- INNER JOIN  : only rows that match in both tables (most common default)
-- LEFT JOIN   : keep everything from the main/left table, matched or not
--               -- pairs with "WHERE right.col IS NULL" for an anti-join
--               -- (find what's missing a match)
-- RIGHT JOIN  : keep everything from the lookup/right table, matched or not
-- FULL OUTER  : keep everything from both, matched or not
-- CROSS JOIN  : every combination of both tables (no matching condition)
-- SELF JOIN   : a table joined to itself, to compare rows against each other
