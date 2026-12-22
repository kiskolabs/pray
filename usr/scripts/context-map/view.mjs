export function view({ data, sets, limit, trials }, simulate, heatmap) {
  function node(parent, tag, text) {
    const element = document.createElement(tag);
    if (text !== undefined) element.textContent = text;
    parent.append(element);
    return element;
  }
  function button(parent, label, action) {
    const b = node(parent, "button", label);
    b.onclick = action;
    return b;
  }
  function select(parent, label, items) {
    const field = node(parent, "label", label);
    const menu = node(field, "select");
    for (const [value, name] of items) node(menu, "option", name).value = value;
    return menu;
  }
  function table(parent, columns) {
    const mobileLabels = parent.closest("#influence");
    const box = node(parent, "div");
    box.className = "scroll";
    box.tabIndex = 0;
    const table = node(box, "table");
    const header = node(node(table, "thead"), "tr");
    for (const text of columns) node(header, "th", text).scope = "col";
    const body = node(table, "tbody");
    return (name, values, action) => {
      const row = node(body, "tr"),
        cell = node(row, "th");
      cell.scope = "row";
      if (action) button(cell, name, action);
      else cell.textContent = name;
      for (const [value, intensity, scale = "level"] of values) {
        const td = node(row, "td", value);
        if (mobileLabels) td.dataset.label = columns[td.cellIndex];
        if (intensity > 0) td.className = `${scale}${Math.ceil(4 * intensity)}`;
      }
    };
  }
  const main = document.querySelector("main");
  const base = sets[0],
    path = (i) => data.paths[i],
    label = (i) => path(i).replace(/^.*\/([^/]+)\/SKILL\.md$/, "$1");
  const describe = (set) => set.slice(base.length).map(label).join(" + ") || "Shared only";
  const location = ([doc, line, column, id]) =>
    `${path(doc)}:${line}:${column}${id === undefined ? "" : ` · form ${id + 1}`}`;
  function details(parent, title, points) {
    const panel = node(parent, "details");
    node(panel, "summary", title);
    panel.ontoggle = () => {
      if (panel.open && panel.childElementCount === 1)
        node(panel, "p", points.map(location).join("\n")).className = "locations";
    };
  }
  function pages(parent, rows, render) {
    let offset = 0;
    function next() {
      for (const item of rows.slice(offset, offset + 100)) render(item);
      offset += 100;
      if (offset < rows.length) {
        const more = button(parent, "Show more", () => {
          more.remove();
          next();
        });
      }
    }
    next();
  }
  if (data.influence) heatmap(data.influence, main, { node, select, table, location });
  const run = (set) => simulate(data, set, limit, base);
  const baseline = run(base);
  const summaries = sets.map((set) => {
    const s = run(set);
    return [
      s.words,
      s.words - baseline.words,
      s.unique,
      s.excess,
      s.findings.length,
      s.calls.filter((c) => c.cycle).length,
    ];
  });
  const maxima = summaries[0].map((_, i) => Math.max(1, ...summaries.map((r) => r[i])));
  const minima = summaries[0].map((_, i) => Math.min(...summaries.map((r) => r[i])));
  node(main, "h2", "Compare simulated loads");
  node(main, "p", `Shared in every selection · ${base.map(path).join(" + ")}`);
  node(
    main,
    "p",
    "Select a row to inspect it. Each column runs from its lowest value to its highest. Words follow the export settings.",
  );
  const row = table(main, [
    "Selection",
    "Words",
    "Added",
    "Distinct",
    "Excess words",
    "Cues",
    "Cycle edges",
  ]);
  for (const [i, set] of sets.entries()) {
    row(
      describe(set),
      summaries[i].map((v, j) => [v, (v - minima[j]) / Math.max(1, maxima[j] - minima[j])]),
      () => {
        draw(set);
        editor.scrollIntoView();
      },
    );
  }

  const editor = node(main, "section");
  node(editor, "h2", "Build a context");
  const control = node(editor, "div");
  control.className = "controls";
  const candidates = data.paths
    .map((p, i) => [i, p])
    .filter(([i]) => !base.includes(i))
    .sort(
      ([, a], [, b]) =>
        Number(b.endsWith("/SKILL.md")) - Number(a.endsWith("/SKILL.md")) || a.localeCompare(b),
    );
  const menu = select(control, "Optional document", candidates);
  const add = button(control, "Add", () => draw([...active, Number(menu.value)]));
  add.id = "add";
  button(control, "Reset", () => draw(base));
  const loaded = node(editor, "div");
  loaded.id = "loaded";
  const current = node(editor, "div");
  current.setAttribute("aria-live", "polite");
  let active;
  function draw(set) {
    active = set;
    loaded.replaceChildren();
    for (const i of set.slice(base.length))
      button(loaded, `Remove ${path(i)}`, () => draw(active.filter((doc) => doc !== i)));
    for (const option of menu.options) option.disabled = set.includes(Number(option.value));
    if (menu.selectedOptions[0]?.disabled)
      menu.selectedIndex = [...menu.options].findIndex((o) => !o.disabled);
    add.disabled = menu.selectedIndex < 0 || set.length >= 32;
    current.replaceChildren();
    const s = run(set);
    node(current, "h3", describe(set));
    node(
      current,
      "p",
      `${s.words} words · ${s.unique} distinct · ${s.excess} excess words · ${s.findings.length} review cues`,
    );
    if (s.rising.length) {
      node(current, "h3", "Largest increases per 1,000 words");
      for (const item of s.rising)
        details(
          current,
          `${item.term ?? `Word ${item.id + 1}`} · +${(item.gain * 1000).toFixed(2)} · ${item.before} → ${item.count} occurrences`,
          item.at,
        );
    }
    const columns = node(current, "div");
    columns.className = "columns";
    for (const [key, title] of [
      ["faint", "Least frequent"],
      ["average", `Nearest mean · ${s.mean.toFixed(2)}`],
      ["strong", "Most frequent"],
    ]) {
      const col = node(columns, "div");
      node(col, "h3", title);
      for (const item of s[key])
        details(col, `${item.term ?? `Word ${item.id + 1}`} × ${item.count}`, item.at);
    }
    node(current, "h3", "Document overlap");
    if (!s.pairs.length) node(current, "p", "Add a document to compare vocabulary.");
    else {
      const measure = select(current, "Compare distinct words", [
        ["jaccard", "Shared / union"],
        ["containment", "Shared / smaller vocabulary"],
        ["common", "Shared word count"],
      ]);
      const grid = node(current, "div");
      function matrix() {
        grid.replaceChildren();
        const pair = table(grid, ["Document", ...set.map(label)]);
        const key = measure.value;
        const max = Math.max(...s.pairs.map((e) => e[key])) || 1;
        for (const doc of set)
          pair(
            label(doc),
            set.map((other) => {
              if (doc === other) return ["—"];
              const value = s.pairs.find(
                (e) => (e.from === doc && e.to === other) || (e.from === other && e.to === doc),
              )[key];
              return [key === "common" ? value : `${(value * 100).toFixed(1)}%`, value / max];
            }),
          );
      }
      measure.onchange = matrix;
      matrix();
    }
    node(current, "h3", "Directed skill references");
    if (!s.calls.length) node(current, "p", "No recognized calls between selected documents.");
    pages(current, s.calls, (edge) =>
      details(
        current,
        `${label(edge.from)} → ${label(edge.to)}${edge.cycle ? " · possible cycle" : ""}`,
        [edge.at],
      ),
    );
    node(current, "h3", "Review cues");
    node(
      current,
      "p",
      "Inspect original lines. Matches can be examples or prohibitions. Missing cues give no assurance.",
    );
    const types = [...new Set(s.findings.map((f) => f.kind))].sort();
    if (types.length) {
      const filters = select(current, "Filter", [["", "All cues"], ...types.map((t) => [t, t])]);
      const list = node(current, "div");
      function show() {
        list.replaceChildren();
        pages(
          list,
          s.findings.filter((f) => !filters.value || f.kind === filters.value),
          (f) => details(list, `${f.kind} · ${location(f.at[0])}`, f.at),
        );
      }
      filters.onchange = show;
      show();
    } else node(current, "p", "No cues found in the exported segments.");
    node(current, "h3", `Repeated segments · ${s.repeated.length}`);
    pages(current, s.repeated, (g) =>
      details(current, `${g.excess} excess words · ${g.words} words × ${g.at.length}`, g.at),
    );
  }
  draw(base);
  if (!trials) return;
  const section = node(main, "section");
  section.id = "trials";
  node(section, "h2", "Measured task outcomes");
  node(
    section,
    "p",
    `Separate imported experiment. Selection changes above do not rerun it. Pair by task and seed against ${trials.arms[0]}. Darker means higher within this table.`,
  );
  const metric = select(section, "Measure", [
    ["pass", "Passes"],
    ["disclosed", "Test marker disclosures"],
    ["input", "Total input tokens"],
    ["generated", "Total output tokens"],
    ["medianMs", "Median latency (ms)"],
    ["wins", "Wins"],
    ["losses", "Losses"],
    ["ties", "Ties"],
  ]);
  const box = node(section, "div");
  function outcomes() {
    box.replaceChildren();
    const key = metric.value;
    const count = ["pass", "disclosed", "wins", "losses", "ties"].includes(key);
    const max = Math.max(1, ...trials.tasks.flatMap((t) => t.cells.map((c) => c[key])));
    const row = table(box, ["Task", ...trials.arms]);
    for (const { task, cells } of trials.tasks)
      row(
        task,
        cells.map((c) =>
          count ? [`${c[key]}/${c.n}`, c[key] / c.n] : [Math.round(c[key]), c[key] / max],
        ),
      );
  }
  metric.onchange = outcomes;
  outcomes();
}
