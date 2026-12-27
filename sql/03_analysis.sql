-- =============================================================
-- PaySim fraud analysis - 03: business questions
-- One query per question. In DBeaver: put the cursor inside a query
-- and press Cmd+Enter to run only that one.
-- =============================================================

-- Q1. How big is fraud, in number of transactions and in value?
SELECT COUNT(*)                                                    AS transactions,
       SUM(is_fraud)                                               AS frauds,
       ROUND(100.0 * SUM(is_fraud) / COUNT(*), 3)                  AS fraud_rate_pct,
       ROUND(SUM(amount) / 1e9, 2)                                 AS total_amount_bn,
       ROUND(SUM(amount) FILTER (WHERE is_fraud = 1) / 1e9, 2)     AS fraud_amount_bn,
       ROUND(100.0 * SUM(amount) FILTER (WHERE is_fraud = 1)
             / SUM(amount), 2)                                     AS fraud_amount_pct
FROM transactions;

-- Q2. Which transaction types does fraud hit?
--     SUM(...) OVER () adds the grand total without a second query.
SELECT type,
       COUNT(*)                                              AS transactions,
       SUM(is_fraud)                                         AS frauds,
       ROUND(100.0 * SUM(is_fraud) / COUNT(*), 3)            AS fraud_rate_pct,
       ROUND(100.0 * SUM(is_fraud) / SUM(SUM(is_fraud)) OVER (), 1) AS share_of_all_frauds_pct
FROM transactions
GROUP BY type
ORDER BY frauds DESC, transactions DESC;

-- Q3. At what time of day does fraud happen?
--     Normal activity drops at night, fraud does not: the rate goes up.
SELECT hour_of_day,
       COUNT(*)                                     AS transactions,
       SUM(is_fraud)                                AS frauds,
       ROUND(100.0 * SUM(is_fraud) / COUNT(*), 3)   AS fraud_rate_pct
FROM transactions
GROUP BY hour_of_day
ORDER BY hour_of_day;

-- Q4. How does the defrauded amount grow over the 30 days?
--     Running total with a window function.
WITH daily AS (
    SELECT sim_day,
           SUM(is_fraud)                                AS frauds,
           SUM(amount) FILTER (WHERE is_fraud = 1)      AS fraud_amount
    FROM transactions
    GROUP BY sim_day
)
SELECT sim_day,
       frauds,
       ROUND(COALESCE(fraud_amount, 0) / 1e6, 2)                                   AS fraud_amount_m,
       ROUND(SUM(COALESCE(fraud_amount, 0)) OVER (ORDER BY sim_day) / 1e6, 2)       AS cumulative_fraud_amount_m
FROM daily
ORDER BY sim_day;

-- Q5. Are larger amounts riskier? (amount bands, only TRANSFER and CASH_OUT,
--     the two types where fraud happens)
WITH banded AS (
    SELECT is_fraud,
           CASE
               WHEN amount <    10000 THEN '1. < 10k'
               WHEN amount <    50000 THEN '2. 10k-50k'
               WHEN amount <   200000 THEN '3. 50k-200k'
               WHEN amount <  1000000 THEN '4. 200k-1M'
               WHEN amount < 10000000 THEN '5. 1M-10M'
               ELSE                        '6. 10M (max)'
           END AS amount_band
    FROM transactions
    WHERE type IN ('TRANSFER', 'CASH_OUT')
)
SELECT amount_band,
       COUNT(*)                                     AS transactions,
       SUM(is_fraud)                                AS frauds,
       ROUND(100.0 * SUM(is_fraud) / COUNT(*), 2)   AS fraud_rate_pct
FROM banded
GROUP BY amount_band
ORDER BY amount_band;

-- Q6. How many frauds empty the account completely?
SELECT COUNT(*)                                                         AS frauds,
       COUNT(*) FILTER (WHERE oldbalance_org > 0 AND newbalance_orig = 0) AS empty_the_account,
       ROUND(100.0 * COUNT(*) FILTER (WHERE oldbalance_org > 0 AND newbalance_orig = 0)
             / COUNT(*), 1)                                             AS empty_the_account_pct,
       COUNT(*) FILTER (WHERE amount = oldbalance_org)                  AS amount_equals_full_balance
FROM transactions
WHERE is_fraud = 1;

-- Q7. How well does the existing rule work?
--     is_flagged_fraud = the system blocks transfers above 200,000.
--     Confusion matrix: caught, missed, false alarms.
SELECT COUNT(*) FILTER (WHERE is_flagged_fraud = 1 AND is_fraud = 1)  AS frauds_caught,
       COUNT(*) FILTER (WHERE is_flagged_fraud = 0 AND is_fraud = 1)  AS frauds_missed,
       COUNT(*) FILTER (WHERE is_flagged_fraud = 1 AND is_fraud = 0)  AS false_alarms,
       ROUND(100.0 * COUNT(*) FILTER (WHERE is_flagged_fraud = 1 AND is_fraud = 1)
             / NULLIF(SUM(is_fraud), 0), 2)                            AS recall_pct
FROM transactions;

-- Q8. Rule comparison: existing rule vs two rules built on the data.
--     Rule A (first idea): TRANSFER or CASH_OUT that leaves the sender balance at zero.
--     Rule B (refined):    TRANSFER or CASH_OUT that moves the WHOLE balance (amount = old balance).
--     recall    = share of frauds the rule catches
--     precision = share of alerts that are real frauds
WITH flags AS (
    SELECT is_fraud,
           amount,
           (is_flagged_fraud = 1)                                          AS rule_existing,
           (type IN ('TRANSFER', 'CASH_OUT')
            AND oldbalance_org > 0 AND newbalance_orig = 0)                AS rule_a,
           (type IN ('TRANSFER', 'CASH_OUT')
            AND amount > 0 AND amount = oldbalance_org)                    AS rule_b
    FROM transactions
),
long AS (
    SELECT r.rule_name, r.hit, f.is_fraud, f.amount
    FROM flags f
    CROSS JOIN LATERAL (VALUES
        ('1. Existing rule (transfer > 200k)', f.rule_existing),
        ('2. Rule A: balance left at zero',    f.rule_a),
        ('3. Rule B: whole balance moved',     f.rule_b)
    ) AS r(rule_name, hit)
)
SELECT rule_name,
       COUNT(*) FILTER (WHERE hit AND is_fraud = 1)          AS frauds_caught,
       COUNT(*) FILTER (WHERE NOT hit AND is_fraud = 1)      AS frauds_missed,
       COUNT(*) FILTER (WHERE hit AND is_fraud = 0)          AS false_alarms,
       ROUND(100.0 * COUNT(*) FILTER (WHERE hit AND is_fraud = 1)
             / NULLIF(COUNT(*) FILTER (WHERE is_fraud = 1), 0), 1)  AS recall_pct,
       ROUND(100.0 * COUNT(*) FILTER (WHERE hit AND is_fraud = 1)
             / NULLIF(COUNT(*) FILTER (WHERE hit), 0), 1)           AS precision_pct,
       ROUND(100.0 * SUM(amount) FILTER (WHERE hit AND is_fraud = 1)
             / NULLIF(SUM(amount) FILTER (WHERE is_fraud = 1), 0), 1) AS fraud_amount_caught_pct
FROM long
GROUP BY rule_name
ORDER BY rule_name;

-- Q9. Which accounts receive the most defrauded money? (possible "mule" accounts)
WITH receivers AS (
    SELECT name_dest,
           COUNT(*)     AS frauds_received,
           SUM(amount)  AS fraud_amount
    FROM transactions
    WHERE is_fraud = 1
    GROUP BY name_dest
)
SELECT RANK() OVER (ORDER BY fraud_amount DESC) AS rnk,
       name_dest,
       frauds_received,
       ROUND(fraud_amount / 1e6, 2)            AS fraud_amount_m
FROM receivers
ORDER BY rnk
LIMIT 10;

-- Q9b. Do fraudsters reuse the same receiving accounts?
--     If almost every account receives only one fraud, a blacklist of accounts would not help.
SELECT frauds_received,
       COUNT(*) AS accounts
FROM (SELECT name_dest, COUNT(*) AS frauds_received
      FROM transactions
      WHERE is_fraud = 1
      GROUP BY name_dest) t
GROUP BY frauds_received
ORDER BY frauds_received;
