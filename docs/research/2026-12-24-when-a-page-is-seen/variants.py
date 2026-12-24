"""autoconsent as the note compares it, for the build with clock.patch (-WBCostJS <file>).

  python3 variants.py <Browser/Resources/Autoconsent/autoconsent.playwright.js> <out folder>

Every variant writes the times of its own steps into data-wb on the page's root element, 1 s after the
load. base: the prehide as one :is() list (a space before it keeps the app from splitting it), as before
the change; fix: as the app has it now, one rule for each selector; later: base, but the search waits for
a drawn frame; fixlater: both.
"""
import sys
src=open(sys.argv[1]).read()
def r(s,a,b):
    assert s.count(a)==1,(s.count(a),a); return s.replace(a,b)
MARK='''window.__m = []; window.__k = function(n) { window.__m.push(n + '=' + performance.now().toFixed(1)); };
__k('script'); document.addEventListener('DOMContentLoaded', function() { __k('dcl'); });
addEventListener('load', function() { setTimeout(function() { document.documentElement.dataset.wb = __m.join(' '); }, 1000); });
'''
s=MARK+src+"\n__k('scriptEnd');\n"
s=r(s,'case "initResp":\n          this.initialize(message.config, message.rules);','case "initResp":\n          __k("init"); this.initialize(message.config, message.rules); __k("initEnd");')
s=r(s,'const foundCmps = await this.findCmp(this.config.detectRetries);','__k("search"); const foundCmps = await this.findCmp(this.config.detectRetries);')
s=r(s,'      this.detectHeuristics();\n      if (foundCMPs.length === 0 && retries > 0) {','      __k("found"); this.detectHeuristics(); __k("scanned");\n      if (foundCMPs.length === 0 && retries > 0) {')
s=r(s,'await Promise.all(ruleGroup.map(runDetectCmp));','const __p = ruleGroup.map(runDetectCmp); if (ruleGroup.length) __k("tried"); await Promise.all(__p);')
s=r(s,'    prehideElements() {','    prehideElements() { __k("prehide");')
s=r(s,'    undoPrehide() {\n      this.updateState','    undoPrehide() { __k("unhide");\n      this.updateState')
PRE='this.autoconsentInstance.sendContentMessage({ type: "wbPrehide", css: `:is(${selector}) { ${getHidingStyle("opacity")} } ` });'
def css(expr): return r(s,PRE,'this.autoconsentInstance.sendContentMessage({ type: "wbPrehide", css: %s });'%expr)
H='getHidingStyle("opacity")'
V={'base':css('` :is(${selector}) { ${%s} } `'%H),'fix':s}
LATER='''window.requestIdleCallback = function(callback, options) { var ran = false;
 function run() { if (!ran) { ran = true; callback({didTimeout: false, timeRemaining: function() { return 0; }}); } }
 if (document.visibilityState === 'hidden') { setTimeout(run, 0); return 0; }
 requestAnimationFrame(function() { setTimeout(run, 0); }); setTimeout(run, (options && options.timeout) || 500); return 0; };
'''
V['later']=LATER+V['base']; V['fixlater']=LATER+V['fix']
for k,v in V.items(): open(f'{sys.argv[2]}/{k}.js','w').write(v)
