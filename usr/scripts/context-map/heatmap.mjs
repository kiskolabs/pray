export function heatmap(study, parent, { node, select, table, location }) {
  const section = node(parent, "section");
  section.id = "influence";
  node(section, "h2", "Instruction influence");
  const { model, order, rules, tasks } = study;
  node(
    section,
    "p",
    `${model} · Options ${order.split("").join(" or ")} · Each test changes one instruction. Simulated loads below do not affect these measurements.`,
  );
  const controls = node(section, "div");
  controls.className = "controls";
  const menu = select(
    controls,
    "Task",
    tasks.map(({ task }, i) => [i, task]),
  );
  const result = node(section, "div");
  result.setAttribute("aria-live", "polite");
  const max = Math.max(...tasks.flatMap(({ cells }) => cells.map((c) => c.attention ?? 0)));
  const percent = (n) => `${(100 * n).toFixed(2)}%`;
  const delta = (n) => `${n > 0 ? "+" : ""}${(100 * n).toFixed(2)} pp`;
  function draw() {
    const { input, expected, before, probability, cells } = tasks[Number(menu.value)];
    result.replaceChildren();
    node(result, "h3", `Original choice ${before} · Expected ${expected}`);
    node(
      result,
      "p",
      `${input} input tokens · ${percent(probability)} probability of ${expected} among A and B before edits`,
    );
    const row = table(result, [
      "Instruction",
      "Tokens",
      "Attention",
      "After edit",
      `Change in P(${expected})`,
    ]);
    for (const [i, { at, text, tokens }] of rules.entries()) {
      const { attention, after, delta: change } = cells[i];
      const values = [
        [tokens],
        [
          attention === undefined ? "—" : percent(attention),
          max && attention ? attention / max : 0,
          "attention",
        ],
        [after],
        [delta(change), Math.abs(change), change < 0 ? "decrease" : "level"],
      ];
      row(text ? `${text}\n${location(at)}` : location(at), values);
    }
    node(
      result,
      "p",
      "Changes are in percentage points (pp) for the original expected answer. Teal shows increases and amber shows decreases. An edit may change the correct answer.",
    );
    node(
      result,
      "p",
      cells[0].attention === undefined
        ? "— No attention measurements for this task."
        : `Purple shows each instruction’s share of attention across the full input before edits. The scale runs from 0 to ${percent(max)} across tasks. High attention alone cannot establish influence.`,
    );
  }
  menu.onchange = draw;
  draw();
}
