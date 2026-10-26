"""Land the legacy CSV export in bronze, unchanged, as Parquet.

Every column is read as text, so nothing is reinterpreted on the way in:
phone numbers keep their leading zero, prices keep their full precision, and
NA-like strings ("None", "NA", "NULL") stay strings. The only change is the
name of pandas' unnamed index column, which BigQuery cannot read as
"Unnamed: 0"; it becomes `_csv_index`, values untouched.

Layout: <out>/<table>/ingest_date=YYYY-MM-DD/<table>.parquet

Usage:
    python land_bronze.py <csv_dir> <out_dir> [--ingest-date YYYY-MM-DD]
    gcloud storage cp -r <out_dir>/* gs://<group-bucket>/bronze/legacy_csv/
"""
import argparse
import datetime as dt
from pathlib import Path

import pandas as pd

parser = argparse.ArgumentParser()
parser.add_argument("csv_dir", type=Path)
parser.add_argument("out_dir", type=Path)
parser.add_argument("--ingest-date", default=dt.date.today().isoformat())
args = parser.parse_args()

for csv in sorted(args.csv_dir.glob("*.csv")):
    df = pd.read_csv(csv, dtype=str, keep_default_na=False)
    df = df.rename(columns={"Unnamed: 0": "_csv_index"})
    target = args.out_dir / csv.stem / f"ingest_date={args.ingest_date}"
    target.mkdir(parents=True, exist_ok=True)
    df.to_parquet(target / f"{csv.stem}.parquet", compression="snappy", index=False)
    print(f"{csv.stem:20} {len(df):>8} rows  {csv.stat().st_size:>10} -> "
          f"{(target / f'{csv.stem}.parquet').stat().st_size:>10} bytes")
