# Architecture pictures

These pictures show the recorded lab. The EC2 and Fargate clusters ran one after the other and were later removed. The Terraform picture describes the infrastructure that was kept.

| Picture | Shows |
| --- | --- |
| [architecture](architecture.svg) | The EC2 phase and the Fargate phase inside one VPC |
| [incidents](incidents.svg) | The four failure exercises: fault, symptom, clue and repair |
| [access](access.svg) | The two tested identities and what each one may do |
| [terraform-state](terraform-state.svg) | The adoption steps, and who can reach the Terraform state |

## Deployment phases

[![The EC2 phase and the Fargate phase inside one VPC, with subnets, workers and outbound traffic](architecture.png)](architecture.svg)

| Part | How to read it |
| --- | --- |
| Management | The operations host reaches the public EKS API, which accepts only its own address (`/32`). Private endpoints were also enabled. Audit and authenticator logs were kept for one day. |
| EC2 | The observer calls the ClusterIP Service, which picks ready app pods on the workers. The Service is a routing rule, not a machine. |
| Fargate | The same requests reach pods picked by the profile for `ops-lab` with `compute=lab`. A separate profile picked `kube-system`. |
| Outbound traffic | The private subnets used one NAT gateway in one zone and an internet gateway. Requests to the internal Service do not use that path. The NAT gateway and the private default routes were later removed. |

Two subnets did not guarantee an even spread. The EC2 maintenance records show both copies of the app on one worker.

## Identities

[![A pod and an operator, each with one allowed action and two refused ones](access.png)](access.svg)

The audit pod gets role credentials from STS and then calls S3. Each cluster had its own OIDC trust. The Fargate execution role was separate from the role that the pod used for S3.

## Terraform ownership and access

[![Five adoption steps, and the roles that reach the two Terraform state files](terraform-state.png)](terraform-state.svg)

| Root | Resources | Access to its state |
| --- | --- | --- |
| Network | 14 imported network resources | Dedicated role; `network/terraform.tfstate` and its lock |
| Bootstrap | Nine bucket, S3 setting and IAM resources | Credentials of the operations host; `bootstrap/terraform.tfstate` and its lock |

Both providers still use the administrator credentials of the operations host. Both state objects share one versioned bucket, which the bootstrap root itself manages. The move of the state to S3 and the plans without changes are recorded. For what is known about recovering an older state, see [Terraform state protection](../audits/terraform-state-protection.md). `prevent_destroy` is a Terraform safeguard, not an AWS permission boundary.

[Read how the adoption was done](../architecture/terraform-adoption.md)

## Change a picture

The SVG files in `docs/diagrams/` are the editable source. The PNG files are made from them at twice the size. After a change to an SVG file, make the PNG file again and look at both.

The SVG files use system fonts and contain no scripts. Account IDs, resource IDs, public addresses and bucket names are left out on purpose.

## Questions to walk through

- Why can a release stall while requests to the Service succeed?
- How do Service selectors and Fargate profiles affect different parts of a deployment?
- Why does a narrow state role leave the administrator access of the provider unchanged?
- What remains after the clusters are deleted, and how would you recover its state?

Connect each answer to a manifest, incident report, audit or screenshot.
