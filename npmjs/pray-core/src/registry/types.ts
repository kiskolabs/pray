import type { RegistryDerivedMetadata } from "./derived-metadata.js";

export interface RegistryPackageVersion {
  version: string;
  artifact: string;
  artifactHash?: string;
  treeHash?: string;
  yanked: boolean;
  targets: string[];
  exports: string[];
  signer?: string;
  signerFingerprint?: string;
  signerPublicKey?: string;
  license?: string;
  homepage?: string;
  sourceCodeUri?: string;
  changelogUri?: string;
  publishedAt?: number;
  signature?: string;
  derivedMetadata?: RegistryDerivedMetadata;
}

export interface RegistryPackageMetadata {
  name: string;
  versions: RegistryPackageVersion[];
}

export interface RegistryPackageResolution {
  artifactHash?: string;
  root: string;
  signerFingerprint?: string;
  registryLatestVersion?: string;
}

export interface RegistryIndex {
  spec: string;
  packages: string[];
}
