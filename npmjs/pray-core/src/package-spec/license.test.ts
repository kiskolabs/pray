import assert from "node:assert/strict";
import { it } from "node:test";
import { invalidDocument, licenseDocument } from "./license.js";

it("recognizes root documents and checks the whole UTF-8 payload without editing it", () => {
  for (const file of ["NOTICE", "LICENSE", "LICENSE-MIT"])
    assert.ok(licenseDocument(file));
  for (const file of [
    "LICENSE- ",
    "LICENSE-X/y",
    "LICENSE-x\\y",
    "licenses/LICENSE",
    "notice",
  ])
    assert.ok(!licenseDocument(file));
  for (const bytes of [
    Buffer.alloc(0),
    Buffer.from(" \t\u3000"),
    Buffer.from("Terms\0"),
    Buffer.from([65, 255]),
  ]) {
    assert.equal(invalidDocument(new Map([["LICENSE", bytes]])), "LICENSE");
  }
  for (const text of ["Terms\n", " © Author\n", "使用許諾"]) {
    const bytes = Buffer.from(text);
    assert.equal(invalidDocument(new Map([["NOTICE", bytes]])), undefined);
    assert.equal(bytes.toString("utf8"), text);
  }
});
