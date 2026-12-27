-- =============================================================
-- PaySim fraud analysis - 02: data quality checks
-- Run after loading. Each query answers one question about the data.
-- =============================================================

-- C1. How many rows, and does the time range cover 30 days?
SELECT COUNT(*)       AS transactions,
       MIN(step)      AS first_step,
       MAX(step)      AS last_step,
       MAX(sim_day)   AS days
FROM transactions;

-- C2. Any missing or negative values?
SELECT COUNT(*) FILTER (WHERE amount <= 0)          AS zero_or_negative_amounts,
       COUNT(*) FILTER (WHERE oldbalance_org < 0)   AS negative_balances,
       COUNT(*) FILTER (WHERE name_orig IS NULL
                           OR name_dest IS NULL)    AS missing_accounts
FROM transactions;

-- C3. Transaction types and how many are labelled as fraud
SELECT type,
       COUNT(*)      AS transactions,
       SUM(is_fraud) AS frauds
FROM transactions
GROUP BY type
ORDER BY transactions DESC;

-- C4. Known PaySim quirk: merchants (name_dest starting with 'M') have no balance data
SELECT LEFT(name_dest, 1) AS dest_kind,
       COUNT(*)           AS transactions,
       COUNT(*) FILTER (WHERE oldbalance_dest = 0 AND newbalance_dest = 0) AS no_balance_info
FROM transactions
GROUP BY LEFT(name_dest, 1);

-- C5. Balance consistency on the sender side: does old - amount = new?
--     Many rows do not match. This is a known limit of the simulation, documented in the README.
SELECT type,
       COUNT(*) FILTER (WHERE oldbalance_org - amount <> newbalance_orig) AS inconsistent_rows,
       ROUND(100.0 * COUNT(*) FILTER (WHERE oldbalance_org - amount <> newbalance_orig)
             / COUNT(*), 1)                                                AS inconsistent_pct
FROM transactions
WHERE type IN ('TRANSFER', 'CASH_OUT', 'PAYMENT', 'DEBIT')
GROUP BY type
ORDER BY type;
