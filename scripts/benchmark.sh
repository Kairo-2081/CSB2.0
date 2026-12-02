#!/usr/bin/env bash
# Benchmarks: the size of the built app as a browser downloads it (gzipped), and Lighthouse
# scores for mobile and desktop.
#
#   ./scripts/benchmark.sh                  # bundle size + Lighthouse on the live site
#   ./scripts/benchmark.sh http://localhost:4173/   # Lighthouse on another URL
#   SKIP_BUILD=1 ./scripts/benchmark.sh     # reuse an existing dist/
#   SKIP_LIGHTHOUSE=1 ./scripts/benchmark.sh  # bundle size only
#
# Needs Node 18+ and Google Chrome or Chromium (set CHROME_PATH if it isn't found).
# Lighthouse numbers depend on the machine and network you run it from; the README's numbers
# come from Google PageSpeed Insights, which runs Lighthouse on Google's servers.
set -euo pipefail
cd "$(dirname "$0")/.."
URL="${1:-https://csb2-sg-yhv2.onrender.com/}"

echo "== Bundle (gzipped, as the browser downloads it)"
if [ -z "${SKIP_BUILD:-}" ]; then
  [ -d node_modules ] || npm ci --no-audit --no-fund --loglevel=error
  npx vite build --logLevel error >/dev/null
fi
node -e '
const fs = require("fs"), path = require("path"), zlib = require("zlib");
const files = [];
(function walk(d) { for (const f of fs.readdirSync(d)) { const p = path.join(d, f);
  if (fs.statSync(p).isDirectory()) walk(p); else if (/\.(js|css|html)$/.test(f)) files.push(p); } })("dist");
let total = 0; const rows = files.map(p => { const g = zlib.gzipSync(fs.readFileSync(p)).length; total += g; return [p, g]; });
rows.sort((a, b) => b[1] - a[1]).slice(0, 8).forEach(([p, g]) => console.log(`  ${(g / 1024).toFixed(1).padStart(7)} KB  ${p}`));
console.log(`  ${(total / 1024).toFixed(1).padStart(7)} KB  total, ${files.length} files`);
'

[ -n "${SKIP_LIGHTHOUSE:-}" ] && exit 0
echo "== Lighthouse: $URL"
curl -s -o /dev/null -m 90 "$URL" || true   # wake the server first, so a cold start is not measured
for form in mobile desktop; do
  out="$(mktemp)"
  npx --yes lighthouse@13 "$URL" --quiet --output=json --output-path="$out" \
    --chrome-flags="--headless=new --no-sandbox" $([ "$form" = desktop ] && echo --preset=desktop) >/dev/null 2>&1 \
    || { echo "  $form: Lighthouse failed (is Chrome installed? set CHROME_PATH)"; continue; }
  node -e '
const r = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")), c = r.categories, a = r.audits;
const s = k => c[k] ? Math.round(c[k].score * 100) : "-";
console.log(`  ${process.argv[2].padEnd(8)} performance ${s("performance")}, accessibility ${s("accessibility")}, best practices ${s("best-practices")}, SEO ${s("seo")}; LCP ${a["largest-contentful-paint"].displayValue}, TBT ${a["total-blocking-time"].displayValue}, CLS ${a["cumulative-layout-shift"].displayValue}`);
' "$out" "$form"
  rm -f "$out"
done
