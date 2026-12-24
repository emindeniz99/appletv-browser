"""Pages that time a selector's cost in the Mac's WebKit: style and layout with a sheet put in.

  python3 selector_cost.py <Browser/Resources/Autoconsent/compact-rules.json> <blocklist-badware.json> <out folder>

Open one in a WKWebView (scripts/remote/wk-page.swift); it is done when its title is "done", and
window.out holds the medians. prehide-<n>.html: the prehide's forms on n mixed elements. rows-<n>.html and
varied-<n>.html: the badware list on n children of one parent, equal or each with its own id and classes:
first style, a row put in at the front, a class changed on the first, 50 rows added at the end.
"""
import json
import sys
from pathlib import Path

HIDE = "{opacity:0 !important;z-index:-1 !important;pointer-events:none !important}"
NONE = "{display:none !important}"
CMD = "#cmdTextDisplay ~ *"
REWRITTEN = "#cmdTextDisplay ~ :is(:has(> #cmdTextDisplay) > *, :not(* > *))"


def split(text):
    """The selectors of a list, cut at the commas outside brackets and strings."""
    out, depth, quote, start, i = [], 0, "", 0, 0
    while i < len(text):
        c = text[i]
        if c == "\\":
            i += 1
        elif quote:
            quote = "" if c == quote else quote
        elif c in "\"'":
            quote = c
        elif c in "([":
            depth += 1
        elif c in ")]":
            depth -= 1
        elif c == "," and depth == 0:
            out.append(text[start:i].strip())
            start = i + 1
        i += 1
    return out + [text[start:].strip()]


PAGE = """<!doctype html><html><head><meta charset=utf-8><style>%s</style></head><body>%s<div id=list></div><script>
var V=%s,res={},names=Object.keys(V),L=document.getElementById('list'),c=0;%s
function flush(){getComputedStyle(document.body).color;document.body.offsetHeight;}
function T(f){f();var t=performance.now();flush();return performance.now()-t;}
function go(){names.forEach(function(k){(res[k]=res[k]||[]).push(one(k));});if(++c<9){setTimeout(go,20);return;}
 window.out=names.map(function(k){return k+': '+res[k][0].map(function(_,j){var x=res[k].map(function(r){return r[j]});
  x.sort(function(p,q){return p-q});return x[x.length>>1].toFixed(0)}).join(' | ')}).join('\\n');document.title='done';}
setTimeout(go,300);</script></body></html>"""
SHEET = "var s=document.createElement('style');s.textContent=V[k];document.head.appendChild(s);"


def main():
    rules, lists, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    sys.argv = ["server.py", "0", "/dev/null"]
    source = (Path(__file__).parent / "server.py").read_text().split("class Handler")[0]
    server = {}
    exec(source, server)
    data = json.loads(rules.read_text())
    generic = data["r"][slice(*data["index"]["genericRuleRange"])]
    parts = split(",".join(data["s"][i] for r in generic for i in (r[5] or [])))
    forms = {"none": "#q" + HIDE, "one :is() list": f":is({','.join(parts)})" + HIDE,
             "without :has()": f":is({','.join(p for p in parts if ':has(' not in p)})" + HIDE,
             "one rule each": "\n".join(p + HIDE for p in parts)}
    for n in (1000, 5000):
        run = ("L.appendChild(document.getElementById('t').content);flush();function one(k){var r=[T(function(){" + SHEET
               + "window.s=s;})];r.push(T(function(){window.s.remove();}));return r;}")
        (out / f"prehide-{n}.html").write_text(
            PAGE % (server["SHEET"], f"<template id=t>{server['mixed'](n)}</template>", json.dumps(forms), run))
    badware = ",".join(r["action"]["selector"] for r in json.loads(lists.read_text())
                       if r["action"].get("selector") and "if-domain" not in r["trigger"])
    forms = {"none": "#q" + NONE, "badware": badware + NONE, "without it": badware.replace(CMD + ", ", "") + NONE,
             "rewritten": badware.replace(CMD, REWRITTEN) + NONE}
    rows = {"rows": "'<div>Row '+i+'</div>'",
            "varied": "'<div id=v'+i+' class=\"row row-'+(i%97)+' k'+(i%31)+'\"><a href=#>Row '+i+'</a></div>'"}
    for kind, row in rows.items():
        for n in (1000, 5000, 15000):
            run = (f"var h='';for(var i=0;i<{n};i++)h+={row};function one(k){{" + SHEET + "L.innerHTML='';flush();var r=["
                   "T(function(){L.innerHTML=h;}),T(function(){L.insertBefore(document.createElement('div'),L.firstChild);}),"
                   "T(function(){L.children[1].className='hot';}),"
                   "T(function(){for(var i=0;i<50;i++)L.appendChild(document.createElement('div')).textContent='x';})];"
                   "s.remove();return r;}")
            (out / f"{kind}-{n}.html").write_text(PAGE % ("", "", json.dumps(forms), run))


main()
