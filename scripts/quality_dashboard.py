#!/usr/bin/env python3
"""Render four private JVM measurements to a self-contained HTML report on stdout."""
import argparse
from dataclasses import dataclass
from html import escape
import json
from pathlib import Path
import re
import sys

from spotbugs_delta import Trend, measure_pair, trend_pairs, unique_keys


@dataclass(frozen=True)
class Metrics:
    project: str
    revision: str
    platform: str
    nullaway: bool
    marked: int
    packages: int
    architecture: str
    tests: int

    def __post_init__(self):
        if (not isinstance(self.project, str) or not self.project.strip()
                or not re.fullmatch(r'[a-f0-9]{40}(?:[a-f0-9]{24})?', self.revision)
                or not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', self.platform)
                or type(self.nullaway) is not bool
                or any(type(v) is not int or v > 1_000_000_000 for v in (self.marked, self.packages, self.tests))
                or self.packages < 1 or not 0 <= self.marked <= self.packages
                or self.architecture not in ('pass', 'fail', 'unverified')
                or self.tests < 0 or (self.tests == 0) != (self.architecture == 'unverified')):
            raise ValueError('Invalid measurements')


def measurements(pairs: Path, metrics: Path) -> list[tuple[Trend, Metrics]]:
    with metrics.open('rb') as stream:
        raw = stream.read(65537)
    if len(raw) > 65536:
        raise ValueError('Oversized measurements')
    entries = json.loads(raw.decode('utf-8'), object_pairs_hook=unique_keys)
    if not isinstance(entries, list) or len(entries) != 4:
        raise ValueError('Expected four measurements')
    by_project = {row.project: row for row in (Metrics(**entry) for entry in entries)}
    rows = []
    for pair in trend_pairs(pairs):
        trend = measure_pair(*pair)
        if len(trend.project) > 256 or len(trend.version) > 64:
            raise ValueError('Oversized label')
        metrics_row = by_project.pop(trend.project, None)
        if metrics_row is None:
            raise ValueError('Missing or repeated project')
        rows.append((trend, metrics_row))
    return rows


STYLE = """
*{box-sizing:border-box}
body{margin:0;background:#f5f5ee;color:#162e32;font:1rem/1.5 system-ui,sans-serif;font-variant-numeric:tabular-nums}
main{width:min(72rem,94%);margin:2rem auto}
header,article{padding:clamp(1rem,3vw,2rem);border-radius:1rem}
header{background:#12363b;color:white;margin-bottom:1rem}
h1,h2,p,dl,dd{margin:0}
h1{font-size:clamp(1.7rem,5vw,3rem);letter-spacing:-.04em}
h2{font-size:1.13rem;overflow-wrap:anywhere}
section{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,26rem),1fr));gap:1rem}
article{background:white;border:1px solid #d5dfdd;break-inside:avoid}
small,dt,footer{color:#496261;font-size:.88rem}
strong{display:block;font-size:1.65rem;letter-spacing:-.03em}
header p:first-child{color:#a7e7cc;letter-spacing:.13em;font-size:.78rem;font-weight:bold}
header p:last-child{margin-top:.5rem}
article p{margin-top:.75rem}
dl{margin-top:1rem}
dl div{border-top:1px solid #e3e9e9;display:flex;flex-wrap:wrap;justify-content:space-between;padding:.48rem 0;gap:.3rem}
dd{font-weight:600;overflow-wrap:anywhere}
meter{width:100%;height:.85rem}
.fail{color:#a03315}.pass{color:#08634b}
footer{padding:1rem 0}
"""


def card(trend: Trend, scope: Metrics) -> str:
    architecture = {'pass': 'Passed', 'fail': 'Failed', 'unverified': 'Unverified'}[scope.architecture]
    status = 'fail' if trend.regressions else 'pass'
    priorities = ' / '.join(map(str, trend.priorities))
    eq = trend.equals_counts
    return f"""<article>
<h2>{escape(trend.project)}</h2>
<small>Platform {scope.platform} · SpotBugs {escape(trend.version)} · <code>{scope.revision[:12]}</code></small>
<p><strong>{trend.baseline} → {trend.current}</strong>
<span class="{status}">{trend.added} added · {trend.raised} raised · {trend.removed} removed</span></p>
<dl>
<div><dt>Scanned classes</dt><dd>{trend.base_classes} → {trend.classes}</dd></div>
<div><dt>Priority 1 / 2 / 3 / 4</dt><dd>{priorities}</dd></div>
<div><dt>Inherited equals</dt>
<dd>{eq.jooq} in jOOQ packages · {eq.elsewhere} elsewhere · {eq.unknown} unknown</dd></div>
<div><dt>Architecture</dt><dd class="{scope.architecture}">{architecture} · {scope.tests} tests</dd></div>
<div><dt>NullAway</dt><dd>{'Enabled' if scope.nullaway else 'Disabled'}</dd></div>
<div><dt>Marked packages</dt><dd>{scope.marked} / {scope.packages} ({scope.marked / scope.packages:.1%})</dd></div>
</dl>
<meter aria-label="Marked packages" value="{scope.marked}" max="{scope.packages}"></meter>
</article>"""


def render(rows: list[tuple[Trend, Metrics]]) -> str:
    before = sum(trend.baseline for trend, _ in rows)
    after = sum(trend.current for trend, _ in rows)
    p1 = sum(trend.priorities[0] for trend, _ in rows)
    regressions = sum(trend.regressions for trend, _ in rows)
    cards = ''.join(card(trend, scope) for trend, scope in rows)
    return f"""<!doctype html>
<html lang="en"><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>JVM quality trends</title><style>{STYLE}</style>
<main><header><p>PRIVATE · JVM QUALITY</p>
<h1>{before} → {after} findings</h1>
<p>SpotBugs · reviewed baseline → candidate · {regressions} new or raised · {p1} priority 1</p>
</header><section aria-label="Consumer measurements">{cards}</section>
<footer>SpotBugs counts warnings. Several warnings can describe the same field.
Inherited equals counts are included in the candidate total. Unknown means the primary class is unavailable or ambiguous.
Architecture results cover the selected tests. NullAway and @NullMarked scope come from the operator.
Package counts alone cannot prove successful compilation.</footer></main></html>"""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('pairs', type=Path)
    parser.add_argument('metrics', type=Path)
    args = parser.parse_args()
    try:
        rows = measurements(args.pairs, args.metrics)
    except (OSError, ValueError, RecursionError, TypeError):
        print('Invalid or incompatible local evidence', file=sys.stderr)
        return 2
    sys.stdout.buffer.write(render(rows).encode('utf-8'))
    return int(any(trend.regressions for trend, _ in rows))


if __name__ == '__main__':
    sys.exit(main())
