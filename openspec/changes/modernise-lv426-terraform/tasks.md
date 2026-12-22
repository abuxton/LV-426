# Tasks

## 1. Repo tooling and CI

- [x] 1.1 Create empty root modules `terraform/aws` and `terraform/minecraft`. Each gets `versions.tf` (Terraform `>= 1.17`, `hashicorp/aws ~> 6.0`, a `cloud {}` block for org `lv-426` and workspace `lv-426-aws` or `lv-426-minecraft`) and `providers.tf` (region `eu-west-2`, default tags `Project = "LV-426"`, `ManagedBy = "terraform"`). Verify `terraform init` succeeds in both with `TF_TOKEN_app_terraform_io` set.
- [x] 1.2 Replace `.tflint.hcl` with the pinned `aws` plugin and the `terraform` plugin with the `recommended` preset. Verify `tflint --init && tflint` passes in both root modules.
- [x] 1.3 Replace `.pre-commit-config.yaml`:
  - `pre-commit-terraform`: fmt, validate, tflint;
  - `pre-commit-hooks`: whitespace, EOF, yaml/json, detect-private-key, detect-aws-credentials.

  Verify `pre-commit run --all-files` passes, and that a test commit containing a dummy private key is blocked.
- [x] 1.4 Add `.github/workflows/terraform.yml`:
  - a matrix over both root modules running fmt check, `init -backend=false`, validate and tflint;
  - `permissions: contents: read`, no secrets.

  Delete `.github/workflow/master.yml`. Verify the workflow passes on the PR, and fails on a deliberately unformatted file on a scratch branch.
- [x] 1.5 Update the `Brewfile` to what this repo needs (HashiCorp-tap `terraform`, `awscli`, `gh`, `pre-commit`, `shellcheck`, `session-manager-plugin`); `tflint` is no longer in Homebrew, so the Brewfile points at its release binary. Remove `terragrunt` and `tfenv`. Delete `Brewfile.tf.bck`. Verify `brew bundle check` reports only intentional gaps.

## 2. `lv-426-aws`: DNS zone adoption

- [x] 2.1 Record a "before" snapshot to `./tmp/dns-before.txt`: `dig +short` answers for the apex MX and NS, `mail`, `blog`, `www` and `lv-426` (NS). Also save `aws route53 list-resource-record-sets` for the zone.
- [x] 2.2 Write `terraform/aws/dns.tf`:
  - `aws_route53_zone` with `prevent_destroy`;
  - records `mx` (with `prevent_destroy`), `mail`, `blog`, `www` (alias to `blog`) and `lv_426_ns`, with values and TTLs copied from the live zone;
  - an `import {}` block for each.

  Verify `terraform plan` shows 6 to import and 0 to add, change or destroy, except reviewed tag-only changes.
- [x] 2.3 Apply the import. Verify a follow-up `terraform plan` reports no changes, and `dig` answers match `./tmp/dns-before.txt`.
- [x] 2.4 Remove the `lv_426_ns` record from config and apply. Verify the plan showed exactly 1 to destroy, and that `dig NS lv-426.abcdevelopment.co.uk` no longer returns the dangling `awsdns` servers.
- [x] 2.5 Add `outputs.tf` (zone ID and name servers) and a `README.md` for `terraform/aws` covering what it manages and the never-destroy rule. Verify `terraform output` prints the zone's 4 name servers.

## 3. `lv-426-aws`: IaC identity adoption

- [x] 3.1 Write `terraform/aws/iam.tf`:
  - `aws_iam_role.lv426_iac` (MFA-only trust policy via `jsonencode`, 4h max session);
  - its `aws_iam_role_policy_attachment` to AdministratorAccess;
  - `aws_iam_user.lv426_iac`;
  - `aws_iam_user_policy.assume_lv426_iac_role`.

  Add `prevent_destroy` on the role and user, and `import {}` blocks for all four. Verify `terraform plan` shows 4 to import and 0 to change.
- [x] 3.2 Apply the import. Verify a follow-up plan reports no changes, and `terraform state pull | grep -ci secret` finds no access key secret.
- [x] 3.3 Verify the access rules from the `iac-access` spec:
  - `aws sts assume-role` with the `lv426-iac` key and no MFA is denied;
  - `aws s3 ls --profile lv426-iac` is denied.

  Record the results in the PR.
- [x] 3.4 Remove the applied `import {}` blocks from `terraform/aws`. Verify `terraform plan` still reports no changes.

## 4. `lv-426-minecraft`: backup bucket

- [x] 4.1 Make a one-off safety copy of the backup bucket to `s3://lv-426-minecraft-bucket/_pre-rebuild/` (or a local archive, per the design's open question). Verify the object count and total bytes match the source (2,592 objects, about 1.18 GB at last count).
- [x] 4.2 Write `terraform/minecraft/bucket.tf`:
  - `aws_s3_bucket` (with `prevent_destroy`);
  - `aws_s3_bucket_public_access_block` (all four on);
  - `aws_s3_bucket_server_side_encryption_configuration` (AES256);
  - `import {}` blocks for each.

  Verify the plan shows 3 to import and 0 to change.
- [x] 4.3 Apply the import. Verify a follow-up plan reports no changes.

## 5. `lv-426-minecraft`: server

- [x] 5.1 Write `terraform/minecraft/variables.tf`:
  - `mc_version` (default `1.16.5`), `instance_type` (default `t4g.medium`) and `ami_architecture` (default `arm64`);
  - `availability_zone` (default `eu-west-2a`), `backup_interval` (default `15min`), `java_xmx` (default `2G`);
  - `dns_name` (default `mc`).

  Add validation where it is cheap. Verify `terraform validate` passes.
- [x] 5.2 Instance permissions: the ec2-instance module creates the role and profile with `AmazonSSMManagedInstanceCore`; `terraform/minecraft/iam.tf` adds a policy limited to `s3:ListBucket` on the bucket and `s3:GetObject`/`s3:PutObject` on `bucket/*`.

  Verify with `aws iam simulate-principal-policy` that GetObject on another bucket is denied and PutObject on the backup bucket is allowed.
- [x] 5.3 Network: default VPC and subnet lookups by AZ, and the ec2-instance module's security group (only TCP 25565 inbound, all egress) and Elastic IP.

  Verify the plan's security group has no port 22 rule.
- [x] 5.4 Write `terraform/minecraft/templates/user-data.sh.tftpl` following the design:
  - strict mode and logging;
  - Corretto 11 and a `minecraft` user;
  - restore only if `level.dat` is missing, and fail if `minecraft_server.${mc_version}.jar` is absent;
  - `minecraft.service` with a FIFO stop (`save-all`, `stop`) and a backup in `ExecStopPost`;
  - `minecraft-backup.service` and `.timer`, enabled only after the first successful start.

  Verify `shellcheck` passes on the rendered script.
- [x] 5.5 Write `terraform/minecraft/main.tf`:
  - the AL2023 AMI from the SSM public parameter for the chosen architecture;
  - `terraform-aws-modules/ec2-instance/aws` (~> 6.4) with no key pair, IMDSv2 required, a 20 GiB encrypted gp3 root, the instance profile, the SG, the user data and `ignore_changes` on the AMI;
  - an EIP association;
  - a `data "aws_route53_zone"` lookup and an `aws_route53_record` A `mc` → EIP, TTL 300.

  Verify the plan creates the instance, EIP, association and record, and destroys nothing.
- [x] 5.6 Write `outputs.tf`: instance ID, public IP, DNS name and an SSM start-session command. Apply. Verify `aws ssm describe-instance-information` lists the instance as Online within 10 minutes.
- [x] 5.7 Over SSM, check the cloud-init output and `journalctl -u minecraft`. Verify:
  - the log shows "Starting minecraft server version 1.16.5" and "Done";
  - the world loads without regeneration (spawn and region files unchanged in size);
  - port 22 is closed (`nc -zv <eip> 22` fails).
- [x] 5.8 Ask a whitelisted player (the owner) to join via `mc.abcdevelopment.co.uk`. Verify they land in the existing world, and a non-whitelisted account is refused.
- [x] 5.9 Verify backups:
  - after 15 minutes the bucket shows updated `world/` objects with new LastModified times;
  - `systemctl stop minecraft` triggers a final sync;
  - a reboot does not trigger a restore.
- [x] 5.10 Verify rebuild idempotence: `terraform apply -replace=module.ec2.aws_instance.this[0]` brings the server back on the same EIP and DNS name with the world intact.
- [x] 5.11 Rewrite `docs/minecraft.md` with the real runbook: build, connect, SSM shell, logs, backup and restore, changing the version, and rollback. Add `terraform/minecraft/README.md`. Verify every command in the runbook was run during 5.6 to 5.10.

## 6. Cutover and clean-up (each deletion confirmed with the owner first)

- [x] 6.1 Get the owner's sign-off that the new server is the live one. Players are told the new address.
  - Evidence: the owner signed off on 2026-12-22 after playing on the new server. Players use the same address, `mc.abcdevelopment.co.uk`.
- [ ] 6.2 Terminate `mc-public` (i-0f9dceebb66a714b1). Delete its security group, the `minecraft-ec2-to-s3` role and its policy, and `minecraft_instance_profile`. Verify each `describe`/`get` call returns not-found.
- [ ] 6.3 Delete snapshot `mc-public-pre-rebuild-2026-12-22` and the two `tg_user` EC2 key pairs (eu-west-2, us-east-1). Verify `describe-snapshots` and `describe-key-pairs` no longer list them.
- [x] 6.4 Delete the old state backend: S3 bucket `lv-426-terraform-state` (after downloading its contents to `./tmp/old-state/`) and DynamoDB table `lv-426-lock-table`. Verify both return not-found.
- [x] 6.5 Delete `terraform/stages/` and all Terragrunt files and references (done early at the owner's request on 2026-12-22; the old instance itself is the rollback, not its code). Verify `git grep -i terragrunt` matches only OpenSpec history.
- [ ] 6.6 Remove the `minecraft-1` host from the owner's SSH config, and decide with the owner whether to delete the archived `tg_user` keys in Dropbox. Verify `ssh -G minecraft-1` no longer resolves to the old IP.
- [ ] 6.7 Update `docs/accounts-and-access.md` (clean-up log, state section) and `README.md` (stack table now `terraform/aws` and `terraform/minecraft`). Verify the docs mention no resource that no longer exists, and contain no account IDs or emails.

## 7. Integration check

- [ ] 7.1 From a clean checkout, run `pre-commit run --all-files`, then `terraform plan` in both root modules with the `lv426` profile. Verify both plans report no changes and CI is green on master.

## Workflow follow-up

- Run the OpenSpec verify step, then archive the change once the owner signs off.
- Open a separate change for the Minecraft version upgrade (1.16.5 → current, stepwise).
