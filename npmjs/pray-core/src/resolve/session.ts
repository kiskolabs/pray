import { AsyncLocalStorage } from "node:async_hooks";

// Share selected commits across passes. Trust and the requested path are checked on each use.
const sessions = new AsyncLocalStorage<{
  revisions: Map<string, string>;
  catalogs: Set<string>;
  progress?: (message: string) => void;
}>();

export function withResolutionSession<T>(
  progress: ((message: string) => void) | undefined,
  operation: () => T,
): T {
  return sessions.run(
    { revisions: new Map(), catalogs: new Set(), progress },
    operation,
  );
}

export function resolutionSession() {
  return sessions.getStore();
}

export function reportProgress(message: string): void {
  resolutionSession()?.progress?.(message);
}
