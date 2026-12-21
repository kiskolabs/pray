struct Atom {
    mask: u128,
    inverse: bool,
    optional: bool,
    repeat: bool,
}

fn atom(chars: &mut std::iter::Peekable<std::str::Bytes<'_>>) -> Option<Atom> {
    let mut mask = 0;
    let mut inverse = false;
    match chars.next()? {
        b'.' => inverse = true,
        b'[' => {
            inverse = chars.next_if_eq(&b'^').is_some();
            while let Some(first) = chars.next_if(|&ch| ch != b']') {
                if matches!(first, b'[' | b'\\') {
                    return None;
                }
                let last = if chars.next_if_eq(&b'-').is_some() {
                    let end = chars.next()?;
                    if end < first || matches!(end, b']' | b'[' | b'\\') {
                        return None;
                    }
                    end
                } else {
                    first
                };
                for ch in first..=last {
                    mask |= 1u128 << ch;
                }
            }
            if mask == 0 || chars.next()? != b']' {
                return None;
            }
        }
        ch if b"\\(){}|^$]+*?".contains(&ch) => return None,
        ch => mask = 1u128 << ch,
    }
    let suffix = chars.next_if(|ch| b"+*?".contains(ch));
    Some(Atom {
        mask,
        inverse,
        optional: matches!(suffix, Some(b'*' | b'?')),
        repeat: matches!(suffix, Some(b'*' | b'+')),
    })
}

// Reachable prefixes of the pattern after each scalar. No backtracking.
pub(super) fn matches(pattern: &str, text: &str) -> Option<bool> {
    if pattern.len() > 256 || !pattern.bytes().all(|ch| (32..=126).contains(&ch)) {
        return None;
    }
    let pattern = pattern.strip_prefix('^').unwrap_or(pattern);
    let mut chars = pattern
        .strip_suffix('$')
        .unwrap_or(pattern)
        .bytes()
        .peekable();
    let mut atoms = Vec::new();
    let mut states = vec![true];
    while chars.peek().is_some() {
        let next = atom(&mut chars)?;
        states.push(next.optional && states[atoms.len()]);
        atoms.push(next);
    }
    if atoms.is_empty() {
        return None;
    }
    for ch in text.chars() {
        let mut before = states[0];
        states[0] = false;
        for (i, atom) in atoms.iter().enumerate() {
            let hit = atom.inverse != (ch.is_ascii() && (atom.mask & (1u128 << (ch as u32)) != 0));
            let old = states[i + 1];
            states[i + 1] =
                (atom.optional && states[i]) || (hit && (before || (atom.repeat && old)));
            before = old;
        }
    }
    Some(states[atoms.len()])
}
