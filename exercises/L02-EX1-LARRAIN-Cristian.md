# L02-EX1 - My bronze bucket
*Cristian Larrain - bucket `gs://data-engineering-i2-larrain`, europe-west1, dataset `larrain_ex2`. Figures re-measured on 2026-11-13 on the files created in class.*

## Step 1 - console vs command line
I created both: `data-engineering-i2-larrain-console` from the console and `data-engineering-i2-larrain` from the command line. The console version asks for location, storage class and access on three separate screens, so nothing of it can be replayed. The command is one line that carries all three choices, which is why I can run it again next month without remembering anything.

## Step 2 - CSV vs Parquet (snappy)
| File | Size |
|---|---|
| `order_items.csv` | 10,373,925 B (9.9 MiB) |
| `order_items.parquet` | 3,546,854 B (3.4 MiB) |
| **Ratio** | **2.92 : 1** |

## Step 4 - why the lifecycle has no delete action
The bucket's rules (read back with `gcloud storage buckets describe`) only change the class of `bronze/` objects: Nearline at 30 days, Coldline at 90, Archive at 365. Nothing is ever deleted, because bronze is what we replay from: ageing makes it cheaper to keep, it does not make it optional.

## Step 5 - least privilege, tested
The very first command is refused for my account:
`Permission 'iam.serviceAccounts.create' denied on resource '//cloudresourcemanager.googleapis.com/projects/data-engineering-i2'`
So `ml-reader-larrain` does not exist, and I could not show the `storage.objects.create` refusal of the ML reader. What the refusal does show: in the shared project a student can write in their own bucket but cannot create an identity. The same rule applies to me one level above the bucket.

## Step 7 - one month (August 2026, 9,893 rows in both layouts), same query
| # | Measure | `month_by_day` (dt) | `month_by_day_product` (dt, p_id) | Factor |
|---|---|---|---|---|
| 1 | Objects | 31 | 8,649 | x279 |
| 2 | Total bytes | 372,214 B (0.36 MiB) | 32,662,322 B (31.1 MiB) | x88 |
| 3 | Query elapsed (BigQuery job statistics, median of 3 runs, cache off) | 317 ms | 898 ms | x2.8 |
| 4 | Bytes processed | 17,056 B | 17,056 B | x1 |

Runs: 322 / 317 / 259 ms for the first layout, 826 / 898 / 946 ms for the second.

## Step 8 - what it costs
- **Storage**, for everything created in the exercise (CSV, Parquet, `by_day` and both month layouts: 73,310,514 B = 0.068 GiB, priced at the Standard $0.020 per GiB-month as the exercise says): **about $0.0014 per month**.
- **Writes in step 7**: 31 + 8,649 = 8,680 Class A operations at $0.005 per 1,000: **about $0.043**.
- The writes cost **about 32 times** one month of storage: with small files the operations meter is the bill, not the bytes.

## The partitioning rule
Add a partition column only if queries filter on it and each partition still holds enough data to be worth opening. `dt` was worth it: 31 files of about 12 KB, and a query on one week reads only seven of them. Adding `p_id` gave 8,649 files for 9,893 rows, barely more than one row per file. Bytes processed stayed at 17,056 B, yet the query took 2.8 times longer (317 ms to 898 ms), because the engine pays per file opened, not per byte read.
