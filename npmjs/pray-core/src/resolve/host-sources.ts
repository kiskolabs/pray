import type { ManifestSource } from "../manifest/types.js";
import {
  CargoPackages,
  type HostPackageLocation,
  hostPrayersDirectory,
  locateHostPackage,
} from "../source-root-locator.js";
import type { ResolveOptions } from "./context.js";

export class HostSourceSet {
  private readonly cargoPackages = new CargoPackages();
  private readonly locations = new Map<string, HostPackageLocation>();
  private readonly prayersRoots = new Map<string, string>();
  private readonly versionMap = new Map<string, string>();

  constructor(
    private readonly projectRoot: string,
    private readonly options: ResolveOptions,
  ) {}

  prayersRoot(source: ManifestSource): string {
    const cachedRoot = this.prayersRoots.get(source.name);
    if (cachedRoot !== undefined) return cachedRoot;

    const key = `${source.kind}\0${source.url}`;
    let location = this.locations.get(key);
    if (location === undefined) {
      location = locateHostPackage(
        this.projectRoot,
        source.kind,
        source.url,
        this.options,
        this.cargoPackages,
      );
      this.locations.set(key, location);
    }
    const root = hostPrayersDirectory(
      location,
      source.kind,
      source.url,
      source.subdir,
    );
    this.prayersRoots.set(source.name, root);
    if (location.version) this.versionMap.set(source.name, location.version);
    return root;
  }

  versions(): Map<string, string> {
    return new Map(this.versionMap);
  }
}
