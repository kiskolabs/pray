use super::{tokens::Sentence, Document, Settings, MAX_TOKENS};
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};

#[derive(Default, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Order {
    #[default]
    Frequency,
    ExcessWords,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Options {
    #[serde(default = "units")]
    units: Vec<String>,
    #[serde(default)]
    ngrams: Vec<usize>,
    limit: Option<usize>,
    #[serde(default = "one")]
    min_count: usize,
    #[serde(default = "one")]
    min_words: usize,
    #[serde(default)]
    order: Order,
    max_count: Option<usize>,
    #[serde(default = "yes")]
    locations: bool,
    #[serde(default = "yes")]
    originals: bool,
}
fn one() -> usize {
    1
}
fn yes() -> bool {
    true
}
fn units() -> Vec<String> {
    ["words", "sentences", "phrases"].map(String::from).to_vec()
}
impl Options {
    pub(super) fn valid(&self) -> bool {
        let max = self.max_count.unwrap_or(MAX_TOKENS);
        !self.units.is_empty()
            && self.units.iter().collect::<HashSet<_>>().len() == self.units.len()
            && self
                .units
                .iter()
                .all(|u| matches!(u.as_str(), "words" | "sentences" | "phrases"))
            && self.ngrams.iter().collect::<HashSet<_>>().len() == self.ngrams.len()
            && self.ngrams.iter().all(|n| (2..=5).contains(n))
            && (1..=MAX_TOKENS).contains(&self.limit.unwrap_or(1))
            && (1..=max).contains(&self.min_count)
            && (1..=MAX_TOKENS).contains(&self.min_words)
            && max <= MAX_TOKENS
    }
    fn widths(&self, ngram: usize) -> Vec<usize> {
        let mut widths = vec![];
        for unit in &self.units {
            match unit.as_str() {
                "words" => widths.push(1),
                "sentences" => widths.push(0),
                _ if self.ngrams.is_empty() => widths.push(ngram),
                _ => widths.extend_from_slice(&self.ngrams),
            }
        }
        widths
    }
}

pub(super) struct Corpus {
    pub name: String,
    pub docs: Vec<(Document, Vec<Sentence>)>,
}
struct Hit<'a> {
    doc: usize,
    line: usize,
    column: usize,
    raw: &'a str,
}

impl Corpus {
    fn index(&self, width: usize) -> HashMap<String, Vec<Hit<'_>>> {
        let mut groups = HashMap::<String, Vec<Hit>>::new();
        for (doc, (source, parts)) in self.docs.iter().enumerate() {
            for part in parts {
                let spans = part.spans.as_ref().unwrap();
                let size = if width == 0 { part.words.len() } else { width };
                for (i, words) in part.words.windows(size).enumerate() {
                    let (start, end, column) = if width == 0 {
                        spans.sentence
                    } else {
                        let (start, _, column) = spans.words[i];
                        (start, spans.words[i + size - 1].1, column)
                    };
                    groups.entry(words.join(" ")).or_default().push(Hit {
                        doc,
                        line: part.line,
                        column,
                        raw: &source.text[start..end],
                    });
                }
            }
        }
        groups
    }

    pub(super) fn rows<'a>(&'a self, s: &'a Settings) -> impl Iterator<Item = Value> + 'a {
        let f = s.frequency.as_ref().unwrap();
        let stop = s
            .stop_words
            .iter()
            .map(String::as_str)
            .collect::<HashSet<_>>();
        f.widths(s.ngram).into_iter().flat_map(move |width| {
            let groups = self.index(width);
            let total: usize = groups.values().map(Vec::len).sum();
            let mut rows: Vec<_> = groups
                .into_iter()
                .filter(|(key, hits)| {
                    (f.min_count..=f.max_count.unwrap_or(MAX_TOKENS)).contains(&hits.len())
                        && (width != 1 || !stop.contains(key.as_str()))
                })
                .filter_map(|(key, hits)| {
                    let words = if width == 0 {
                        key.split(' ').count()
                    } else {
                        width
                    };
                    if width == 0 && words < f.min_words {
                        return None;
                    }
                    let score = if width == 0 && matches!(f.order, Order::ExcessWords) {
                        words * (hits.len() - 1)
                    } else {
                        hits.len()
                    };
                    Some((key, hits, words, score))
                })
                .collect();
            rows.sort_unstable_by(|a, b| b.3.cmp(&a.3).then(a.0.cmp(&b.0)));
            rows.into_iter()
                .take(f.limit.unwrap_or(MAX_TOKENS))
                .map(move |(key, hits, words, _)| self.row(f, width, total, key, hits, words))
        })
    }

    fn row(
        &self,
        f: &Options,
        width: usize,
        total: usize,
        key: String,
        hits: Vec<Hit>,
        words: usize,
    ) -> Value {
        let mut documents: Vec<Value> = vec![];
        let mut locations = vec![];
        let mut originals: Vec<(&str, usize)> = vec![];
        let mut variants = HashMap::new();
        let mut previous = None;
        let mut paths = HashSet::new();
        let count = hits.len();
        let literal_equal = hits.iter().all(|hit| hit.raw == hits[0].raw);
        for hit in hits {
            if previous != Some(hit.doc) {
                let source = &self.docs[hit.doc].0;
                paths.insert(&source.path);
                documents.push(json!({"path":source.path,"export":source.export,"count":0}));
                previous = Some(hit.doc);
            }
            let doc = documents.last_mut().unwrap();
            doc["count"] = json!(doc["count"].as_u64().unwrap() + 1);
            let variant = f.originals.then(|| {
                let index = *variants.entry(hit.raw).or_insert_with(|| {
                    originals.push((hit.raw, 0));
                    originals.len() - 1
                });
                originals[index].1 += 1;
                index
            });
            if f.locations {
                locations.push((documents.len() - 1, hit.line, hit.column, variant));
            }
        }
        let unit = match width {
            0 => "sentences",
            1 => "words",
            _ => "phrases",
        };
        let relative = (count as u64 * 1_000_000 + total as u64 / 2) / total as u64;
        json!({"report":self.name,"unit":unit,"ngram":width,"normalized":key,
            "word_count":words,"excess_words":words*(count-1),"literal_equal":literal_equal,
            "count":count,"total":total,"relative":relative as f64/1e6,
            "document_count":paths.len(),"documents":documents,"originals":originals,"locations":locations})
    }
}
