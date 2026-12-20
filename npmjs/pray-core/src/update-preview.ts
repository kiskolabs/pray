import { createHash } from "node:crypto";

type Digest = string | null;
export interface PathAction {
  path: string;
  action: "replaced" | "line-merged" | "kept" | "deleted";
  base: Digest;
  before: Digest;
  after: Digest;
  upstream: Digest;
}
export interface Pin {
  artifact: Digest;
  commit: Digest;
  constraint: string | null;
  tree: Digest;
  version: string | null;
}
export interface PlanPackage {
  name: string;
  source: string | null;
  from: Pin | null;
  to: Pin | null;
  spec_before: Digest;
  spec_after: Digest;
  paths: PathAction[];
}
export interface UpdatePlan {
  version: 1;
  manifest_before: string;
  manifest_after: string;
  lock_before: Digest;
  packages: PlanPackage[];
}

function compare(a: string | null, b: string | null) {
  if (a === b) return 0;
  if (a === null) return -1;
  if (b === null) return 1;
  return Buffer.compare(Buffer.from(a), Buffer.from(b));
}

// Shared whitelist in byte order for the four RFC 0125 object shapes.
const canonicalKeys = [
  "action",
  "after",
  "artifact",
  "base",
  "before",
  "commit",
  "constraint",
  "from",
  "lock_before",
  "manifest_after",
  "manifest_before",
  "name",
  "packages",
  "path",
  "paths",
  "source",
  "spec_after",
  "spec_before",
  "to",
  "tree",
  "upstream",
  "version",
];

export function canonicalPlan(plan: UpdatePlan) {
  const packages = [...plan.packages]
    .sort((a, b) => compare(a.name, b.name) || compare(a.source, b.source))
    .map((item) => ({
      ...item,
      paths: [...item.paths].sort((a, b) => compare(a.path, b.path)),
    }));
  return JSON.stringify({ ...plan, packages }, canonicalKeys);
}

export function planId(plan: UpdatePlan) {
  return canonicalPlanId(canonicalPlan(plan));
}

export function canonicalPlanId(canonical: string) {
  return createHash("sha256").update(canonical).digest("hex").slice(0, 24);
}
