"""One-time load of the journal's older lines into Loki.

When Fluent Bit first started on Dec 2, Loki refused most older lines: it
only takes a line up to an hour older than the newest line of the same
stream. This job sends them again under an extra label, backfill="true",
which makes new streams that Loki accepts in time order. Queries such as
{unit="x.service"} match both. Minutes that Loki already holds are skipped
so nothing is sent twice; a minute counts as held when Loki has at least
90% of the journal's lines for it.

Loki answers queries for lines older than 3 hours from its stored chunks
only (query_ingesters_within), so the job asks Loki to flush its memory to
disk before it counts what Loki holds, and again before the closing check.
"""

import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter, defaultdict

LOKI = os.environ["LOKI_URL"]
END = int(os.environ["BACKFILL_END"])  # unix seconds, exclusive
RATE = int(os.environ.get("BACKFILL_BYTES_PER_SECOND", "1500000"))
BATCH = 1_000_000  # bytes of log text per push
JOURNAL_FILE = os.environ.get("JOURNAL_FILE")  # tests only
JOURNALCTL = os.environ.get("JOURNALCTL", "journalctl")
FIELDS = "MESSAGE,_SYSTEMD_UNIT,SYSLOG_IDENTIFIER,PRIORITY"
# Loki refuses lines older than one week (reject_old_samples_max_age), so
# the load starts an hour inside that limit.
OLDEST = int(time.time()) - 7 * 86400 + 3600


def journal():
    """Yield (ts_ns, labels, line) for each journal entry from OLDEST to END."""
    if JOURNAL_FILE:
        proc = None
        src = open(JOURNAL_FILE, "rb")
    else:
        cmd = [JOURNALCTL, "--output=json", "--output-fields=" + FIELDS,
               "--since=@%d" % OLDEST, "--until=@%d" % (END - 1),
               "--no-pager"]
        proc = subprocess.Popen(cmd, stdout=subprocess.PIPE)
        src = proc.stdout
    for raw in src:
        e = json.loads(raw)
        msg = e.get("MESSAGE")
        if isinstance(msg, list):
            msg = bytes(msg).decode("utf-8", "replace")
        if msg is None:
            continue
        ts_us = int(e["__REALTIME_TIMESTAMP"])
        if not OLDEST * 1_000_000 <= ts_us < END * 1_000_000:
            continue
        labels = {"job": "journal", "host": "desktop", "backfill": "true"}
        for field, name in (("_SYSTEMD_UNIT", "unit"),
                            ("SYSLOG_IDENTIFIER", "identifier"),
                            ("PRIORITY", "priority")):
            if isinstance(e.get(field), str) and e[field]:
                labels[name] = e[field]
        yield ts_us * 1000, labels, msg
    src.close()
    if proc is not None and proc.wait() != 0:
        sys.exit("journalctl failed")


def get(path, params):
    url = LOKI + path + "?" + urllib.parse.urlencode(params)
    with urllib.request.urlopen(url, timeout=120) as r:
        return json.load(r)


def flush():
    """Have Loki write what it holds in memory to disk, so queries see it."""
    req = urllib.request.Request(LOKI + "/flush", data=b"", method="POST")
    with urllib.request.urlopen(req, timeout=120):
        pass
    time.sleep(60)  # the flush runs in the background


def loki_minutes(start, end):
    """Lines per minute that Loki holds, from both kinds of stream."""
    held = {}
    q = 'sum(count_over_time({job="journal"}[1m]))'
    t = start
    while t < end:
        stop = min(t + 86400, end)  # one day per query
        r = get("/loki/api/v1/query_range",
                {"query": q, "start": t + 60, "end": stop, "step": 60})
        for series in r["data"]["result"]:
            for ts, v in series["values"]:
                held[int(float(ts)) - 60] = int(float(v))
        t = stop
    return held


def push(streams, stats):
    body = {"streams": [{"stream": dict(k), "values": v}
                        for k, v in streams.items()]}
    data = json.dumps(body).encode()
    for attempt in range(12):
        req = urllib.request.Request(
            LOKI + "/loki/api/v1/push", data=data,
            headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=120):
                return
        except urllib.error.HTTPError as err:
            if err.code == 400:
                stats["refused_pushes"] += 1
                print("refused:", err.read()[:300].decode("utf-8", "replace"))
                return
            wait = min(60, 2 ** attempt)
            print("push got HTTP %d, retrying in %ds" % (err.code, wait))
        except urllib.error.URLError as err:
            wait = min(60, 2 ** attempt)
            print("push failed (%s), retrying in %ds" % (err.reason, wait))
        time.sleep(wait)
    sys.exit("gave up after 12 tries")


def main():
    per_minute = Counter()
    first = None
    for ts_ns, _, _ in journal():
        sec = ts_ns // 1_000_000_000
        first = sec if first is None else min(first, sec)
        per_minute[sec - sec % 60] += 1
    if first is None:
        print("no journal lines between the start and end times")
        return
    start = first - first % 60
    flush()
    held = loki_minutes(start, END)
    send = {m for m, n in per_minute.items() if held.get(m, 0) < 0.9 * n}
    dupes = sum(held.get(m, 0) for m in send)
    unsent_gap = sum(max(0, n - held.get(m, 0))
                     for m, n in per_minute.items() if m not in send)
    print("journal: %d lines in %d minutes, from %s to %s UTC" % (
        sum(per_minute.values()), len(per_minute),
        time.strftime("%F %T", time.gmtime(start)),
        time.strftime("%F %T", time.gmtime(END))))
    print("loki already holds %d of them" % sum(held.get(m, 0)
                                                for m in per_minute))
    print("sending %d minutes, %d lines; %d lines may repeat, %d missing "
          "lines left in minutes Loki mostly holds" % (
              len(send), sum(per_minute[m] for m in send), dupes,
              unsent_gap))

    stats = Counter()
    streams = defaultdict(list)
    size = 0
    began = time.monotonic()
    for ts_ns, labels, line in journal():
        sec = ts_ns // 1_000_000_000
        if sec - sec % 60 not in send:
            continue
        streams[tuple(sorted(labels.items()))].append([str(ts_ns), line])
        size += len(line.encode())
        stats["lines"] += 1
        if size >= BATCH:
            push(streams, stats)
            stats["bytes"] += size
            streams, size = defaultdict(list), 0
            ahead = stats["bytes"] / RATE - (time.monotonic() - began)
            if ahead > 0:
                time.sleep(ahead)
    if streams:
        push(streams, stats)
        stats["bytes"] += size
    print("sent %d lines, %d bytes of text; %d pushes refused" % (
        stats["lines"], stats["bytes"], stats["refused_pushes"]))

    # Closing check: journal lines against Loki's lines, day by day (UTC).
    flush()
    held = loki_minutes(start, END)
    days = defaultdict(lambda: [0, 0])
    for m, n in per_minute.items():
        days[m - m % 86400][0] += n
    for m, n in held.items():
        if start <= m < END:
            days[m - m % 86400][1] += n
    for day in sorted(days):
        j, k = days[day]
        print("check %s: journal %d, loki %d (%.1f%%)" % (
            time.strftime("%F", time.gmtime(day)), j, k,
            100.0 * k / j if j else 100.0))
    if stats["refused_pushes"]:
        sys.exit("Loki refused %d pushes" % stats["refused_pushes"])


if __name__ == "__main__":
    main()
