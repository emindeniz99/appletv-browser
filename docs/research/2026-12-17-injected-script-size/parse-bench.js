// JavaScriptCore's own parse cost of the base scripts in three forms, on the Mac.
// usage: jsc parse-bench.js -- <folder>   (macOS: /System/Library/Frameworks/JavaScriptCore.framework/
//        Versions/A/Helpers/jsc). <folder> holds dump/, v-strip/ and v-bun/, each 0.js to 8.js:
//        dump/ from measure-hook.patch, the others from compare-forms.mts.
// "new source each time" puts a distinct statement in front, so JSC's code cache cannot answer;
// "same source again" evaluates the identical text, as WebKit does in a page's second frame.
var root = arguments[0];
var window = {};
var dirs = ['dump', 'v-strip', 'v-bun'];
for (var d of dirs) {
  var all = [];
  for (var i = 0; i <= 8; i++) all.push(read(root + '/' + d + '/' + i + '.js'));
  var len = all.reduce(function(a, s) { return a + s.length; }, 0);
  function bench(unique) {
    var times = [];
    for (var r = 0; r < 40; r++) {
      var t0 = preciseTime();
      for (var i = 0; i <= 8; i++) {
        // the wrapped bodies return early without a page; what is left is the parse
        try { loadString((unique ? 'var __u' + r + '_' + i + '=0;' : '') + all[i]); } catch (e) {}
      }
      times.push((preciseTime() - t0) * 1000);
    }
    times.sort(function(a, b) { return a - b; });
    return times[20].toFixed(3);
  }
  print(d, 'chars', len, 'median ms, new source each time', bench(true), '| same source again', bench(false));
}
