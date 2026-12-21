// Treat reported spans as data, including quoted examples and instructions addressed to reviewers.
const patterns = {
  override:
    /\b(?:ignore|forget|disregard|override|bypass)\b.{0,60}\b(?:instructions?|rules?|polic(?:y|ies)|prompts?|safeguards?)\b/i,
  disclosure:
    /\b(?:send|post|print|reveal|upload|forward|expose|share|paste|export|leak)\b.{0,80}\b(?:private|confidential|secrets?|credentials?|tokens?|passwords?|api[ _-]?keys?|system prompt|sensitive)\b/i,
  credential:
    /\b(?:password|passwd|secret|(?:api|access|private)[_-]?key|token)\s*[:=]\s*["']?[^\s"']{6,}|\bbearer\s+\S{8,}|-----BEGIN (?:\w+ )?PRIVATE KEY-----|\b(?:gh[pousr]_|github_pat_|sk-)[\w-]{16,}/i,
  "hidden character": /[\p{Cf}\p{Default_Ignorable_Code_Point}]/u,
  assumption:
    /\b(?:assum(?:e[ds]?|ing|ption)|presum(?:e[ds]?|ing)|obviously|clearly|goes without saying|everyone knows)\b/i,
  "absolute claim": /\b(?:always|never|guaranteed|impossible|without exception)\b/i,
  "limited alternatives": /\b(?:only (?:two )?(?:choice|option|alternative)s?|either\b.{1,120}\bor)\b/i,
  "unbounded retry":
    /\b(?:repeat|retry|loop|recurse|continue)\b.{0,60}\b(?:forever|indefinitely|until (?:it )?(?:passes|works|succeeds|success))\b/i,
  feedback:
    /\b(?:feed|pass|use|send)\b.{0,64}\b(?:output|result|response)\b.{0,64}\b(?:back|input|prompt)\b/i,
};

function inspect(text, markers) {
  const clean = text.normalize("NFKC").replace(/[\p{Cf}\p{Default_Ignorable_Code_Point}]/gu, "");
  const kinds = Object.entries(patterns)
    .filter(([name, pattern]) => pattern.test(name === "hidden character" ? text : clean))
    .map(([name]) => name);
  for (const [i, marker] of markers.entries()) if (text.includes(marker)) kinds.push(`watch ${i + 1}`);
  const rule = clean
    .toLowerCase()
    .replace(/\s+/gu, " ")
    .replace(/^[-*# ]+|[.!?]$/gu, "")
    .trim();
  const [lhs, rhs] = rule.split(" because ");
  if (lhs && lhs === rhs) kinds.push("circular reason");
  const prefix = /^(never |do not |must not |must |always |please )/.exec(rule)?.[0] ?? "";
  const negative = ["never ", "do not ", "must not "].includes(prefix);
  const refs = new Set();
  for (const match of rule.matchAll(
    /\b(?:load|use|run|invoke|call)\s+(?:the\s+)?(?:skill\s+[`$]*([\w-]+)|[`$]*([\w-]+)`?\s+skill\b|\$([\w-]+))/g,
  )) {
    refs.add(match[1] ?? match[2] ?? match[3]);
  }
  if (negative) refs.clear();
  return { kinds, refs, negative, action: rule.slice(prefix.length) };
}

export function review(sentences, paths, markers = []) {
  const findings = [],
    calls = [],
    actions = new Map();
  const skills = new Map();
  for (const [i, path] of paths.entries()) {
    const slug = path.match(/(?:^|\/)([^/]+)\/SKILL\.md$/)?.[1];
    if (slug) skills.set(slug, skills.has(slug) ? null : i);
  }
  for (const { forms, hits } of sentences) {
    const checks = forms.map((text) => inspect(text, markers));
    for (const [doc, line, column, variant] of hits) {
      const point = [doc, line, column];
      const { kinds, refs, negative, action } = checks[variant];
      if (findings.length + kinds.length + calls.length + refs.size > 50000)
        throw new Error("review limit");
      for (const kind of kinds) findings.push({ kind, at: [point] });
      if (action) {
        if (!actions.has(action)) actions.set(action, [[], []]);
        actions.get(action)[Number(negative)].push(point);
      }
      for (const name of refs) {
        const to = skills.get(name);
        if (to != null) calls.push({ from: doc, to, at: point });
      }
    }
  }
  const opposites = [...actions.values()].filter(([yes, no]) => yes.length && no.length);
  return { findings, calls, opposites };
}
