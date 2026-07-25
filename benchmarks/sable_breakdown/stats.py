#!/usr/bin/env python3
import csv, pathlib, statistics, sys
raw,out=pathlib.Path(sys.argv[1]),pathlib.Path(sys.argv[2]); rows=list(csv.DictReader(raw.open()))
groups={}
for r in rows: groups.setdefault(tuple(r[k] for k in ('parameter_set','implementation','operation','component')),[]).append(int(r['cycles']))
totals={(p,i,o):statistics.median(v) for (p,i,o,c),v in groups.items() if c=='uninstrumented_total'}
fields=['parameter_set','implementation','operation','component','samples','median_cycles','mean_cycles','min_cycles','max_cycles','percent_of_operation']
with (out/'summary.csv').open('w',newline='') as f:
 w=csv.writer(f);w.writerow(fields)
 for key,v in sorted(groups.items()):
  p,i,o,c=key; med=statistics.median(v); den=totals[p,i,o]
  w.writerow([p,i,o,c,len(v),f'{med:.1f}',f'{statistics.mean(v):.2f}',min(v),max(v),f'{100*med/den:.3f}' if den else '0'])
with (out/'summary.md').open('w') as f:
 f.write('# Sable component benchmark summary\n\n> Cycle results are machine-specific; see `metadata.txt`.\n\n')
 for (p,i,o),total in sorted(totals.items()):
  f.write(f'## {p} / {i} / {o}\n\n| component | median cycles | % operation |\n|---|---:|---:|\n')
  comps=[]
  for (pp,ii,oo,c),v in sorted(groups.items()):
   if (pp,ii,oo)==(p,i,o): comps.append((c,statistics.median(v)))
  for c,m in comps:f.write(f'| {c} | {m:.1f} | {100*m/total:.3f} |\n')
  isum=next((m for c,m in comps if c=='instrumented_total'),0); csum=sum(m for c,m in comps if c not in {'uninstrumented_total','instrumented_total','timer_overhead'})
  f.write(f'\nMeasurement accounting: uninstrumented={total:.1f}, instrumented={isum:.1f}, component sum={csum:.1f}, residual={isum-csum:.1f}.\n\n')
