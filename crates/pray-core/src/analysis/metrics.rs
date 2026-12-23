use super::{
    tokens::{sentences, Sentence},
    Budget, Document, Settings,
};
use crate::PrayResult;
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap, HashSet};

type Counts = HashMap<String, usize>;
type Location = [usize; 2];

#[derive(Default)]
struct Stats {
    bytes: usize,
    tokens: usize,
    lengths: Vec<usize>,
    words: Counts,
    starts: Counts,
    phrases: Counts,
    repeats: HashMap<String, (usize, Location, Location)>,
    windows: usize,
    distinct_by_width: BTreeMap<usize, u64>,
}

// Compare the fractional sum with an integer by long division. Each remaining
// fraction is < 1. After n+1 digits the error is < n/base^(n+1), smaller
// than 1/product(widths), so an undecided comparison is exact equality.
fn reaches_integer(terms: &mut [(u64, u64)], mut gap: u64) -> bool {
    const BASE: u64 = 10_000;
    for _ in 0..=terms.len() {
        if gap >= terms.len() as u64 {
            return false;
        }
        let mut digits = 0;
        for (remainder, width) in terms.iter_mut() {
            *remainder *= BASE;
            digits += *remainder / *width;
            *remainder %= *width;
        }
        if digits >= gap * BASE {
            return true;
        }
        gap = gap * BASE - digits;
    }
    true
}

#[test]
fn fractional_carry_agrees_with_cross_multiplication() {
    for a in 1..=16 {
        for b in 1..=16 {
            for i in 0..a {
                for j in 0..b {
                    assert_eq!(
                        reaches_integer(&mut [(i, a), (j, b)], 1),
                        i * b + j * a >= a * b
                    );
                }
            }
        }
    }
    assert!(reaches_integer(&mut [(2, 3), (2, 3), (2, 3)], 2));
}

fn rounded(value: f64) -> f64 {
    (value * 1e6).round() / 1e6
}
fn ratio(a: usize, b: usize) -> f64 {
    rounded(a as f64 / b.max(1) as f64)
}

impl Stats {
    fn add(&mut self, sentences: &[Sentence], index: usize, bytes: usize, s: &Settings) {
        self.bytes += bytes;
        let mut words = vec![];
        for sentence in sentences {
            let tokens = &sentence.words;
            self.tokens += tokens.len();
            self.lengths.push(tokens.len());
            if s.enabled("words") || s.enabled("diversity") || s.enabled("keywords") {
                for token in tokens {
                    *self.words.entry(token.clone()).or_default() += 1;
                }
            }
            if s.enabled("diversity") {
                words.extend(tokens.iter().map(String::as_str))
            }
            if s.enabled("sentences") && !s.redact {
                *self.starts.entry(tokens[0].clone()).or_default() += 1
            }
            if s.enabled("phrases") && !s.redact {
                for group in tokens.windows(s.ngram) {
                    *self.phrases.entry(group.join(" ")).or_default() += 1;
                }
            }
            if s.enabled("duplicates") {
                let location = [index, sentence.line];
                let row = self
                    .repeats
                    .entry(tokens.join(" "))
                    .or_insert((0, location, location));
                row.0 += 1;
                row.2 = location;
            }
        }
        let size = s.window.min(words.len());
        let mut seen = HashMap::new();
        for (i, key) in words.iter().enumerate() {
            *seen.entry(*key).or_insert(0usize) += 1;
            if i >= size {
                let old = words[i - size];
                let count = seen.get_mut(old).unwrap();
                *count -= 1;
                if *count == 0 {
                    seen.remove(old);
                }
            }
            if i + 1 >= size {
                self.windows += 1;
                *self.distinct_by_width.entry(size).or_default() += seen.len() as u64;
            }
        }
    }

    fn mattr(&self) -> f64 {
        // Round half up in millionths. At most 250,000 windows of width <= 10,000.
        let windows = self.windows.max(1) as u64;
        let mut total = windows;
        let mut fractions = Vec::new();
        for (&width, &count) in &self.distinct_by_width {
            let width = width as u64;
            let scaled = 2_000_000 * count;
            total += scaled / width;
            fractions.push((scaled % width, width));
        }
        let divisor = 2 * windows;
        let gap = divisor - total % divisor;
        let carry = reaches_integer(&mut fractions, gap);
        (total / divisor + u64::from(carry)) as f64 / 1e6
    }

    fn output(&mut self, s: &Settings, stop: &HashSet<&str>) -> Value {
        let mut out =
            json!({"bytes":self.bytes,"tokens":self.tokens,"sentence_count":self.lengths.len()});
        let rank = |counts: &Counts, min: usize, filter: bool| {
            if s.redact {
                return json!([]);
            }
            let mut rows: Vec<_> = counts
                .iter()
                .filter(|(k, n)| **n >= min && (!filter || !stop.contains(k.as_str())))
                .collect();
            rows.sort_unstable_by(|a, b| b.1.cmp(a.1).then(a.0.cmp(b.0)));
            rows.truncate(s.top);
            json!(rows)
        };
        if s.enabled("words") {
            out["words"] = json!({"unique":self.words.len(),"top":rank(&self.words,1,true)})
        }
        if s.enabled("phrases") {
            out["phrases"] = rank(&self.phrases, 2, false)
        }
        if s.enabled("sentences") {
            self.lengths.sort_unstable();
            let n = self.lengths.len();
            out["sentences"] = json!({"mean":ratio(self.tokens,n),"max":self.lengths.last().copied().unwrap_or(0),
              "p95":self.lengths.get((n*95).div_ceil(100).saturating_sub(1)).copied().unwrap_or(0),
              "long":self.lengths.iter().filter(|l|**l>=s.long_sentence).count(),"starters":rank(&self.starts,1,false)});
        }
        if s.enabled("diversity") {
            let entropy = self
                .words
                .values()
                .map(|count| {
                    let p = *count as f64 / self.tokens as f64;
                    -p * p.log2()
                })
                .sum::<f64>()
                / (self.words.len().max(2) as f64).log2();
            out["diversity"] = json!({"ttr":ratio(self.words.len(),self.tokens),"hapax":self.words.values().filter(|n|**n==1).count(),
                "entropy":rounded(entropy),"mattr":self.mattr()});
        }
        if s.enabled("duplicates") {
            let mut rows: Vec<_> = self.repeats.iter().filter(|(_, r)| r.0 > 1).collect();
            rows.sort_unstable_by_key(|(k, r)| (std::cmp::Reverse(r.0), *k));
            out["duplicates"]=Value::Array(rows.into_iter().take(s.top).map(|(_,(count,first,last))|json!({"count":count,"first":first,"last":last})).collect());
        }
        out
    }
}

pub(super) fn report(
    name: &str,
    docs: Vec<Document>,
    skipped: Vec<String>,
    s: &Settings,
    budget: &mut Budget,
) -> PrayResult<Value> {
    if s.frequency.is_some() {
        if !skipped.is_empty() {
            return Err(crate::PrayError::Render(
                "frequency export requires UTF-8 documents".into(),
            ));
        }
        let docs = docs
            .into_iter()
            .map(|doc| {
                let parts = sentences(&doc, s, budget)?;
                Ok((doc, parts))
            })
            .collect::<PrayResult<_>>()?;
        budget.corpora.push(super::frequency::Corpus {
            name: name.to_string(),
            docs,
        });
        return Ok(Value::Null);
    }
    let mut total = Stats::default();
    let mut documents = vec![];
    let mut frequencies = BTreeMap::new();
    let mut counts = vec![];
    let stop = s.stop_words.iter().map(String::as_str).collect();
    for (i, doc) in docs.into_iter().enumerate() {
        let parts = sentences(&doc, s, budget)?;
        let mut stats = Stats::default();
        for counter in [&mut stats, &mut total] {
            counter.add(&parts, i, doc.text.len(), s)
        }
        let mut entry = stats.output(s, &stop);
        entry["path"] = json!(doc.path);
        if let Some(export) = doc.export {
            entry["export"] = json!(export)
        }
        if s.enabled("keywords") && !s.redact {
            for key in stats.words.keys() {
                *frequencies.entry(key.clone()).or_insert(0usize) += 1;
            }
            counts.push((stats.words, stats.tokens));
        }
        documents.push(entry);
    }
    if s.enabled("keywords") {
        let n = documents.len();
        for (i, entry) in documents.iter_mut().enumerate() {
            let mut rows = vec![];
            if let Some((words, size)) = counts.get(i) {
                for (word, count) in words {
                    let df = frequencies[word];
                    if df < n && !stop.contains(word.as_str()) {
                        rows.push((
                            word,
                            rounded(
                                *count as f64 / *size as f64
                                    * ((n + 1) as f64 / (df + 1) as f64).ln(),
                            ),
                        ));
                    }
                }
            }
            rows.sort_unstable_by(|a, b| b.1.total_cmp(&a.1).then(a.0.cmp(b.0)));
            rows.truncate(s.top);
            entry["keywords"] = json!(rows);
        }
    }
    Ok(json!({"name":name,"documents":documents,"skipped":skipped,"total":total.output(s,&stop)}))
}
