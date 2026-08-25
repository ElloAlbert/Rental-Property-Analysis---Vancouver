# Vancouver Building #1 Rental Portfolio — SQL Analysis

Multi-year (2019–2025) rental operations analysis for a 45-unit residential building in Metro Vancouver, BC. Built on top of a monthly rent-roll dataset (unit-level rent, payment status, late/NSF/10-day notices, balances, and move-in/move-out activity).

**Tools used:** MySQL · Excel · Tableau · Power BI

**Data cleaning:** Two categorical fields required standardization before analysis — unit type codes were inconsistently entered (numeric `'1'`/`'2'` mixed with text labels like `'Bachelor'`), and the rent-paid field contained a typo (`'Noo'`) and blank entries. Both were cleaned via a `CASE WHEN` in the view below.

---

## Setup

```sql
USE vancouver_building_1;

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
    STR_TO_DATE(CONCAT(yr, '-', LPAD(month_num, 2, '0'), '-01'), '%Y-%m-%d') AS snapshot_date
FROM master;
```
Builds a cleaned view on top of the raw import so every query below works off consistent, standardized data rather than the raw source.

---

## 1. Vacancy Rate by Month

**What it answers:** Out of all 45 units, what % were empty each month?

```sql
SELECT
    snapshot_date,
    COUNT(*) AS total_units,
    SUM(vacant_flag) AS vacant_units,
    ROUND(100.0 * SUM(vacant_flag) / COUNT(*), 2) AS vacancy_rate_pct
FROM rent_roll_clean
GROUP BY snapshot_date
ORDER BY snapshot_date;
```

---

## 2. Vacancy Rate by Unit Type

**What it answers:** Which unit types (studio, 1-bed, 2-bed) sit empty most often?

```sql
SELECT
    unit_type,
    COUNT(*) AS unit_months,
    SUM(vacant_flag) AS vacant_months,
    ROUND(100.0 * SUM(vacant_flag) / COUNT(*), 2) AS vacancy_rate_pct
FROM rent_roll_clean
GROUP BY unit_type
ORDER BY vacancy_rate_pct DESC;
```

---

## 3. Vacancy Rate by Unit Type, Over Time

**What it answers:** Has vacancy for a given unit type gotten better or worse year to year?

```sql
SELECT
    yr,
    unit_type,
    ROUND(100.0 * SUM(vacant_flag) / COUNT(*), 2) AS vacancy_rate_pct
FROM rent_roll_clean
GROUP BY yr, unit_type
ORDER BY yr, unit_type;
```

---

## 4. Average Rent by Unit Type, by Year

**What it answers:** What was the average rent for each unit type, each year?

```sql
SELECT
    yr,
    unit_type,
    ROUND(AVG(rent), 2) AS avg_rent,
    ROUND(MIN(rent), 2) AS min_rent,
    ROUND(MAX(rent), 2) AS max_rent
FROM rent_roll_clean
WHERE vacant_flag = 0
GROUP BY yr, unit_type
ORDER BY unit_type, yr;
```

---

## 5. Late Payments, NSFs, and 10-Day Notices Per Month

**What it answers:** How many late payments, bounced checks, and 10-day notices happened each month?

```sql
SELECT
    snapshot_date,
    SUM(CASE WHEN late = 'Yes' THEN 1 ELSE 0 END) AS late_count,
    SUM(CASE WHEN nsf = 'Yes' THEN 1 ELSE 0 END) AS nsf_count,
    SUM(CASE WHEN ten_day = 'Yes' THEN 1 ELSE 0 END) AS ten_day_count
FROM rent_roll_clean
GROUP BY snapshot_date
ORDER BY snapshot_date;
```

---

## 6. Rent Collection Rate Per Month

**What it answers:** Of the occupied units, what % actually paid rent?

```sql
SELECT
    snapshot_date,
    SUM(CASE WHEN vacant_flag = 0 THEN 1 ELSE 0 END) AS occupied_units,
    SUM(CASE WHEN vacant_flag = 0 AND rent_paid = 'Yes' THEN 1 ELSE 0 END) AS paid_units,
    ROUND(100.0 * SUM(CASE WHEN vacant_flag = 0 AND rent_paid = 'Yes' THEN 1 ELSE 0 END)
          / NULLIF(SUM(CASE WHEN vacant_flag = 0 THEN 1 ELSE 0 END), 0), 2) AS collection_rate_pct
FROM rent_roll_clean
GROUP BY snapshot_date
ORDER BY snapshot_date;
```

---

## 7. Arrears — Units Carrying a Balance, by Month

**What it answers:** How many units owe money right now, and how much in total?

```sql
SELECT
    snapshot_date,
    SUM(CASE WHEN balance > 0 THEN 1 ELSE 0 END) AS units_in_arrears,
    ROUND(SUM(CASE WHEN balance > 0 THEN balance ELSE 0 END), 2) AS total_arrears_amount,
    ROUND(AVG(CASE WHEN balance > 0 THEN balance END), 2) AS avg_arrears_per_unit
FROM rent_roll_clean
GROUP BY snapshot_date
ORDER BY snapshot_date;
```

---

## 8. Gross Potential Rent vs. Actual Collected (Revenue Leakage)

**What it answers:** If every unit were full and every tenant paid in full, how much would we have made — and how far short did we actually fall?

```sql
SELECT
    snapshot_date,
    ROUND(SUM(rent), 2) AS gross_potential_rent,
    ROUND(SUM(CASE WHEN vacant_flag = 0 AND rent_paid = 'Yes' THEN rent ELSE 0 END), 2) AS actual_rent_collected,
    ROUND(SUM(rent) - SUM(CASE WHEN vacant_flag = 0 AND rent_paid = 'Yes' THEN rent ELSE 0 END), 2) AS revenue_leakage
FROM rent_roll_clean
GROUP BY snapshot_date
ORDER BY snapshot_date;
```

**Result on this dataset:** 8.81% of gross potential rent (~$456,808 over 7 years) was never collected — the clearest revenue-recovery target in the data.

---

## 9. Late Payment vs. NSF Cross-Tab

**What it answers:** Do tenants who pay late also tend to bounce checks?

```sql
SELECT
    late,
    nsf,
    COUNT(*) AS occurrences
FROM rent_roll_clean
WHERE late IS NOT NULL AND nsf IS NOT NULL
GROUP BY late, nsf
ORDER BY late, nsf;
```

---

## Coming Soon

Additional queries covering tenant turnover rate, average tenancy length, year-over-year rent growth, and seasonality of move-outs are in progress.
