import csv, json
from pathlib import Path
root=Path(__file__).resolve().parent
rows=list(csv.DictReader((root/'risk-results.csv').open(encoding='utf-8-sig')))
assert len(rows)==1836
assert all(int(x['maxOpen'])<=int(x['slots']) for x in rows if x['status']=='ok')
assert len({tuple(x[k] for k in ('symbol','variant','start','plan','slots','daily','target')) for x in rows})==len(rows)
page="""<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>V4 · Risk comparison</title>
<style>body{font:16px system-ui;background:#f3f6fa;color:#152b43;margin:4% auto;width:92%;max-width:1150px}header{border-top:5px solid #11766c}h1{letter-spacing:-1.5px;margin-bottom:8px}p{line-height:1.55;max-width:85ch}label{display:inline-grid;font-weight:600;font-size:14px;margin:8px 14px 12px 0;gap:5px}select{padding:9px;background:white;color:inherit;border:1px solid #aabac6;border-radius:5px}table{border-collapse:collapse;background:white;width:100%;font-variant-numeric:tabular-nums}td,th{padding:10px;text-align:right;border-bottom:1px solid #e4e9ee;white-space:nowrap}td:first-child,th:first-child{text-align:left}th{background:#15334b;color:white}section{overflow:auto}.loss{color:#ac3028}.gain{color:#006451}small{color:#47617b}tr:nth-child(3n){border-bottom:2px solid #afc3d4}</style>
<header><h1>SpikeReversalEA · Risk comparison</h1><small>V4  /  DERIV DEMO HISTORY  /  USD 10,000  /  M1 SIMULATION</small></header>
<p>Compare each plan with one, two or three positions allowed. The stop-loss and 30-minute time exit stay on. A daily limit can reduce the amount available for a trade. A dash means the lot size was unavailable.</p>
<div id="controls"></div><section><table><thead><tr><th>Plan</th><th>Allowed</th><th>Most open</th><th>Trades</th><th>Wins</th><th>Added</th><th>Net USD</th><th>Worst day</th><th>Drawdown</th></tr></thead><tbody id="results"></tbody></table></section>
<p><b>Drawdown</b> is the largest sampled fall from an equity high in dollars. Added counts entries while another position was open. Extra entries need a new signal and no existing losing position. All periods end before 29 December 2026 UTC and overlap.</p>
<p>Cautious always keeps a $10 daily limit, a $2 combined risk cap and a 3× profit target. It appears only when those exit settings are selected. D uses exactly 0.10 lot. Both 500 indices require at least 0.20.</p>
<p>These historical estimates are not account profits. Minute bars miss intrabar moves, broker rejections and latency. A 5% peak equity stop applies. A positive result in a small sample does not establish profitability.</p>
<script>
const data=DATA;
const names={A:'A · $10',B:'B · $25',C:'C · $50',D:'D · 0.10 lot',Cautious:'Cautious'};
const filters={};
function filter(k,title,options){
 const lab=document.createElement('label');lab.textContent=title;
 const sel=document.createElement('select');filters[k]=sel;
 for(const [value,name] of options)sel.add(new Option(name,value));
 sel.onchange=render;lab.append(sel);document.querySelector('#controls').append(lab);
}
filter('symbol','Market',['Crash 100 Index','Boom 500 Index','Crash 500 Index'].map(x=>[x,x]));
filter('variant','Entry rule',[[2,'Spike pullback'],[1,'Support or resistance'],[3,'Double top or bottom']]);
filter('start','Period',[['2026-11-03','56 days'],['2026-12-01','28 days'],['2026-12-22','7 days'],['2026-12-28','1 day']]);
filter('daily','Daily limit',[[0,'Off'],[10,'$10']]);filter('target','Profit target',[[3,'3× risk'],[0,'Off']]);
function render(){
 const body=document.querySelector('#results');body.replaceChildren();
 for(const r of data.filter(x=>Object.entries(filters).every(([k,s])=>x[k]===s.value))){
  const tr=body.insertRow();
  for(const v of [names[r.plan],r.slots,r.maxOpen,r.trades,r.wins,r.adds,r.net,r.worstDay,r.drawdown]){
   const cell=tr.insertCell();cell.textContent=v||'—';if(v===r.net&&v)cell.className=+v<0?'loss':+v>0?'gain':'';
  }
 }
}
render()</script>"""
(root/'risk-comparison.html').write_text(page.replace('=DATA;', '='+json.dumps(rows,ensure_ascii=True).replace('<','\\u003c')+';'),encoding='utf8')
