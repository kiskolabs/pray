interface Atom {
  mask: Set<number>;
  inverse: boolean;
  optional: boolean;
  repeat: boolean;
}

export function compile(pattern: unknown): Atom[] | undefined {
  if (typeof pattern !== "string" || !/^[ -~]{1,256}$/.test(pattern)) return;
  const chars = Array.from(pattern.replace(/^\^/, "").replace(/\$$/, ""));
  const atoms: Atom[] = [];
  while (chars.length) {
    const first = chars.shift()!;
    if ("\\(){}|^$]+*?".includes(first)) return;
    let inverse = first === ".";
    const mask = new Set<number>();
    if (first === "[") {
      inverse = chars[0] === "^";
      if (inverse) chars.shift();
      while (chars.length && chars[0] !== "]") {
        const start = chars.shift()!;
        if ("[\\".includes(start)) return;
        let last = start;
        if (chars[0] === "-") {
          chars.shift();
          last = chars.shift()!;
          if (!last || last < start || "[]\\".includes(last)) return;
        }
        for (let code = start.charCodeAt(0); code <= last.charCodeAt(0); code++)
          mask.add(code);
      }
      if (!mask.size || chars.shift() !== "]") return;
    } else if (!inverse) mask.add(first.charCodeAt(0));
    const suffix =
      chars[0] && "+*?".includes(chars[0]) ? chars.shift() : undefined;
    atoms.push({
      mask,
      inverse,
      optional: suffix === "*" || suffix === "?",
      repeat: suffix === "*" || suffix === "+",
    });
  }
  return atoms.length ? atoms : undefined;
}

export function matches(pattern: unknown, text: string): boolean {
  const atoms = compile(pattern);
  if (!atoms) return false;
  const states = [true];
  for (const atom of atoms) states.push(states.at(-1)! && atom.optional);
  for (const ch of text) {
    let before = states[0]!;
    states[0] = false;
    for (const [index, atom] of atoms.entries()) {
      const hit = atom.inverse !== atom.mask.has(ch.codePointAt(0)!);
      const old = states[index + 1]!;
      states[index + 1] =
        (atom.optional && states[index]!) ||
        (hit && (before || (atom.repeat && old)));
      before = old;
    }
  }
  return states.at(-1)!;
}
