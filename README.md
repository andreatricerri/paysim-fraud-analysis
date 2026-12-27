# Payment Fraud Analysis – PaySim (PostgreSQL + Tableau)

**Question:** the existing anti-fraud rule blocks transfers above 200,000. How much fraud does it actually catch, and can a simple rule built from the data do better?

**Short answer:** the existing rule caught **16 frauds out of 8,213 (0.2%)**. A rule I built in SQL from the fraud pattern ("a transfer or cash-out that moves the whole account balance") catches **97.6% of frauds and 87.7% of the defrauded amount**, with no false alarms on this dataset. A result this clean is a sign of how the data was simulated, so I treat it as a strong signal to test on real data, not as a finished rule (see *Limitations*).

[**Interactive dashboard on Tableau Public**](https://public.tableau.com/app/profile/andrea.tricerri/viz/PaySimPaymentFraudAnalysis/PaySimFraud)

![Dashboard](images/dashboard.png)

## Data

[PaySim – Synthetic Financial Datasets for Fraud Detection](https://www.kaggle.com/datasets/ealaxi/paysim1) (Kaggle): 6,362,620 simulated mobile money transactions over 30 days (1 step = 1 hour, 743 steps), with type, amount, balances before and after, and a fraud label. The CSV (≈490 MB) is not in this repository: download it from Kaggle and save it as `data/paysim.csv`.

## Tools

PostgreSQL (Postgres.app), DBeaver, Tableau Public. The whole pipeline runs in about one minute.

## How to run

```bash
createdb paysim
psql -d paysim -f sql/01_create_and_load.sql   # table + load with \copy
psql -d paysim -f sql/02_data_checks.sql       # data quality checks
psql -d paysim -f sql/03_analysis.sql          # the 9 business questions
psql -d paysim -f sql/04_tableau_export.sql    # aggregated CSVs for Tableau
```

| File | What it does |
| --- | --- |
| `sql/01_create_and_load.sql` | Creates the table, loads the CSV, adds day and hour-of-day columns |
| `sql/02_data_checks.sql` | Row counts, invalid values, transaction types, balance consistency |
| `sql/03_analysis.sql` | Nine business questions (CTEs, window functions, FILTER, LATERAL, RANK) |
| `sql/04_tableau_export.sql` | Two aggregated tables (≈9,800 rows) exported to `tableau/` |

## Key findings

| # | Question | Result |
| --- | --- | --- |
| 1 | How big is fraud? | 8,213 frauds: **0.13% of transactions** but $12.1B, **1.05% of the money moved** |
| 2 | Which transaction types? | **Only TRANSFER and CASH_OUT**, about half each. Fraud rate 0.77% on transfers, 0.18% on cash-outs |
| 3 | What time of day? | Fraud volume is flat (~340 per hour), normal activity is not. **Between midnight and 7am: 0.8% of transactions, 29% of frauds**, fraud rate 4.5% vs 0.07% during the day (≈60×) |
| 4 | How does it grow over 30 days? | Steady: about $390M defrauded per day, $12.1B cumulative, no trend |
| 5 | Are large amounts riskier? | Yes: 1.9% fraud rate for 1M–10M, **5.1% at the 10M cap** (the simulator caps one transaction at 10M) |
| 6 | Do frauds empty the account? | **97.6% leave the sender balance at zero**; 97.6% move exactly the whole balance (amount = old balance) |
| 7 | Does the existing rule work? | It flagged 16 transactions, all real frauds: **0.2% of frauds, 0.6% of the defrauded amount** |
| 8 | Can a data-driven rule do better? | Rule A ("balance left at zero") catches 97.6% but raises **1.18M false alarms** (precision 0.7%). Rule B ("whole balance moved") catches **97.6% with 0 false alarms** |
| 9 | Are there "mule" accounts? | No: 8,125 receiving accounts got one fraud, 44 got two. **A blacklist of accounts would not help** |

## Recommendation

- The existing threshold rule is precise but catches almost nothing: keep it, but it cannot be the main control.
- Rule A shows why a first intuition is not enough: 1.18M alerts in 30 days would swamp any review team.
- Rule B is the strongest signal in the data: "the whole balance leaves the account in one transfer or cash-out". On real data I would use it as a feature for a scoring model or for step-up authentication, and monitor it at night, when the fraud rate is 60 times higher.

## Limitations

- The data is **synthetic**. Rule B's perfect precision comes from how the simulator generates fraud (the fraud agent always moves the full balance); real fraud is noisier, so the rule must be validated on real transactions.
- Sender balances often do not add up (old − amount ≠ new): 89% of cash-outs and 96% of transfers. This is a known issue of the simulation.
- Merchant accounts (names starting with "M") have no balance data; 16 transactions have amount 0.
- Hour of day assumes the simulation starts at 00:00.

## Author

Andrea Tricerri · [LinkedIn](https://www.linkedin.com/in/andreatricerri) · [Tableau Public](https://public.tableau.com/app/profile/andrea.tricerri)
