# Terraform state restore drill

**Result:** on 2026-12-05 the network state object was damaged twice on purpose and restored both times from an earlier S3 version. Each restore returned the object to a byte-identical copy of the baseline and `terraform plan` reported no changes afterwards. The drill also showed that the role Terraform uses for state cannot perform the restore.

Evidence: [drill log](../../evidence/P-10/drill.log) and the plan outputs beside it. The procedure is [scripts/state-restore-drill.sh](../../scripts/state-restore-drill.sh).

## What was run

| Step | Action | Observed |
| --- | --- | --- |
| Baseline | Record version ID and SHA-256; run `plan` | 14 resources, serial 1, no changes (5.7 s) |
| Role check | As the backend role, list versions and fetch one by ID | Both `AccessDenied` |
| Scenario A | Overwrite state with text that is not a state file | `plan` failed in 4.3 s: `Unsupported state file format` |
| Restore A | Copy the baseline version forward | 1.2 s; SHA-256 matches; `plan` clean |
| Scenario B | Overwrite with a valid state: same lineage, serial + 1, no resources | `plan` exit 2 in 9.5 s: `14 to import, 0 to add, 0 to change, 0 to destroy` |
| Restore B | Copy the baseline version forward | 1.2 s; SHA-256 matches; `plan` clean |

No object version was deleted. The damaged versions remain in the bucket as history.

## What it showed

1. **Restore is a copy, not a delete.** `copy-object` with `?versionId=` makes the good version the newest one. It needs no delete permission and leaves the damaged versions available for a post-incident look.
2. **The backend role cannot restore.** `eks-lab-terraform-state` may read and write the current object only. It has no `s3:ListBucketVersions` or `s3:GetObjectVersion`. That is the right boundary for routine runs, and it means recovery depends on a second, stronger identity. In this drill that identity was the operations host's administrator role, which is itself a documented limit of this lab.
3. **Committed `import` blocks changed the failure mode of an emptied state.** With no resources in state, the plan proposed 14 imports and 0 creates. Without those blocks the same plan would have proposed creating a second VPC. An emptied state here is recoverable by `apply` alone; that is a property of this root, not of Terraform in general.
4. **Nothing checks the content of state between runs.** The native S3 lockfile prevents two cooperating runs from overlapping. It does not detect an overwrite. Detection in both scenarios came from the next `plan`.

## Recovery procedure

Use an identity that can read object versions. Stop other Terraform runs against the root first.

```sh
B=eks-compute-lab-tfstate-919651863281-us-east-1
K=network/terraform.tfstate

# 1. Find the last good version: newest first, with size and time.
aws s3api list-object-versions --bucket "$B" --prefix "$K" \
  --query 'Versions[?Key==`'"$K"'`].[VersionId,IsLatest,LastModified,Size]' --output table

# 2. Inspect a candidate without restoring it.
aws s3api get-object --bucket "$B" --key "$K" --version-id "$V" /dev/stdout \
  | jq '{serial, lineage, resources: (.resources|length)}'

# 3. Restore by copying it forward.
aws s3api copy-object --bucket "$B" --key "$K" --copy-source "$B/$K?versionId=$V"

# 4. Prove it.
terraform -chdir=terraform/network plan -detailed-exitcode   # expect exit 0
```

If step 4 reports changes, the restored version is older than the last apply. Do not apply. Reconcile by importing what the plan wants to create, or pick a newer version.

## Limits

- One operator, one small state (24 KB, 14 resources), no concurrent run, and the lock was not held during the damage or the restore.
- The drill restored the version that was current immediately before the damage. It did not test restoring a version that predates a real apply, which is the harder case in step 4.
- The bootstrap state, which describes the bucket that stores it, was not exercised.
- This proves S3 versioning and the procedure. It does not protect against an identity that can delete object versions; the bucket has no Object Lock or MFA delete.
- Timings are for this state size and say nothing about a large state.
