#!/usr/bin/env python3
"""Aggregate native Sable benchmark CSV file(s) into one validated standard raw.csv."""
import argparse, csv, sys
from pathlib import Path
from breakdown_stats import FIELDS, read_raw, validate_and_derive, sort_key, fmt

def main():
 ap=argparse.ArgumentParser();ap.add_argument("--input",required=True,type=Path);ap.add_argument("--output",required=True,type=Path);args=ap.parse_args()
 try:
  if args.input.is_dir(): files=sorted(p for p in args.input.iterdir() if p.suffix==".csv" and p.resolve()!=args.output.resolve())
  else: files=[args.input]
  if not files: raise ValueError(f"no CSV input files found in {args.input}")
  rows=[]
  for path in files: rows.extend(read_raw(path))
  # Revalidate uniqueness across files and derive accounting after aggregation.
  keys=[r[:5] for r in rows]
  if len(keys)!=len(set(keys)): raise ValueError("duplicate sample across input CSV files")
  rows,warnings=validate_and_derive(rows)
  args.output.parent.mkdir(parents=True,exist_ok=True)
  tmp=args.output.with_suffix(args.output.suffix+".tmp")
  with tmp.open("w",newline="",encoding="utf-8") as f:
   w=csv.writer(f);w.writerow(FIELDS)
   for p,i,o,c,r,v in sorted(rows,key=lambda x:(sort_key(x),x[4])):w.writerow([p,i,o,c,r,fmt(v)])
  tmp.replace(args.output)
  for warning in warnings:print("warning:",warning,file=sys.stderr)
 except (ValueError,OSError) as exc:
  print(f"error: {exc}",file=sys.stderr);return 1
 return 0
if __name__=="__main__":sys.exit(main())
