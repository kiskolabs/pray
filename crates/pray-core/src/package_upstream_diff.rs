use std::ops::Range;

#[derive(Debug, PartialEq, Eq)]
pub(crate) struct Edit {
    pub base: Range<usize>,
    pub side: Range<usize>,
}

pub(crate) fn edits(base: &[&[u8]], side: &[&[u8]]) -> Option<Vec<Edit>> {
    let prefix = base.iter().zip(side).take_while(|(a, b)| a == b).count();
    let suffix = base[prefix..]
        .iter()
        .rev()
        .zip(side[prefix..].iter().rev())
        .take_while(|(a, b)| a == b)
        .count();
    let base_end = base.len() - suffix;
    let side_end = side.len() - suffix;
    let base_middle = &base[prefix..base_end];
    let side_middle = &side[prefix..side_end];
    if base_middle.is_empty() && side_middle.is_empty() {
        return Some(Vec::new());
    }
    if base_middle.is_empty() || side_middle.is_empty() {
        return Some(vec![Edit {
            base: prefix..base_end,
            side: prefix..side_end,
        }]);
    }
    shortest_edits(base_middle, side_middle, prefix)
}

fn shortest_edits(base: &[&[u8]], side: &[&[u8]], offset: usize) -> Option<Vec<Edit>> {
    // Myers trace stores one frontier per edit distance. Cap the trace at about 4 MiB.
    const MAX_DISTANCE: usize = 1024;
    let mut trace: Vec<Vec<isize>> = Vec::new();
    for distance in 0..=MAX_DISTANCE.min(base.len() + side.len()) {
        let mut frontier = Vec::with_capacity(distance + 1);
        for index in 0..=distance {
            let diagonal = (index as isize) * 2 - distance as isize;
            let mut base_line = if distance == 0 {
                0
            } else {
                let previous = &trace[distance - 1];
                if takes_insertion(previous, index) {
                    previous[index]
                } else {
                    previous[index - 1] + 1
                }
            };
            let mut side_line = base_line - diagonal;
            while (base_line as usize) < base.len()
                && (side_line as usize) < side.len()
                && base[base_line as usize] == side[side_line as usize]
            {
                base_line += 1;
                side_line += 1;
            }
            if base_line as usize == base.len() && side_line as usize == side.len() {
                return Some(backtrack(&trace, base_line, side_line, offset));
            }
            frontier.push(base_line);
        }
        trace.push(frontier);
    }
    None
}

fn takes_insertion(previous: &[isize], index: usize) -> bool {
    index == 0 || (index < previous.len() && previous[index - 1] < previous[index])
}

fn backtrack(trace: &[Vec<isize>], mut base: isize, mut side: isize, offset: usize) -> Vec<Edit> {
    let mut edits: Vec<Edit> = Vec::new();
    for (row, previous) in trace.iter().enumerate().rev() {
        let distance = row as isize + 1;
        let index = ((base - side + distance) / 2) as usize;
        let insertion = takes_insertion(previous, index);
        let previous_index = if insertion { index } else { index - 1 };
        let previous_base = previous[previous_index];
        let previous_side = previous_base - (2 * previous_index as isize - (distance - 1));
        (base, side) = (previous_base, previous_side);
        let base_start = base as usize + offset;
        let side_start = side as usize + offset;
        let base_end = base_start + usize::from(!insertion);
        let side_end = side_start + usize::from(insertion);
        if let Some(next) = edits
            .last_mut()
            .filter(|next| next.base.start == base_end && next.side.start == side_end)
        {
            next.base.start = base_start;
            next.side.start = side_start;
        } else {
            edits.push(Edit {
                base: base_start..base_end,
                side: side_start..side_end,
            });
        }
    }
    edits.reverse();
    edits
}
