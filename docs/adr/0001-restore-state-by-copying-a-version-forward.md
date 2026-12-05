# ADR 0001: Restore Terraform state by copying an earlier version forward

- **Status:** accepted, 2026-12-05
- **Evidence:** [state restore drill](../audits/terraform-state-restore.md)

## Context

The network root keeps state in a versioned S3 bucket with native lockfile locking. Versioning had been verified, but no one had restored a version, so the recovery path was an assumption. The backend role is deliberately limited to the current state object and its lock.

## Decision

Recover damaged state by copying the last good object version onto the same key (`copy-object` with a `versionId` source), then require a no-change `terraform plan` before any further work. The restore is performed by a separate identity that can read object versions. The backend role is not widened.

## Alternatives considered

- **Delete the damaged versions so the good one becomes current.** Needs `s3:DeleteObjectVersion`, destroys the evidence of what went wrong, and cannot be undone.
- **`terraform state push` from a local copy.** Depends on someone having a recent local copy and on serial and lineage checks passing; it also puts full state on a workstation.
- **Give the backend role version access.** Simpler recovery, but the identity that can damage state on every run could then also rewrite its history.
- **Rely on the committed `import` blocks and re-import.** Works for this root, as the drill showed, but it is slower, and it does not carry over to roots with resources that cannot be imported cleanly.

## Consequences

- Recovery needs a second identity. Today that is an administrator role; a narrower recovery role with version read and copy on this bucket is the follow-up.
- Damaged versions accumulate until a lifecycle rule expires noncurrent versions. None exists yet.
- The no-change plan is the acceptance test. A restore that produces a non-empty plan is a stop, not a prompt to apply.
