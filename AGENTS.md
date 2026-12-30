# Agent guide

A native Blood app that shows live traffic from Grafana. Start with [README.md](README.md).

- Run `./run.sh check` and `./run.sh test` before each commit. `blood guide` has the language guide.
- Names of a real network belong in its `place.json`, never in `src/`. The tests and `demo/` use invented names.
- The app only reads. Keep each question to Grafana short.
- An access log can hold personal data and tokens. Ask Loki only for counts, never for lines.
- Never print, log or save the Grafana token. It goes to `curl` over standard input.
