#!/usr/bin/env python3
"""Validate standard Sable raw CSV and produce deterministic CSV/Markdown summaries."""
import argparse, csv, math, os, statistics, sys, tempfile
from collections import defaultdict
from pathlib import Path

FIELDS = ("parameter_set", "implementation", "operation", "component", "repetition", "cycles")
PARAM_ORDER = {"LightSaber": 0, "Saber": 1, "FireSaber": 2}
IMPL_ORDER = {"ref": 0, "avx2": 1}
OP_ORDER = {"kem_keypair": 0, "kem_enc": 1, "kem_dec": 2}
ACCOUNTING = ("component sum", "instrumented total", "residual cycles", "timer overhead", "uninstrumented total")
# Fused names are the execution boundaries emitted by the current instrumentation.
COMPONENT_ORDER = {
 "kem_keypair": ("matrix_vector_multiplication_fused", "kem_wrapper_overhead"),
 "kem_enc": ("indcpa_encryption_fused", "kem_wrapper_overhead"),
 "kem_dec": ("indcpa_decryption_fused", "fo_reencryption_verification_finalization_fused"),
}
ALIASES = {"uninstrumented_total": "uninstrumented total", "instrumented_total": "instrumented total",
           "timer_overhead": "timer overhead", "component_sum": "component sum", "residual_cycles": "residual cycles"}
SUMMARY_FIELDS = ("parameter_set", "implementation", "operation", "component", "samples", "median_cycles",
                  "mean_cycles", "min_cycles", "max_cycles", "p25_cycles", "p75_cycles", "stddev_cycles",
                  "percent_of_operation")

def fail(msg): raise ValueError(msg)
def number(text, where, allow_negative=False):
 try: value=float(text)
 except (TypeError, ValueError): fail(f"{where}: cycles is not numeric: {text!r}")
 if not math.isfinite(value) or (value < 0 and not allow_negative): fail(f"{where}: cycles must be finite and non-negative: {text!r}")
 return value

def percentile(values, fraction):
 values=sorted(values); pos=(len(values)-1)*fraction; lo=math.floor(pos); hi=math.ceil(pos)
 return values[lo] if lo==hi else values[lo]+(values[hi]-values[lo])*(pos-lo)

def fmt(value):
 if abs(value-round(value)) < 1e-9: return str(int(round(value)))
 return f"{value:.6f}".rstrip("0").rstrip(".")

def read_raw(path):
 if not path.is_file() or path.stat().st_size == 0: fail(f"input raw CSV does not exist or is empty: {path}")
 with path.open(newline="", encoding="utf-8") as handle:
  reader=csv.DictReader(handle)
  missing=[f for f in FIELDS if f not in (reader.fieldnames or [])]
  if missing: fail("missing required raw CSV field(s): " + ", ".join(missing))
  rows=[]; seen=set()
  for line,row in enumerate(reader,2):
   keyvals=[]
   for field in FIELDS[:-1]:
    value=(row.get(field) or "").strip()
    if not value: fail(f"line {line}: empty {field}")
    keyvals.append(value)
   p,impl,op,component,rep=keyvals; component=ALIASES.get(component,component)
   if p not in PARAM_ORDER: fail(f"line {line}: unknown Sable parameter set {p!r}")
   if op not in OP_ORDER: fail(f"line {line}: unknown operation {op!r}")
   try: repn=int(rep)
   except ValueError: fail(f"line {line}: repetition is not an integer: {rep!r}")
   if repn < 0: fail(f"line {line}: repetition must be non-negative")
   key=(p,impl,op,component,repn)
   if key in seen: fail(f"line {line}: duplicate sample {key}")
   seen.add(key); rows.append((*key,number(row["cycles"],f"line {line}",component=="residual cycles")))
 if not rows: fail("input raw CSV has a header but no samples")
 return rows

def validate_and_derive(rows):
 by_operation=defaultdict(lambda: defaultdict(dict))
 for p,i,o,c,r,v in rows: by_operation[p,i,o][c][r]=v
 warnings=[]; derived=[]
 for key,components in by_operation.items():
  p,i,o=key
  for required in ("uninstrumented total", "instrumented total"):
   if required not in components: fail(f"{key}: missing {required!r}")
  counts={c:len(samples) for c,samples in components.items()}
  if len(set(counts.values())) != 1: fail(f"{key}: inconsistent repetition counts: {counts}")
  reps=set(next(iter(components.values())))
  for c,samples in components.items():
   if set(samples) != reps: fail(f"{key}: component {c!r} has misaligned repetitions")
  ordinary=[c for c in components if c not in ACCOUNTING]
  if not ordinary: fail(f"{key}: no measured components")
  for r in sorted(reps):
   csum=sum(components[c][r] for c in ordinary)
   timer=components.get("timer overhead",{}).get(r,0.0)
   residual=components["instrumented total"][r]-csum-timer
   if residual < 0: warnings.append(f"{key} repetition {r}: negative residual {fmt(residual)}; check overlap/noise")
   # Derived accounting may be negative by definition; raw measured cycles were validated non-negative.
   for c,v in (("component sum",csum),("residual cycles",residual)):
    if c in components and abs(components[c][r]-v)>1e-6: fail(f"{key} repetition {r}: supplied {c} conflicts with derived value")
    if c not in components: derived.append((*key,c,r,v))
  imed=statistics.median(components["instrumented total"].values())
  cmed=statistics.median([sum(components[c][r] for c in ordinary) for r in reps])
  if cmed > imed*1.25: warnings.append(f"{key}: component sum median exceeds instrumented total median by more than 25%")
 # A selected parameter-set/implementation must contain all three KEM operations.
 combos={(p,i) for p,i,o in by_operation}
 for p,i in combos:
  missing=[o for o in OP_ORDER if (p,i,o) not in by_operation]
  if missing: fail(f"{(p,i)}: missing operation(s): {', '.join(missing)}")
 return rows+derived,warnings

def sort_key(item):
 p,i,o,c=item[:4]; known=COMPONENT_ORDER[o];
 try: ci=known.index(c)
 except ValueError: ci=len(known)+(ACCOUNTING.index(c) if c in ACCOUNTING else 100)
 return (PARAM_ORDER[p],IMPL_ORDER.get(i,2),i,OP_ORDER[o],ci,c)

def summarize(rows):
 groups=defaultdict(list)
 for p,i,o,c,r,v in rows: groups[p,i,o,c].append(v)
 totals={(p,i,o):statistics.median(v) for (p,i,o,c),v in groups.items() if c=="uninstrumented total"}
 output=[]
 for key,values in sorted(groups.items(),key=lambda x:sort_key(x[0])):
  p,i,o,c=key; denominator=totals[p,i,o]
  if denominator <= 0: fail(f"{(p,i,o)}: uninstrumented total median is zero; percentage undefined")
  output.append((*key,len(values),statistics.median(values),statistics.mean(values),min(values),max(values),
                 percentile(values,.25),percentile(values,.75),statistics.pstdev(values),100*statistics.median(values)/denominator))
 return output,totals

def atomic_write(path, callback):
 path.parent.mkdir(parents=True,exist_ok=True)
 fd,name=tempfile.mkstemp(prefix=path.name+".",dir=path.parent,text=True); os.close(fd)
 try:
  with open(name,"w",newline="",encoding="utf-8") as f: callback(f)
  os.replace(name,path)
 finally:
  if os.path.exists(name): os.unlink(name)

def write_csv(path,summary):
 def emit(f):
  writer=csv.writer(f); writer.writerow(SUMMARY_FIELDS)
  for row in summary: writer.writerow([*row[:5],*(fmt(x) for x in row[5:])])
 atomic_write(path,emit)

def write_md(path,summary,totals,include_zero,warnings):
 lookup={(p,i,o,c):row for row in summary for p,i,o,c in [row[:4]]}; combos=sorted(totals,key=lambda x:sort_key((*x,"")))
 def emit(f):
  f.write("# Sable component benchmark summary\n\nMedian cycles are the primary statistic. Total performance and component percentages use the uninstrumented operation median. Component sum and residual are calculated per repetition before aggregation; the sum of independent component medians is not an exact total.\n\n")
  f.write("## KEM total performance\n\n| Parameter set | Implementation | KeyGen | Encaps | Decaps |\n|---|---|---:|---:|---:|\n")
  pairs=[]
  for p,i,o in combos:
   if (p,i) not in pairs:pairs.append((p,i))
  for p,i in pairs: f.write(f"| {p} | {i} | " + " | ".join(fmt(totals.get((p,i,o),float('nan'))) for o in OP_ORDER) + " |\n")
  for title,op in (("KeyGen breakdown","kem_keypair"),("Encapsulation breakdown","kem_enc"),("Decapsulation breakdown","kem_dec")):
   f.write(f"\n## {title}\n\n| Parameter set | Implementation | Operation | Component | Median cycles | Percentage |\n|---|---|---|---|---:|---:|\n")
   for row in summary:
    p,i,oo,c,n,med=row[:6]
    if oo==op and c not in ACCOUNTING and (include_zero or not (row[7] == 0 and row[8] == 0)): f.write(f"| {p} | {i} | {oo} | {c} | {fmt(med)} | {row[-1]:.3f}% |\n")
  f.write("\n## Measurement accounting\n\n| Parameter set | Implementation | Operation | Component | Median cycles | Percentage |\n|---|---|---|---|---:|---:|\n")
  for row in summary:
   p,i,o,c,n,med=row[:6]
   if c in ACCOUNTING: f.write(f"| {p} | {i} | {o} | {c} | {fmt(med)} | {row[-1]:.3f}% |\n")
  if warnings:
   f.write("\n## Warnings and limitations\n\n")
   for warning in warnings:f.write(f"- {warning}\n")
 atomic_write(path,emit)

def main():
 ap=argparse.ArgumentParser();ap.add_argument("--input",required=True,type=Path);ap.add_argument("--summary-csv",required=True,type=Path);ap.add_argument("--summary-md",required=True,type=Path);ap.add_argument("--include-zero-components",action="store_true");args=ap.parse_args()
 try:
  rows=read_raw(args.input); rows,warnings=validate_and_derive(rows); summary,totals=summarize(rows)
  write_csv(args.summary_csv,summary);write_md(args.summary_md,summary,totals,args.include_zero_components,warnings)
  for warning in warnings: print("warning:",warning,file=sys.stderr)
 except (ValueError,OSError) as exc:
  print(f"error: {exc}",file=sys.stderr);return 1
 return 0
if __name__=="__main__":sys.exit(main())
