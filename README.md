# EKS Compute Operations Lab

One small Kubernetes app, run first on Amazon EKS with EC2 workers and then on EKS with Fargate. I broke it on purpose, repaired it, tested who can reach what, and moved the network that I had built by hand into Terraform.

[![Four failures caused on purpose, with the clue and the repair for each](https://cdn.jsdelivr.net/gh/JadenRazo/eks-compute-operations-lab@49e7db9e26061d478d7f0b22d4eef0b59a717c7c/docs/diagrams/incidents.png)](docs/diagrams/incidents.svg)

## At a glance

- **Four failures, caused and repaired.** Each has a [written report](docs/incidents/) with screenshots.
- **Two identities, tested for what they must not do.** One test found a pod with too much S3 access, and that access was removed.
- **23 hand-built resources adopted into Terraform.** The import plans had nothing to add, change or destroy.
- **Status: finished.** The exercises ran in September 2026. Both clusters are deleted, and this repository keeps the configuration and the evidence.

Short on time? Read the [Service incident](docs/incidents/INC-002-service-selector-mismatch.md), the [workload access audit](docs/audits/workload-s3-access.md) and the [Terraform adoption](docs/architecture/terraform-adoption.md). Each one links the change, what was seen and the evidence.

## Architecture

[![The EC2 phase and the Fargate phase inside one VPC, with subnets, workers and outbound traffic](https://cdn.jsdelivr.net/gh/JadenRazo/eks-compute-operations-lab@49e7db9e26061d478d7f0b22d4eef0b59a717c7c/docs/diagrams/architecture.png)](docs/diagrams/architecture.svg)

The two clusters ran one after the other in the same network. The picture shows both phases as they were.

| Part | Job |
| --- | --- |
| `inventory-status` app | Two copies that serve made-up data. Pinned images, no root user, health checks and a disruption budget |
| Observer | Calls the app through its internal Service every second and records each result |
| Operations host (OpsBox) | A separate EC2 machine that ran eksctl, kubectl and Terraform |
| eksctl | Created both clusters, one after the other |
| Kubernetes and Kustomize | One shared set of manifests, with a small overlay for Fargate |
| Terraform | Took over the network, the state bucket and the state access after they were built in the AWS console |

[More about each picture](docs/diagrams/README.md)

### EC2 and Fargate in this lab

| Area | EC2 workers | Fargate |
| --- | --- | --- |
| Compute | Two `t3.medium` workers in private subnets | Profiles pick the system pods and the app pods |
| App settings | Prefers to spread the pods over the zones | Overlay removes that preference and sets requests equal to limits |
| Exercise | Take a worker out of service without breaking the disruption budget | Recover a release whose pod label no longer matches the profile |
| S3 access of the audit pod | Its own IAM role | A separate role with the same narrow policy |

This compares setup and daily operation. Speed was not measured, and a cost comparison was not completed.

## Failure exercises

| What I broke | What happened | Lesson |
| --- | --- | --- |
| [Readiness check](docs/incidents/INC-001-readiness-probe-failure.md) | The new pod never became ready. The old pods kept serving, and the saved request samples had no failures. A rollback repaired it. | Check the release and the requests separately. |
| [Service selector](docs/incidents/INC-002-service-selector-mismatch.md) | The pods were healthy, but the Service had no endpoints and requests failed. Restoring the selector repaired it. | Healthy pods do not prove a working Service. |
| [Worker drain](docs/incidents/INC-003-node-drain-pdb.md) | One eviction was refused for a while, then the drain completed and the worker was put back into use. | Check spare room and where the copies run before maintenance. |
| [Fargate profile](docs/incidents/INC-004-fargate-profile-mismatch.md) | The release timed out. Restoring the matching label completed it. | The pod label is part of a correct deployment. |

The reports say which facts come from a screenshot, a saved log or a summary. The request counts are samples, not an availability guarantee, and the exercise times are not exact outage lengths.

## Who can do what

[![A pod and an operator, each with one allowed action and two refused ones](https://cdn.jsdelivr.net/gh/JadenRazo/eks-compute-operations-lab@49e7db9e26061d478d7f0b22d4eef0b59a717c7c/docs/diagrams/access.png)](docs/diagrams/access.svg)

1. The audit pod gets a short-lived IAM role through its service account. No AWS key is stored in the cluster.
2. The first test showed that the pod on EC2 could also read a folder it did not need. I removed that right and [ran the tests again](docs/audits/workload-s3-access.md): the needed read still worked, the other read was refused.
3. The [same tests on Fargate](docs/audits/fargate-workload-access.md) gave the same result with a separate role.
4. The [reader role](docs/audits/reader-access.md) can list pods and read logs in one namespace. Secrets, other namespaces, commands and scaling were refused.

## From the console to Terraform

[![Five adoption steps, and the roles that reach the two Terraform state files](https://cdn.jsdelivr.net/gh/JadenRazo/eks-compute-operations-lab@49e7db9e26061d478d7f0b22d4eef0b59a717c7c/docs/diagrams/terraform-state.png)](docs/diagrams/terraform-state.svg)

I built the network, the state bucket and its access in the AWS console first. Then I wrote matching Terraform code and imported 23 resources in small groups. After each import, a fresh plan reported no changes. That proves agreement for the imported resources, not for the whole account.

[Read how the adoption was done](docs/architecture/terraform-adoption.md) · [Browse all screenshots](docs/screenshots/README.md)

## Further access and state checks

- [EC2 infrastructure](docs/audits/infrastructure-access.md): worker permissions, VPC CNI identity, and metadata access tests.
- [Fargate workload access](docs/audits/fargate-workload-access.md): allowed reads, denied operations, and execution-role separation.
- [Terraform state protection](docs/audits/terraform-state-protection.md): S3 migration and lock contention.
- [Terraform backend access](docs/audits/terraform-backend-access.md): state and lock-object permission simulations.
- [Terraform state restore drill](docs/audits/terraform-state-restore.md): deliberate state damage, restore from an S3 version, and the recovery procedure.

## Current state and limits

Both lab clusters, the NAT gateway, and its Elastic IP were removed. The network, versioned S3 state bucket, and backend IAM resources remain under Terraform management.

The OpsBox provisioning role still has `AdministratorAccess`. Restoring an earlier state version was rehearsed for the network root only, by an identity stronger than the backend role, and bootstrap manages the bucket holding its own state. These are documented limits of this independent lab.

Cost attribution across all lab and shared-account resources was not completed, so this project makes no actual-spend or savings claim. **$20 was a budget target, not verified spend.** One zonal NAT gateway was a deliberate lab cost/availability tradeoff. A recorded walkthrough has not been produced; the linked incident and audit reports provide a written tour.

## Code and reuse

[Cluster configurations](eksctl/) · [Kubernetes manifests](kubernetes/) · [Network Terraform](terraform/network/) · [Bootstrap Terraform](terraform/bootstrap/)

These files record this lab environment and need adaptation before deployment elsewhere. Private logs, Terraform state, and saved plans are excluded from version control.

### Validate without an AWS deployment

Install Terraform 1.15 and `kubectl` with Kustomize support, then run:

```sh
terraform fmt -check -recursive terraform
for root in terraform/network terraform/bootstrap; do
  terraform -chdir="$root" init -backend=false -input=false -lockfile=readonly
  terraform -chdir="$root" validate -no-color
done
kubectl kustomize kubernetes/base > /dev/null
kubectl kustomize kubernetes/fargate > /dev/null
```

The [GitHub Actions workflow](.github/workflows/validate.yml) runs these checks on pushes and pull requests. It checks Terraform configuration and manifest rendering; it does not test live AWS resources, scheduling, or the historical incident results.

<details>
<summary>Reproduction prerequisites</summary>

- Replace the example account number and address, the resource IDs, and the EKS endpoint allowlist.
- Restore private-subnet egress before rebuilding either cluster.
- Update cluster-specific OIDC trust and the maintenance observer's worker selector.
- Copy `terraform.tfvars.example` to `terraform.tfvars` and `backend.hcl.example` to `backend.hcl` in each Terraform root, fill in your values, and run `terraform init -backend-config=backend.hcl` with authorized credentials.
- Review Terraform plans and cleanup ownership, including the retained state bucket.

</details>
