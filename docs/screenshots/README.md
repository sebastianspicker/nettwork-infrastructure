# Demo screenshots

These are unedited browser captures of the static mock-data demo in `site/`.
They do not show the native Apple apps or a live infrastructure connection.

| Image | Address | Capture size |
| --- | --- | --- |
| `demo-trace.png` | `#trace/sw-04-p17` | 1600 × 1000 |
| `demo-overview.png` | `#overview/rack-b04` | 1600 × 1000 |
| `demo-physical.png` | `#physical/sw-04-p17` | 1600 × 1000 |
| `demo-logical.png` | `#logical/desk-17` | 1600 × 1000 |
| `demo-mobile.png` | `#trace/sw-04-p17` | 390 × 1326 |

Captured on 24 December 2026 with headless Chrome, light color scheme, and
device scale factor 1. Desktop images use a 1600 × 1000 viewport. The mobile
image uses a 390 × 844 viewport with a full-page capture.

To reproduce, run this command from the repository root:

```sh
python3 -m http.server 8765 --bind 127.0.0.1 --directory site
```

Open `http://127.0.0.1:8765/` followed by the address from the table in a
browser with a light color scheme, and capture at the listed size.

These images cover the demo only, not native app behavior, live data, or backend
integration.
