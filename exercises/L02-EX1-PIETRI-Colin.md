# L02-EX1 — My bronze bucket
*Colin Pietri — bucket `gs://data-engineering-i2-pietri`, europe-west1, dataset `bronze_pietri`.*

## Step 1 — console vs command line
The console took longer and asks about location, storage class and access on separate screens. The command line is one line I can re-run next month without remembering anything.

## Step 2 — CSV vs Parquet (snappy)
| File | Size |
|---|---|
| `order_items.csv` | 10,373,925 B (9.9 MiB) |
| `order_items.parquet` | 3,546,854 B (3.4 MiB) |
| **Ratio** | **2.9 : 1** |

## Step 4 — why the lifecycle has no delete action
Bronze is the raw copy we replay from, so we make it cheaper as it ages, but we never lose it.

## Step 5 — least privilege, proved
The first command already failed. My student account cannot create a service account in the shared project:
`Permission 'iam.serviceAccounts.create' denied on resource '//cloudresourcemanager.googleapis.com/projects/data-engineering-i2'`
So I could not run the write test as `ml-reader-pietri`, and the `storage.objects.create` refusal is not shown here. The refusal I did get is least privilege applied to me: students may write to their own buckets, but they cannot create identities in the project. That is the same rule, one level up.

## Step 7 — one month (August 2026, 9,893 rows), two layouts, same query
| # | Measure | `month_by_day` (dt) | `month_by_day_product` (dt, p_id) | Factor |
|---|---|---|---|---|
| 1 | Objects | 31 | 8,649 | ×279 |
| 2 | Total bytes | 372,214 B (0.36 MiB) | 32,662,322 B (31.1 MiB) | ×88 |
| 3 | Query elapsed (`INFORMATION_SCHEMA.JOBS`) | 301 ms | 940 ms | ×3.1 |
| 4 | Bytes processed | 17,056 B | 17,056 B | ×1 |

The upload of the second layout took 14.4 s.

## Step 8 — what it costs
- **Storage**, for everything I created (≈ 58 MB ≈ 0.054 GiB at $0.020 per GiB-month): **≈ $0.001 per month**.
- **Writes in step 7**: 31 + 8,649 = 8,680 Class A operations at $0.005 per 1,000: **≈ $0.043**.
- So the writes cost about **40 times** a month of storage. With small files, operations cost more than bytes.

## The partitioning rule
A partition column is worth adding when queries filter on it and each partition still holds a sizeable file: `dt` gave 31 files and let the query read only seven days. It starts costing as soon as the files become tiny. Adding `p_id` multiplied the objects by 279 and the bytes by 88, because each file carries its own Parquet overhead. The query became 3 times slower, for exactly the same 17,056 bytes processed, and the upload cost 40 times a month of storage.
