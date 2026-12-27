-- =============================================================
-- PaySim fraud analysis - 01: create the table and load the CSV
-- Run from the project folder with psql:
--   psql -d paysim -f sql/01_create_and_load.sql
-- Expects the Kaggle file renamed to data/paysim.csv
-- =============================================================

DROP TABLE IF EXISTS transactions CASCADE;

CREATE TABLE transactions (
    step              INTEGER        NOT NULL,  -- 1 step = 1 hour, 1..743 (30 days + 23 h)
    type              VARCHAR(10)    NOT NULL,  -- CASH_IN, CASH_OUT, DEBIT, PAYMENT, TRANSFER
    amount            NUMERIC(14,2)  NOT NULL,
    name_orig         VARCHAR(20)    NOT NULL,  -- customer who starts the transaction
    oldbalance_org    NUMERIC(14,2)  NOT NULL,
    newbalance_orig   NUMERIC(14,2)  NOT NULL,
    name_dest         VARCHAR(20)    NOT NULL,  -- recipient (C = customer, M = merchant)
    oldbalance_dest   NUMERIC(14,2)  NOT NULL,
    newbalance_dest   NUMERIC(14,2)  NOT NULL,
    is_fraud          SMALLINT       NOT NULL,  -- 1 = fraudulent transaction (label)
    is_flagged_fraud  SMALLINT       NOT NULL   -- 1 = blocked by the existing rule
);

-- \copy reads the file from your Mac (client side), so no special permissions are needed.
-- The path is relative to the folder you started psql from.
\copy transactions FROM 'data/paysim.csv' WITH (FORMAT csv, HEADER true)

-- Helper columns used by the analysis: day of the simulation and hour of the day.
-- PaySim starts at step 1, which we treat as 00:00-01:00 of day 1.
ALTER TABLE transactions
    ADD COLUMN id          BIGSERIAL PRIMARY KEY,
    ADD COLUMN sim_day     SMALLINT GENERATED ALWAYS AS (((step - 1) / 24) + 1) STORED,
    ADD COLUMN hour_of_day SMALLINT GENERATED ALWAYS AS ((step - 1) % 24) STORED;

CREATE INDEX idx_tx_type  ON transactions (type);
CREATE INDEX idx_tx_fraud ON transactions (is_fraud);

ANALYZE transactions;

SELECT COUNT(*) AS rows_loaded FROM transactions;   -- expected: 6,362,620
