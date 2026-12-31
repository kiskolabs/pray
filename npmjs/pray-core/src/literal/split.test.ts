import assert from "node:assert/strict";
import { test } from "node:test";
import { stripLineComment } from "./lines.js";
import {
  findTopLevel,
  findTopLevelChar,
  isBalanced,
  matchingCloseBrace,
  matchingCloseParen,
  splitTopLevel,
} from "./split.js";

test("separators respect nested values, escaping and UTF-16 offsets", () => {
  const values = ['"🙂,x"', String.raw`'a\',b'`, "{items: [1, fn(2, 3)]}"];
  const text = values.join(", ");
  assert.deepEqual(splitTopLevel(`, ${text},,  `, ","), values);
  assert.deepEqual(splitTopLevel("  only  ", ","), ["only"]);
  assert.deepEqual(splitTopLevel("  ", ","), []);
  assert.equal(findTopLevel(text, "=>"), undefined);
  assert.equal(findTopLevel(`${text} => true`, "=>"), text.length + 1);
  assert.equal(findTopLevelChar(text, "{"), text.indexOf("{"));
  assert.equal(findTopLevel(text, "{"), undefined);
  assert.equal(isBalanced(text), true);
  assert.equal(isBalanced(`[${text}`), false);
  assert.equal(stripLineComment('"#" # trailing'), '"#" ');
  assert.equal(stripLineComment(text), text);
});

test("brace bodies start after the opener and calls include it", () => {
  const body = ' nested { "}" } ';
  assert.equal(matchingCloseBrace(`${body}} tail`), body.length);
  assert.equal(matchingCloseBrace(body), undefined);
  assert.equal(matchingCloseParen('(")", ()) tail'), 8);
  assert.equal(matchingCloseParen("x()"), undefined);
});
