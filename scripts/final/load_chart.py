"""Turn the raw load_transfers.py lines into a CSV table and a small SVG chart (stdlib only)."""
import ast, csv, sys

raw, csv_path, svg_path = sys.argv[1:4]
rows = [ast.literal_eval(l) for l in open(raw) if l.strip().startswith("{")]
with open(csv_path, "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0]))
    w.writeheader(); w.writerows(rows)
for r in rows:
    print(f"concurrency {r['concurrency']:>2}: {r['requests_per_second']:>7} req/s  "
          f"median {r['median_ms']:>8} ms  p95 {r['p95_ms']:>8} ms  errors {r['errors']}")

W, H, L, B, T = 760, 360, 70, 60, 50
panel_w = (W - L - 40) / 2
def panel(x0, title, series, unit):
    top = max(v for _, vals in series for v in vals) * 1.15 or 1
    out = [f'<text x="{x0 + panel_w/2}" y="28" text-anchor="middle" font-size="15" font-weight="600">{title}</text>']
    plot_h = H - B - T
    for i in range(5):
        y = T + plot_h - plot_h * i / 4
        out.append(f'<line x1="{x0}" x2="{x0+panel_w-20}" y1="{y}" y2="{y}" stroke="#e5e5e5"/>')
        out.append(f'<text x="{x0-6}" y="{y+4}" text-anchor="end" font-size="11" fill="#666">{top*i/4:.0f}</text>')
    groups = len(rows); gw = (panel_w - 20) / groups; bw = gw * 0.7 / len(series)
    for g, r in enumerate(rows):
        gx = x0 + g * gw + gw * 0.15
        for s, (name, vals) in enumerate(series):
            h = plot_h * vals[g] / top; x = gx + s * bw
            color = ["#2f6db5", "#e08a2c"][s]
            out.append(f'<rect x="{x:.1f}" y="{T+plot_h-h:.1f}" width="{bw-2:.1f}" height="{h:.1f}" fill="{color}"/>')
            out.append(f'<text x="{x+bw/2-1:.1f}" y="{T+plot_h-h-4:.1f}" text-anchor="middle" font-size="10">{vals[g]:g}</text>')
        out.append(f'<text x="{gx + len(series)*bw/2:.1f}" y="{T+plot_h+18}" text-anchor="middle" font-size="12">{r["concurrency"]} client{"s" if r["concurrency"]>1 else ""}</text>')
    for s, (name, _) in enumerate(series):
        color = ["#2f6db5", "#e08a2c"][s]
        out.append(f'<rect x="{x0 + s*130}" y="{H-22}" width="10" height="10" fill="{color}"/>'
                   f'<text x="{x0 + s*130 + 14}" y="{H-13}" font-size="12">{name} ({unit})</text>')
    return out
parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" font-family="Helvetica,Arial,sans-serif">',
         f'<rect width="{W}" height="{H}" fill="white"/>']
parts += panel(L, "Throughput", [("throughput", [r["requests_per_second"] for r in rows])], "req/s")
parts += panel(L + panel_w + 30, "Latency", [("median", [r["median_ms"] for r in rows]),
                                             ("p95", [r["p95_ms"] for r in rows])], "ms")
parts.append("</svg>")
open(svg_path, "w").write("\n".join(parts))
print("wrote", csv_path, svg_path)
