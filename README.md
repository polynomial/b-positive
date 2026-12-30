# b-positive

A live picture of a production network, in the style of InterMapper. It follows the traffic from the
Internet through the public endpoints, load balancers, gateways and services, to the Kafka topics, their
readers, and the S3 buckets and databases that the Flink jobs fill. All numbers come from Grafana, and the
app only reads.

![The whole network of an invented shop](docs/network.png)

It is a native program, written in [Blood](https://blood-lang.org). The pictures show an invented shop. Its
sister [a-negative](https://github.com/polynomial/a-negative) is a map of AWS accounts.

## Try it

**With Docker**, in your browser:

```sh
docker run --rm -p 127.0.0.1:6080:6080 ghcr.io/polynomial/b-positive
```

Then open the address that it prints. The address holds a password that is new each time. The app needs no
graphics card, but it keeps about two processor cores busy, because the picture moves all the time. The
connection has no TLS, so keep the `127.0.0.1` in the command.

**With [Nix](https://nixos.org/download/)** and flakes, in a window of its own:

```sh
git clone https://github.com/polynomial/b-positive.git
cd b-positive
./run.sh --demo
```

`run.sh` starts the Nix shell by itself. The first time, that compiles the Blood compiler from source, which took about five minutes on an Apple
silicon Mac. After that it takes seconds. On Linux, the app also needs a Vulkan driver.

The demo asks nothing and needs no account.

The window was tried on macOS on Apple silicon, and in the container. The Nix shell on Linux was tried only
for pictures without a window.

## Show your own network

It fits a network on AWS and Kubernetes, with Istio gateways, Kafka, and optionally Flink with Iceberg
tables, where Grafana can reach Mimir or Prometheus, Loki, CloudWatch and Graphite. Leave out what you do
not have, and the app does not ask for it.

1. Copy [`demo/place.json`](demo/place.json) to `place.json`, and put in your own names.
   [`src/place.blood`](src/place.blood) describes each field.
2. Add the uid of each data source, which the demo leaves out. Grafana shows it in the address of the
   data source's settings page:

   ```json
   "mimir": "...", "loki": "...", "cloudwatch": "...", "graphite": "..."
   ```

3. If your services count their Kafka messages in Graphite, describe the names of those counters:

   ```json
   "counters": {
     "sent": "prod.SERVICE.kafka.sent.TOPIC.count",
     "sizes": "prod.SERVICE.kafka.sent.TOPIC.mean_bytes",
     "read": "prod.SERVICE.kafka.read.TOPIC.count"
   }
   ```

   `SERVICE` and `TOPIC` stand where the names are. `CLASS` can stand for one more word that differs.
4. Set `GRAFANA_TOKEN` to the token of a Grafana service account that can query data sources. It needs
   no write access. The app passes it to `curl` over standard input, so it is not in the list of
   processes. The token goes to the address in `place.json`, so use only a file that you trust. The app
   refuses an `http://` address, unless it is on this computer.
5. Run `./run.sh --probe` to see as text what each source answers, then `./run.sh`.

In the container, that is:

```sh
docker run --rm -p 127.0.0.1:6080:6080 -e GRAFANA_TOKEN -v "$PWD/place.json:/app/place.json:ro" \
  ghcr.io/polynomial/b-positive
```

The questions to Grafana are in `src/readings*.blood`. Your metrics can have other names or labels.
Change the question there. The app expects:

- in Mimir, the standard metrics of Istio, cAdvisor and Flink, and those of Netdata for the brokers,
- in Loki, an access log of JSON lines with `host` and `bytes_sent`, and a label `component` with the name
  of the gateway.

## Read it

- **The width of a line is its bits per second.** Each step in width is ten times as much.
- **The dots are requests, messages, rows or connections.** Closer and faster is more, and they run
  the way the traffic goes. Their speed is a scale, not the real speed.
- Point at a station or a line to see only its traffic. Click it for its numbers and their source.
- Scroll to zoom, drag to move, and press ⌘0 (Ctrl+0 on Linux) to see everything again.
- Click the lamp at the top right to see how old each number is, and what is not known.
- An orange mark means that at least 1% of the requests failed with a 5xx.

![One bucket, its tables, and the job that fills it](docs/bucket.png)

## Where the numbers come from

| Numbers | From | Every |
|---|---|---|
| Gateways to services: hits, bytes, 5xx | Istio, in Mimir | 30 s |
| Load balancers, NAT, CloudFront | CloudWatch, about 4 minutes late | 60 s |
| Public hostnames | Counts over the gateways' access log in Loki. The app never reads a log line | 300 s |
| Messages per service and topic | The services' own counters, in Graphite | 60 s |
| Flink jobs: what they read and write | Mimir | 120 s |
| Size of the S3 buckets | CloudWatch, which gets it once a day | 3600 s |
| Brokers, pods | Mimir | 60 s |

After a failure the app keeps the older numbers, says which source is missing, and doubles its wait.

Know this before you quote a number:

- A network load balancer does not count requests. Its hits/s come from the gateway behind it.
- Bits per second of a public hostname are its answers only, without headers. The load balancer counts
  requests, headers and TLS too, so it shows more than its hostnames together. The total at
  **Internet** uses the load balancers' count.
- Bits per second of a topic are an estimate: messages, times their mean size, times what compression
  leaves of the messages that Flink reads. Without Flink, it is the size before compression. For the Flink jobs themselves the bytes are measured.
- Rows and bytes into an S3 bucket are those of the files that a Flink job committed to its Iceberg
  tables, as a mean of the last 15 minutes. One message can become rows in several tables.
- Checkpoints are an estimate: the size of the last one, times how often the job makes one.
- Which machine sent the traffic through NAT is not measured, so it comes from the network as a whole.

## Work on it

```sh
./run.sh check                                  # types and lint
./run.sh test                                   # tests, on an invented network
./run.sh --probe --keep readings.json           # every number as text, and saved
./run.sh --shot out.png readings=readings.json  # a picture without a window
```

| File | What it does |
|---|---|
| `src/place.blood` | The settings file |
| `src/ask.blood` | Asks Grafana, through `curl` |
| `src/readings*.blood` | What Mimir, Loki, CloudWatch and Graphite answer, as plain numbers |
| `src/feed.blood` | Keeps the numbers fresh, on a second thread |
| `src/net.blood` | Makes stations and lines from the numbers, and places them |
| `src/live.blood` | The state of the app, and what each message does to it |
| `src/view.blood`, `src/kit.blood`, `src/look.blood`, `src/cam.blood` | Drawing |
| `src/probe.blood`, `src/shot.blood`, `src/main.blood` | Text output, pictures, and the window |

New to Blood? `blood guide` prints the language guide. Blood is not in nixpkgs yet, so its package is in
[`nix/blood`](nix/blood/package.nix).
