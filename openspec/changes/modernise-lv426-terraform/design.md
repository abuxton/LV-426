# Design

## Context

See proposal.md, "Why". The facts that shape the approach (checked 2026-12-22):

- **Account:** one AWS account, the management account of its own organization,
  home region eu-west-2. Access is the `lv426` CLI profile: user `lv426-iac`
  assumes role `LV426-IaC` with MFA. The CLI caches the role session for 4
  hours.
- **Network:** the old server used the **default VPC** (`172.31.0.0/16`). It has
  four public subnets, one in each of eu-west-2a to 2d.
- **Backup bucket** `lv-426-minecraft-bucket`:
  - a mirror of the old server directory, about 1.2 GB;
  - already SSE-S3 encrypted, with all four public-access blocks on;
  - no versioning, by the owner's choice.
- **The world:** last ran on 1.16.5. The jar is in the bucket as
  `minecraft_server.jar`. Minecraft 1.16.5 needs Java 8 to 16, so Java 11 is
  safe.
- **Route53:** zone `abcdevelopment.co.uk` holds SOA, NS, apex MX (Google),
  `www` (alias to `blog`), `mail` and `blog` (CNAMEs), and `lv-426` (NS). No
  Route53 zone for `lv-426.abcdevelopment.co.uk` exists any more, so that NS
  record is dangling.
- **HCP Terraform:** workspaces `lv-426-aws` and `lv-426-minecraft` already
  exist in org `lv-426`, project `LV-426`. Both are empty, use local
  execution, and are pinned to Terraform 1.17.3.
- **Old state:** the S3 state (Terraform 0.13.6) describes resources we either
  import fresh or delete, so it will not be migrated.

## Goals / Non-Goals

**Goals:**
- As little owned code as possible: registry modules where they fit, plain
  resources where state protection matters, one short cloud-init script.
- Rebuilds are repeatable: `terraform apply` on an empty workspace plus the
  bucket gives a working server.
- No credentials in the repo, CI or HCP Terraform.

**Non-Goals:**
- Upgrading Minecraft, mods or plugins. Comes later, in its own change.
- High availability, autoscaling, containers (ECS/Fargate) or multiple worlds.
- Point-in-time backups or versioning. The owner chose a mirror plus a one-off
  snapshot.
- Managing the HCP Terraform org or workspaces with Terraform. They were
  created by hand and are kept that way.

## Decisions

### 1. Two plain root modules, no Terragrunt
`terraform/aws` and `terraform/minecraft`, each with its own
`cloud { organization = "lv-426"; workspaces { name = ... } }` block.

- **Why:** two stacks don't justify Terragrunt's extra layer. `cloud {}` gives
  state and locking without our own bucket or table.
- **Alternatives:**
  - Keep Terragrunt with an S3 backend: more tools and more resources to own.
  - A single root module: ties a DNS change to a server rebuild and widens the
    blast radius.

### 2. Adopt existing resources with `import {}` blocks
Config-driven import: an `import { to = ..., id = ... }` block is written next
to each resource. The rule is that `terraform plan` must show "0 to add, 0 to
change, 0 to destroy" for imported resources, or only reviewed tag-only
changes, before the first apply. Import blocks are removed in a later commit
once applied.

- **Why:** it's reviewable in a PR and plans before anything changes.
- **Alternatives:**
  - Recreate the zone: would change the name servers and break mail. Rejected.
  - `terraform import` from the CLI: leaves no reviewable trail.

### 3. Plain resources for stateful things, modules for compute
| Kind | Implementation |
| --- | --- |
| Route53 zone and records | Plain `aws_route53_zone` and `aws_route53_record` |
| Backup bucket and its encryption and public-access block | Plain `aws_s3_bucket` and companions |
| IaC role and user | Plain IAM resources |
| Instance, its security group, instance role and profile, Elastic IP | `terraform-aws-modules/ec2-instance/aws` ~> 6.4 (v6 creates all of these itself; decided during apply, replacing a separate `security-group` module) |

Zone, MX, bucket, role and user all carry `lifecycle { prevent_destroy = true }`.

- **Why:** `prevent_destroy` can't be set on resources inside a third-party
  module, and import addresses inside modules are brittle across module
  versions. Compute is disposable, so modules save code there.
- **Alternatives:**
  - The `s3-bucket` module: loses `prevent_destroy` on the one irreplaceable
    resource.
  - Any community Minecraft module: all have low adoption. They bake in OS,
    Java and backup choices we would then fight.

### 4. Instance shape
| Setting | Choice |
| --- | --- |
| Instance type | `t4g.medium` (Graviton, 4 GiB RAM) |
| Image | Latest Amazon Linux 2023 arm64 AMI, read from the public SSM parameter at plan time. `ignore_changes = [ami]` so a newer AMI doesn't replace a running server. |
| Java | `java-11-amazon-corretto-headless` |
| Root volume | 20 GiB gp3, encrypted |
| Instance metadata | IMDSv2 required |
| Placement | Default VPC, one public subnet chosen by AZ variable (default eu-west-2a) |
| Address | One Elastic IP |

- **Why:** the server jar is pure Java, so it runs on ARM unchanged.
  - **Cost:** about 20% cheaper than `t3.medium` for the same RAM.
  - **Memory:** 4 GiB leaves room for `-Xmx2G`, as on the old server.
- **Alternatives:**
  - `t3.medium` (x86): the fallback via a variable if any ARM issue appears.
  - A new dedicated VPC: more code, and nothing to isolate from.

### 5. Bootstrap with cloud-init and systemd (owned code, kept small)
A templated `user_data` script with the repo's shell conventions
(`set -euo pipefail`, log functions, idempotent checks). It:
1. installs Corretto 11 and creates the `minecraft` system user;
2. creates `/opt/minecraft/server`;
3. **restores** with `aws s3 sync s3://<bucket> /opt/minecraft/server`, but
   only if `level.dat` is missing. On failure it exits non-zero so the service
   is never enabled;
4. installs `minecraft.service` and starts it:
   - `ExecStart=java -Xms1G -Xmx2G -jar minecraft_server.jar nogui`
   - `Restart=on-failure`
   - stop via stdin `save-all` and `stop` through a FIFO, with a timeout;
   - `ExecStopPost=` triggers one backup run;
5. installs `minecraft-backup.service` and `minecraft-backup.timer`. The timer
   runs `aws s3 sync /opt/minecraft/server s3://<bucket>` every 15 minutes
   (`OnUnitActiveSec`). It uses no `--delete` and excludes `logs/` churn only
   if size becomes a problem.

The game version is a variable (`mc_version = "1.16.5"`). On restore the script
checks that `minecraft_server.<version>.jar` exists in the bucket and links it
as `minecraft_server.jar`. A mismatch fails loudly instead of running an
unexpected jar.

- **Why:** systemd gives restart, ordering and logging for free, and the timer
  replaces cron. The script is the only bespoke code in the stack.
- **Alternatives:**
  - An AMI built with Packer: one more pipeline to maintain.
  - SSM State Manager documents: more moving parts for one host.
  - `rcon` for clean stop: needs a password and an open port. The stdin FIFO
    is local only.

### 6. Instance IAM
A role with `AmazonSSMManagedInstanceCore` attached, plus an inline policy:
- `s3:ListBucket` on the bucket;
- `s3:GetObject` and `s3:PutObject` on `bucket/*`.

Nothing else. No `DeleteObject`, which also protects the mirror from a
compromised host.

### 7. Admin access through SSM, no SSH
No `key_name`, and the security group has only TCP 25565 from `0.0.0.0/0`
(and `::/0` if IPv6 is added later) plus all egress. SSM works over the
public subnet's internet route, so no VPC endpoints are needed.

### 8. DNS name owned by the Minecraft stack
`terraform/minecraft` looks up the zone with `data "aws_route53_zone"` and owns
one A record: `mc.abcdevelopment.co.uk` pointing at the EIP, TTL 300.

- **Why:** a server rebuild touches only its own workspace, and nothing reads
  state across workspaces.
- **Alternative:** the record in `terraform/aws`, fed by `tfe_outputs`. That
  couples the stacks and needs an HCP token at plan time.

### 9. abcd records carried over exactly
Records are imported with their current values and TTLs:
- the MX priorities as they are today;
- `www` as an alias to `blog`.

The dangling `lv-426` NS record is the one deliberate removal. It is imported
first and then deleted, so the plan shows exactly one destroy for it. The
`clouddrove` labels and tags are dropped. Only tag differences may appear in
the adoption plan, and they are reviewed.

### 10. IaC identity imported into `terraform/aws`
These are imported:
- `aws_iam_role.lv426_iac` and its `aws_iam_role_policy_attachment` to
  AdministratorAccess;
- `aws_iam_user.lv426_iac`;
- `aws_iam_user_policy.assume_lv426_iac_role`.

The trust and user policies are written with `jsonencode`, so a plan can
compare them semantically. Access keys and the MFA device stay out (see the
`iac-access` spec).

### 11. Tooling
- **CI:** `.github/workflows/terraform.yml`. A matrix over `terraform/aws` and
  `terraform/minecraft` runs:
  - `hashicorp/setup-terraform@v3` (1.17.x);
  - `terraform fmt -check -recursive`;
  - `terraform init -backend=false`, then `terraform validate`;
  - `terraform-linters/setup-tflint` with `tflint --init` and `tflint`.

  Workflow permissions are `contents: read`, with no secrets. The old
  `.github/workflow/master.yml` is deleted.
- **pre-commit:**
  - `antonbabenko/pre-commit-terraform`: `terraform_fmt`,
    `terraform_validate`, `terraform_tflint`;
  - `pre-commit/pre-commit-hooks`: whitespace, EOF, YAML/JSON checks,
    `detect-private-key`, `detect-aws-credentials --allow-missing-credentials`.

  The Go hooks, `forbid-binary` and the `git://` URLs are dropped.
- **tflint:** `.tflint.hcl` uses the `aws` plugin (pinned via `source` and
  `version`) and the `terraform` plugin with the `recommended` preset.
- **Brewfile:** only the tools this repo needs, including
  `session-manager-plugin`. `tflint` is no longer in Homebrew, so it is
  installed from its GitHub release. Terragrunt and tfenv are removed.

## Risks / Trade-offs

- **The import plan shows unexpected changes to the zone or MX.** Mitigation:
  no apply until the plan is clean or every difference is reviewed. Record
  `dig` answers before and after the apply. `prevent_destroy` stops a replace
  outright.
- **The world fails to load on the new host** (corrupt region file, wrong
  jar). Mitigation: the old instance stays stopped but intact, and the
  pre-rebuild snapshot stays until cutover is signed off. Restore pulls a
  copy, so the bucket is never written until the new server is healthy.
  Backups start only after the first clean start (the timer is enabled after
  the service passes its start check).
- **The first backup from the new server overwrites good files in the bucket**
  with bad ones. Mitigation: verify in game before the timer runs. As a
  one-off, copy the bucket to `s3://lv-426-minecraft-bucket/_pre-rebuild/` or
  to a local archive before the first boot. That's about 1.2 GB, cheap, and
  doesn't need versioning.
- **ARM incompatibility.** Mitigation: `instance_type` and AMI architecture
  are variables, and `t3.medium` with the x86_64 AL2023 AMI is a one-line
  switch.
- **The mirror grows forever**, because there's no `--delete`. Accepted: about
  1.2 GB after six years. Revisit in the upgrade change.
- **Players lose the old IP.** Accepted: it was never static. Players are told
  the new DNS name.
- **Terraform manages the identity it runs as.** Mitigation: `prevent_destroy`
  on the role and user. Root remains as break-glass, with MFA.
- **Removing the `lv-426` NS record breaks something unknown.** Low risk: the
  target zone no longer exists, so that subdomain doesn't resolve today.

## Migration Plan

1. **Tooling and CI first.** Merge the new CI, pre-commit and tflint with the
   new empty root modules.
2. **`terraform/aws` adoption.**
   - Import the zone, records and IAM identity, and plan until clean.
   - Apply with the import blocks.
   - Remove the `lv-426` NS record and apply.
   - Check with `dig` against the before snapshot.
3. **Backup safety copy.** Copy the bucket under a `_pre-rebuild/` prefix
   before any new server touches it.
4. **`terraform/minecraft`.**
   - Import the bucket.
   - Apply the instance, SG, IAM, EIP and DNS record.
   - Watch cloud-init through SSM.
   - Confirm "Starting minecraft server version 1.16.5" and that a
     whitelisted player can join via `mc.abcdevelopment.co.uk`.
5. **Cutover sign-off by the owner.** Players are told the new address.
6. **Clean-up** (each item confirmed first):
   - terminate `mc-public`;
   - delete its security group, `minecraft-ec2-to-s3` role and policy, and
     `minecraft_instance_profile`;
   - delete snapshot `mc-public-pre-rebuild-2026-12-22`;
   - delete the two `tg_user` EC2 key pairs (eu-west-2, us-east-1);
   - delete the S3 state bucket `lv-426-terraform-state` and the DynamoDB
     table `lv-426-lock-table`;
   - remove the `minecraft-1` SSH host entry.

   `terraform/stages/` was deleted early, on the owner's request.
7. **Rollback:**
   - Before step 6: stop the new instance and start `mc-public`. Its root
     volume is unchanged. It would need a new public IP, and SSH access via
     the archived key.
   - After step 6: rebuild from the bucket (`_pre-rebuild/` copy if needed).

## Open Questions

- **Should the `_pre-rebuild/` safety copy live in the same bucket or a local
  archive?** Either satisfies the plan. Decide at step 3.
- **The exact backup interval.** 15 minutes is the default and can be tuned
  later without changing the spec.
