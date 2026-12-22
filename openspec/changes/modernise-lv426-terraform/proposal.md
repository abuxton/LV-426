# Proposal

## Why

The repo's Terraform has not run since 2021. It pins Terraform 0.13.6, AWS
provider 3.x, Terragrunt, an S3 backend and a personal fork of a Minecraft
module reached over SSH. It also depends on the `tg_user` SSH key, which has
been retired. The Minecraft server it built (Ubuntu 16.04, SSH open to the
world) is stopped. The only copy of the world is the S3 backup bucket.

The Route53 zone for abcdevelopment.co.uk carries live Google mail. It is
managed by the same unmaintained code, and its state still lists key pairs
built from the retired key.

We want a small, current codebase that:
- can rebuild the server from the backup at the version it last ran (1.16.5);
- keeps the DNS zone safe;
- runs with the new MFA-protected IaC identity.

## What Changes

- **BREAKING** Replace the Terragrunt layout (`terraform/stages/...`) with two
  plain Terraform root modules:
  - `terraform/aws` (HCP Terraform workspace `lv-426-aws`);
  - `terraform/minecraft` (workspace `lv-426-minecraft`).

  Both use Terraform ≥ 1.17, the current `hashicorp/aws` provider, and
  `cloud {}` blocks pointing at the `lv-426` org with local execution.
- `terraform/aws`: bring the abcdevelopment.co.uk zone and its records under
  plain `aws_route53_*` resources by import. This replaces the pinned
  `clouddrove` module. The rule is that a plan shows no changes before
  anything is applied.
- Drop the `aws_key_pair` resources and the dead `prod.`/`dev.` record
  plumbing.
- `terraform/aws`: import the IaC identity created by hand on 2026-12-22. That
  is the `lv426-iac` IAM user and its assume-role policy, plus the `LV426-IaC`
  role and its AdministratorAccess attachment.
- `terraform/minecraft`: a new server built from registry modules
  (`terraform-aws-modules/ec2-instance`, `terraform-aws-modules/security-group`):
  - Amazon Linux 2023 and Amazon Corretto 11;
  - SSM Session Manager only: no key pair, no port 22;
  - an Elastic IP and a DNS name in the abcd zone;
  - a short cloud-init that restores the server directory from
    `lv-426-minecraft-bucket` and runs Minecraft 1.16.5 under systemd;
  - a timer that keeps syncing back to the same bucket.
- Import the existing backup bucket into `terraform/minecraft` and protect it
  from destruction.
- Remove the dangling `lv-426.abcdevelopment.co.uk` NS delegation. It points
  at a Route53 zone that no longer exists, which is a subdomain-takeover risk.
- Replace the broken CI (`.github/workflow/`, deprecated actions) with a GitHub
  Actions workflow that runs `fmt`, `validate` and `tflint`, needing no cloud
  credentials.
- Modernise `.pre-commit-config.yaml` and `.tflint.hcl`.
- After the new server is verified, delete the old estate:
  - the old instance, its security group, IAM role and instance profile;
  - the pre-rebuild snapshot and the `tg_user` EC2 key pairs;
  - the S3 state bucket and the DynamoDB lock table.

Out of scope: upgrading Minecraft past 1.16.5. That will be a separate change
once the restored server is verified.

## Capabilities

### New Capabilities
- `minecraft-server`: restoring, running, backing up and reaching the family
  Minecraft server.
- `dns-zone`: the abcdevelopment.co.uk hosted zone and its records, including
  the protections around live mail.
- `iac-access`: how Terraform is authenticated and where its state lives.
- `terraform-ci`: automated checks every change to the Terraform must pass.

### Modified Capabilities
None. The repo has no existing specs.

## Impact

- Code: all of `terraform/stages/` is removed. `terraform/aws/` and
  `terraform/minecraft/` are added. CI, pre-commit, tflint and the Brewfile
  are updated.
- AWS:
  - New: EC2 instance, security group, IAM role and instance profile, Elastic
    IP, and Route53 record `mc`.
  - Imported, not recreated: the zone, its records, the backup bucket and the
    IaC IAM user and role.
  - Deleted after cutover: the old instance and its leftovers, and the
    S3/DynamoDB state backend.
- Players: the server address changes from a bare IP to a DNS name. The
  whitelist and world carry over unchanged.
- State: moves from S3 to HCP Terraform workspaces `lv-426-aws` and
  `lv-426-minecraft`. The old S3 state is not migrated. It is superseded by
  import.
