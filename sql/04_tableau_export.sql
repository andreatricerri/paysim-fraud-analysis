-- =============================================================
-- PaySim fraud analysis - 04: small tables for Tableau Public
-- Tableau Public handles 6.3M rows badly, so we export aggregates.
-- Run from the project folder with psql:
--   psql -d paysim -f sql/04_tableau_export.sql
-- It writes two CSV files into the tableau/ folder.
-- =============================================================

-- 1) One row per day x hour x type x amount band (~20k rows).
--    Everything in the dashboard except the rule comparison comes from here.
DROP VIEW IF EXISTS v_fraud_summary;
CREATE VIEW v_fraud_summary AS
SELECT sim_day,
       hour_of_day,
       type,
       CASE
           WHEN amount <    10000 THEN '1. < 10k'
           WHEN amount <    50000 THEN '2. 10k-50k'
           WHEN amount <   200000 THEN '3. 50k-200k'
           WHEN amount <  1000000 THEN '4. 200k-1M'
           WHEN amount < 10000000 THEN '5. 1M-10M'
           ELSE                        '6. 10M (max)'
       END                                                         AS amount_band,
       COUNT(*)                                                    AS transactions,
       SUM(is_fraud)                                               AS frauds,
       ROUND(SUM(amount))                                          AS amount,   -- whole units: Tableau reads them as numbers in any language
       ROUND(COALESCE(SUM(amount) FILTER (WHERE is_fraud = 1), 0)) AS fraud_amount,
       -- new rule (Rule B, whole balance moved): caught frauds, their amount, false alarms
       COUNT(*) FILTER (WHERE is_fraud = 1 AND type IN ('TRANSFER','CASH_OUT')
                          AND amount > 0 AND amount = oldbalance_org)          AS rule_b_caught,
       ROUND(COALESCE(SUM(amount) FILTER (WHERE is_fraud = 1 AND type IN ('TRANSFER','CASH_OUT')
                          AND amount > 0 AND amount = oldbalance_org), 0))     AS rule_b_caught_amount,
       COUNT(*) FILTER (WHERE is_fraud = 0 AND type IN ('TRANSFER','CASH_OUT')
                          AND amount > 0 AND amount = oldbalance_org)          AS rule_b_false_alarms
FROM transactions
GROUP BY 1, 2, 3, 4;

-- 2) Rule comparison in "long" format: one row per rule and outcome.
--    In Tableau: rule on Rows, outcome on Color, value on Columns.
DROP VIEW IF EXISTS v_rule_comparison;
CREATE VIEW v_rule_comparison AS
WITH flags AS (
    SELECT is_fraud,
           (is_flagged_fraud = 1)                                       AS rule_existing,
           (type IN ('TRANSFER','CASH_OUT')
            AND oldbalance_org > 0 AND newbalance_orig = 0)             AS rule_a,
           (type IN ('TRANSFER','CASH_OUT')
            AND amount > 0 AND amount = oldbalance_org)                 AS rule_b
    FROM transactions
),
long AS (
    SELECT r.rule_name, r.hit, f.is_fraud
    FROM flags f
    CROSS JOIN LATERAL (VALUES
        ('Existing rule (transfer > 200k)', f.rule_existing),
        ('Rule A: balance left at zero',    f.rule_a),
        ('Rule B: whole balance moved',     f.rule_b)
    ) AS r(rule_name, hit)
)
SELECT rule_name,
       CASE
           WHEN hit AND is_fraud = 1     THEN 'Frauds caught'
           WHEN NOT hit AND is_fraud = 1 THEN 'Frauds missed'
           ELSE                               'False alarms'
       END       AS outcome,
       COUNT(*)  AS transactions
FROM long
WHERE hit OR is_fraud = 1          -- true negatives are not shown
GROUP BY 1, 2;

\copy (SELECT * FROM v_fraud_summary ORDER BY 1, 2, 3, 4) TO 'tableau/fraud_summary.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM v_rule_comparison ORDER BY 1, 2) TO 'tableau/rule_comparison.csv' WITH (FORMAT csv, HEADER true)

-- Check: the summary must add up to the full table
SELECT SUM(transactions) AS transactions, SUM(frauds) AS frauds FROM v_fraud_summary;
