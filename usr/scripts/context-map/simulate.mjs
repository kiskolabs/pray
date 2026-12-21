// Shared by the JSON command and the self-contained HTML report.
export function simulate(data, loaded, limit, base) {
  const active = new Map(loaded.map((doc, i) => [doc, i]));
  const position = (a, b) => active.get(a[0]) - active.get(b[0]) || a[1] - b[1] || a[2] - b[2];
  const first = (a, b) => position(a.at[0], b.at[0]);
  const shared = new Set(base);
  const selected = ([doc]) => active.has(doc);
  const vocab = new Map(loaded.map((doc) => [doc, new Set()]));
  const ranked = [];
  let words = 0,
    sharedWords = 0;
  for (const [id, entry] of data.terms.entries()) {
    const at = [];
    let before = 0;
    for (const [doc, line, column] of entry.hits)
      if (active.has(doc)) {
        vocab.get(doc).add(id);
        if (shared.has(doc)) before++;
        at.push([doc, line, column]);
      }
    if (at.length) {
      words += at.length;
      sharedWords += before;
      ranked.push({ id, term: entry.term, count: at.length, before, at: at.sort(position) });
    }
  }
  const mean = words / ranked.length;
  for (const item of ranked)
    item.gain = (item.count * sharedWords - item.before * words) / (words * sharedWords);
  const rising = ranked
    .filter((item) => item.gain > 0)
    .sort((a, b) => b.gain - a.gain || first(a, b))
    .slice(0, limit);
  const strongest = (a, b) => b.count - a.count || first(a, b);
  const strong = ranked.sort(strongest).slice(0, limit);
  const faint = ranked.sort((a, b) => a.count - b.count || first(a, b)).slice(0, limit);
  const average = ranked
    .sort((a, b) => Math.abs(a.count - mean) - Math.abs(b.count - mean) || first(a, b))
    .slice(0, limit);
  const pairs = [];
  for (const [i, from] of loaded.entries())
    for (const to of loaded.slice(i + 1)) {
      const a = vocab.get(from),
        b = vocab.get(to);
      let common = 0;
      for (const key of a.size < b.size ? a : b) if (a.has(key) && b.has(key)) common++;
      pairs.push({
        from,
        to,
        common,
        jaccard: common / (a.size + b.size - common),
        containment: common / Math.min(a.size, b.size),
      });
    }

  let excess = 0;
  const findings = data.findings.filter((f) => selected(f.at[0]));
  const repeated = [];
  for (const group of data.groups) {
    const at = group.hits.filter(selected);
    if (at.length < 2) continue;
    at.sort(position);
    const weight = group.words * (at.length - 1);
    excess += weight;
    repeated.push({ words: group.words, excess: weight, at });
    if (at.some((hit) => hit[3] !== at[0][3])) findings.push({ kind: "changed literals", at });
  }
  for (const [yes, no] of data.opposites) {
    const positive = yes.filter(selected),
      negative = no.filter(selected);
    if (positive.length && negative.length)
      findings.push({ kind: "opposite directives", at: [...positive, ...negative] });
  }
  const calls = data.calls.filter((edge) => active.has(edge.from) && active.has(edge.to));
  const links = new Map(loaded.map((doc) => [doc, new Set()]));
  for (const { from, to } of calls) links.get(from).add(to);
  for (const from of loaded) {
    const reached = links.get(from);
    for (const to of reached) for (const next of links.get(to)) reached.add(next);
  }
  return {
    loaded,
    words,
    unique: ranked.length,
    mean,
    strong,
    average,
    faint,
    rising,
    pairs,
    excess,
    repeated: repeated.sort((a, b) => b.excess - a.excess || first(a, b)),
    calls: calls.map((edge) => ({ ...edge, cycle: links.get(edge.to).has(edge.from) })),
    findings,
  };
}
