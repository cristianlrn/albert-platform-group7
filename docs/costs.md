# Costs

Monthly cost of what the platform holds, computed from published prices.
Extended every lesson; the input to L09 FinOps.

## Prices used

Google Cloud Storage, `europe-west1`, read on **2026-10-13** from
<https://cloud.google.com/storage/pricing>:

| Item | Price |
|---|---|
| Standard storage | $0.020 per GiB-month |
| Nearline / Coldline / Archive storage | $0.010 / $0.004 / $0.0012 per GiB-month |
| Class A operations (writes, lists), Standard | $0.005 per 1,000 |
| Class B operations (reads), Standard | $0.0004 per 1,000 |
| Minimum storage duration | Nearline 30 d, Coldline 90 d, Archive 365 d |

## L02: bronze layer

| Item | Quantity | Cost |
|---|---|---|
| Bronze storage (27 Parquet files, Standard) | 110.4 MB = 0.103 GiB | **$0.0021 / month** |
| Writes for one full delivery | 27 Class A | $0.0001 per delivery |
| Reads (BigQuery external tables, about 100 full scans a month) | 2,700 Class B | $0.001 / month |
| **Total** | | **≈ $0.003 / month** |

After the lifecycle transitions (30 / 90 / 365 days) one delivery drops to
$0.001, then $0.0004, then $0.0001 a month.

**If the data were 100× larger** (11 GB): storage is about $0.21 a month, still
negligible. What would matter is how it is written. Keeping one file per table
per delivery keeps the operations at 27 a delivery, whatever the size. A
small-file layout like `dt` + `p_id` (exercise 1: 8,680 writes for one month)
at 100× would be roughly 870,000 writes, about $4.30 a load. Its query time
also grows with the number of files, not with the data. **The layout, not the
volume, is the cost risk.**

## L03: clickstream consumer, files written

The consumer writes one file per batch, so the number of Class A operations is
set by its flush rule, not by the volume of events. With the live trickle (a few
events a second), the two rules compare like this for one partition:

| Flush rule | Files a day | Class A a month | Cost a month |
|---|---|---|---|
| Every idle poll (about one file a second, before this fix) | up to 86,400 | up to 2.6 M | up to **$13** |
| `BATCH` rows or `MAX_WAIT` = 60 s (current) | at most 1,440 | at most 43,200 | at most **$0.22** |

The bytes stored are the same either way. The rows are identical, and only the
number of files changes. Reads scale with the file count too (L02 exercise: 279×
the objects made the same query 3× slower).
