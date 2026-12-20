import { PrayError } from "../errors.js";
import type { Lockfile } from "../lockfile/types.js";
import { markerError, markerPositions } from "../verify/markers.js";

export function checkSpans(
  existing: string,
  fresh: string,
  display: string,
  lock: Lockfile,
): void {
  const markers = markerPositions(existing.split(/\r?\n/));
  const expected = markerPositions(fresh.split(/\r?\n/));
  if (!markers || !expected)
    throw PrayError.render(markerError(display).message);
  for (const span of lock.managed_span) {
    if (span.target !== display) continue;
    const actual = markers.get(span.id)?.checksum;
    const ideal = expected.get(span.id)?.checksum;
    expected.delete(span.id);
    if (!actual || !ideal || actual === span.ideal_checksum || actual === ideal)
      continue;
    throw new PrayError(
      "render",
      `conflict: managed span \`${span.id}\` in \`${span.target}\` differs from lock and from fresh render (\`${span.package}::${span.export}\`).\n` +
        "Restore the managed block, or move the file aside to preserve your changes before regenerating it.",
      "managed_conflict",
    );
  }
  for (const [id, freshSpan] of expected) {
    const current = markers.get(id);
    if (current && current.checksum !== freshSpan.checksum) {
      throw new PrayError(
        "render",
        `Refusing to overwrite untracked block \`${id}\` in \`${display}\`. Move the block aside to preserve your changes.`,
        "managed_conflict",
      );
    }
  }
}
