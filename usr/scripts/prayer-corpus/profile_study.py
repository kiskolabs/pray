"""Measure experimental reader copies locally. Only --preview emits file text."""
import argparse
from collections import Counter
import json
from pathlib import Path
import resource
import sys
import time

from marker_study import coverage, snapshot
from reader_profiles import PROFILES, SHORT, project_copy


def fit(bounds, cutoff, fits):
    counts = Counter(coverage(bounds, cutoff))
    return dict(fits=fits, complete=counts["complete"], partial=counts["partial"],
                outside=counts["outside"])


def measure(raw, doc, name, keep, byte_budget, encoders, token_budget, short_banner=False):
    start, cpu = time.perf_counter_ns(), time.process_time_ns()
    body, bounds = project_copy(raw, doc, name, keep if name == "select" else (), short_banner)
    row = dict(profile=name, short_banner=short_banner, bytes=len(body), fragments=len(bounds))
    if byte_budget is not None:
        row["byte_fit"] = fit(bounds, byte_budget, len(body) <= byte_budget)
    for key, encoder in encoders.items():
        tokens = encoder.encode_ordinary(body.decode())
        row[key] = len(tokens)
        if token_budget is not None:
            cutoff = len(encoder.decode_bytes(tokens[:token_budget]))
            row[key + "_fit"] = fit(bounds, cutoff, len(tokens) <= token_budget)
    row["wall_us"] = (time.perf_counter_ns() - start) // 1000
    row["cpu_us"] = (time.process_time_ns() - cpu) // 1000
    row["peak_rss_bytes"] = (resource.getrusage(resource.RUSAGE_SELF).ru_maxrss *
                             (1 if sys.platform == "darwin" else 1024))
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("layout", type=Path)
    parser.add_argument("file", type=Path)
    parser.add_argument("--profile", choices=(*PROFILES, "guide"), action="append")
    parser.add_argument("--keep", action="append", default=[], metavar="ID",
                        help="keep a marker pair in the select profile, repeat for more")
    parser.add_argument("--preview", action="store_true", help="print one private copy to stdout")
    parser.add_argument("--short-banner", action="store_true",
                        help="replace only the stock AGENTS.md banner with a file hint")
    parser.add_argument("--samples", type=int, default=3)
    parser.add_argument("--budget-bytes", type=int)
    parser.add_argument("--budget-tokens", type=int, help="enable o200k_base and cl100k_base")
    args = parser.parse_args()
    choices = SHORT if args.short_banner else PROFILES
    names = args.profile or [name for name in choices if name != "select" or args.keep]
    if set(names) - set(choices):
        parser.error("guide requires --short-banner, which supports source, notice, count, guide and select")
    if bool(args.keep) != ("select" in names):
        parser.error("--keep requires select and select requires at least one --keep ID")
    if any(n is not None and n < 1 for n in (args.budget_bytes, args.budget_tokens)):
        parser.error("budgets must be positive")
    if args.preview and (len(names) != 1 or args.budget_tokens or args.budget_bytes):
        parser.error("preview requires one profile and no budgets")
    try:
        raw, doc = snapshot(parser, args)
        if args.preview:
            sys.stdout.buffer.write(project_copy(raw, doc, names[0], args.keep, args.short_banner)[0])
            return
        encoders = {}
        if args.budget_tokens:
            import tiktoken
            encoders = {key: tiktoken.get_encoding(key) for key in ("o200k_base", "cl100k_base")}

        def sample(name):
            return measure(raw, doc, name, args.keep, args.budget_bytes, encoders, args.budget_tokens, args.short_banner)

        for name in names:
            sample(name)
        for i in range(args.samples):
            for name in (names if i % 2 == 0 else reversed(names)):
                print(json.dumps(sample(name)))
    except ImportError:
        parser.error("token measurements require tiktoken and cached vocabularies")
    except (OSError, KeyError, TypeError, ValueError, IndexError):
        parser.error("check the file, layout, selected IDs and drift before retrying")


if __name__ == "__main__":
    main()
