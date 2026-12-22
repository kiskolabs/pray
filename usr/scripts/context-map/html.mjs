import { createHash } from "node:crypto";
import { simulate } from "./simulate.mjs";
import { view } from "./view.mjs";
import { heatmap } from "./heatmap.mjs";

export function html(data, sets, limit, trials) {
  const payload = JSON.stringify({ data, sets, limit, trials }).replaceAll("<", "\\u003c");
  const chart = data.influence ? `,${heatmap.toString()}` : "";
  const script = `(${view.toString()})(${payload},${simulate.toString()}${chart});`;
  const digest = createHash("sha256").update(script).digest("base64");
  return `<!doctype html>
<html lang="en"><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'sha256-${digest}'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Pray · Context map</title>
<style>
*{box-sizing:border-box}
body{margin:0;background:#f6f7f5;color:#142d37;font:16px/1.5 system-ui,sans-serif}
main{width:min(100%,1150px);margin:auto;padding:clamp(14px,4vw,48px);overflow-wrap:anywhere}
header{border-top:5px solid #006862;padding-top:18px}
header small{color:#006862;text-transform:uppercase;letter-spacing:.14em;font-weight:700}
h1{font-size:clamp(34px,6vw,52px);margin:8px 0;letter-spacing:-.04em}
h2{font-size:24px;margin:26px 0 8px;letter-spacing:-.025em}
h3{margin:24px 0 8px}p{margin:6px 0 16px;color:#425969}
.scroll{overflow:auto;max-height:430px;border:1px solid #ccd9d7;border-radius:10px;background:white}
table{width:100%;border-spacing:3px;font-variant-numeric:tabular-nums;font-size:14px}
th,td{padding:9px;text-align:right;min-width:76px;background:#edf2f2}
thead th{position:sticky;top:0;background:#183c46;color:white;z-index:1}
th:first-child{text-align:left;min-width:148px;max-width:38vw}
tbody th{background:white}
.level1{background:#d2ede6}.level2{background:#93d0c4}.level3{background:#25766f;color:white}.level4{background:#004d49;color:white}
section{margin-top:30px;border-top:1px solid #b6c8c8}
button,select{max-width:100%;background:white;color:#005851;font:inherit;border:1px solid #8daea9;padding:7px 12px;border-radius:6px;cursor:pointer}
th button{border:0;text-align:left;padding:0;text-decoration:underline;text-underline-offset:3px}
button:hover,summary:hover{background:#d2ede6}button:disabled{opacity:.5;cursor:default}
#add{background:#005851;color:white}
.controls,#loaded{display:flex;align-items:end;gap:8px;flex-wrap:wrap;margin:10px 0}
label{display:block;font-weight:600;min-width:0}select{display:block;margin-top:5px;font-weight:400}
.columns{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(260px,100%),1fr));gap:16px}
summary{cursor:pointer;padding:7px 10px;background:white;border-bottom:1px solid #dde7e6}
.locations{white-space:pre-wrap;font:13px/1.6 monospace;max-height:220px;overflow:auto}
#trials select{margin-bottom:12px}
#influence tbody th{white-space:pre-wrap;font-weight:500}
#influence thead th{overflow-wrap:normal}
.decrease1{background:#ffefd6}.decrease2{background:#ffce86}.decrease3{background:#934800;color:white}.decrease4{background:#623000;color:white}
.attention1{background:#e8eaff}.attention2{background:#c2c9fc}
.attention3{background:#50519f;color:white}.attention4{background:#313271;color:white}
@media(max-width:640px){
 #influence table,#influence tbody{display:block}
 #influence thead{position:absolute;clip-path:inset(50%);width:1px;height:1px;overflow:hidden}
 #influence tr{display:grid;grid-template-columns:1fr 1fr;gap:3px;padding:4px}
 #influence tbody th{grid-column:1/-1;max-width:none;font-weight:600}
 #influence td{text-align:left}
 #influence td:before{display:block;content:attr(data-label);font-size:12px}
}
</style>
<main><header><small>Pray / Local analysis</small><h1>Context map</h1>
<p>Explore word frequency, repeated instructions and potential conflicts. Frequency alone cannot predict model behavior. Keep this file private.</p>
${trials ? '<a href="#trials">Jump to measured task outcomes ↓</a>' : ""}
</header><noscript>Enable JavaScript to explore this local report.</noscript></main>
<script>${script}</script></html>`;
}
