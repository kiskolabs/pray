import assert from "node:assert/strict";
import { describe, it } from "node:test";
import {
  expandStatementSurface,
  splitSymbolAssignment,
} from "./statement-surface.js";

describe("statement surface", () => {
  it("expands semicolon one-liner", () => {
    assert.deepEqual(
      expandStatementSurface(
        'pray do; support_email("a@pray-fixture.7c3e9a1b"); security_email("b@pray-fixture.7c3e9a1b"); end',
      ),
      [
        "pray do",
        'support_email "a@pray-fixture.7c3e9a1b"',
        'security_email "b@pray-fixture.7c3e9a1b"',
        "end",
      ],
    );
  });

  it("expands brace block", () => {
    assert.deepEqual(
      expandStatementSurface(
        'pray{support_email("a@pray-fixture.7c3e9a1b");security_email("b@pray-fixture.7c3e9a1b")}',
      ),
      [
        "pray do",
        'support_email "a@pray-fixture.7c3e9a1b"',
        'security_email "b@pray-fixture.7c3e9a1b"',
        "end",
      ],
    );
  });

  it("unwraps compose call parentheses", () => {
    assert.deepEqual(expandStatementSurface('compose("AGENTS.md") do'), [
      'compose "AGENTS.md" do',
    ]);
  });

  it("splits symbol call form", () => {
    assert.deepEqual(
      splitSymbolAssignment('support_email("contact@pray-fixture.7c3e9a1b")'),
      {
        key: "support_email",
        value: '"contact@pray-fixture.7c3e9a1b"',
      },
    );
  });

  it("leaves assignment map literals alone", () => {
    const statement = 'spec.exports = { "AGENTS.md" => "templates/agents.md" }';
    assert.deepEqual(expandStatementSurface(statement), [statement]);
  });
});
