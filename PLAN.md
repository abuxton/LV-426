# LV-426

Detailed plan: `openspec/changes/modernise-lv426-terraform/` (tasks.md is the source of truth for checks).

## Check every change automatically {#ci}
tech: GitHub Actions, pre-commit, tflint
files: [.github/**, .pre-commit-config.yaml, .tflint.hcl, Brewfile]
- [x] Two new Terraform stacks that store state in HCP Terraform {#ci-roots}
  by: claude
- [x] Lint rules for Terraform {#ci-tflint}
  by: claude
- [x] Checks that run before every commit, including secret detection {#ci-precommit}
  by: claude
- [x] Checks that run on every pull request {#ci-actions}
  by: claude
- [x] Tool list for a fresh Mac {#ci-brewfile}
  by: claude
- [x] Rename the default branch from master to main {#ci-main-branch}
  by: claude
  tech: after the cleanup PR merges: GitHub branch rename (keeps redirects, retargets open PRs), workflow push trigger master→main, local clones `git branch -m master main && git fetch origin && git branch -u origin/main main && git remote set-head origin -a`

## Keep the abcdevelopment.co.uk DNS and mail safe {#dns}
tech: terraform/aws, Route53 import, workspace lv-426-aws
needs: [ci]
files: [terraform/aws/dns.tf, terraform/aws/outputs.tf, terraform/aws/README.md]
- [x] Bring the zone and records into code without changing them {#dns-import}
  by: claude
- [x] Remove the dangling lv-426 delegation {#dns-ns}
  by: claude

## Sign in safely to change AWS {#access}
tech: IAM user lv426-iac + MFA → role LV426-IaC, imported into terraform/aws
needs: [ci]
files: [terraform/aws/iam.tf, docs/accounts-and-access.md]
- [x] MFA-only login replaces root and tg_user {#access-login}
  by: claude
- [x] Manage the login role and user in code {#access-import}
  by: claude

## Keep the world backup safe {#backup}
tech: S3 bucket lv-426-minecraft-bucket imported into terraform/minecraft
needs: [ci]
files: [terraform/aws/bucket.tf]
- [x] Take a one-off safety copy of the backup {#backup-copy}
  by: claude
- [x] Bring the bucket into code, protected from deletion {#backup-import}
  by: claude

## Bring the Minecraft server back {#server}
tech: terraform/minecraft, EC2 t4g.medium, AL2023, Java 11, systemd, SSM, EIP, mc.abcdevelopment.co.uk
needs: [backup, access]
links: [dns]
files: [terraform/dashwood-minecraft/**, terraform/default-minecraft/**, docs/minecraft.md, docs/minecraft-restore.md, scripts/minecraft-upgrade.sh]
- [x] Server rebuilds itself from the backup at version 1.16.5 {#server-build}
  by: claude
- [x] Players join at mc.abcdevelopment.co.uk {#server-join}
  by: claude
  tech: owner joined with their current account 2026-12-22; their pre-migration save was copied to it; non-whitelisted refusal seen in log (task 5.8)
- [x] Server backs itself up every 15 minutes {#server-backup}
  by: claude
- [x] Upgrade the game to the latest release (26.4.1) {#server-upgrade}
  by: claude
  from: roadmap
  tech: openspec change upgrade-minecraft-server; rehearse on a copy, step 1.17.1→1.18.2→1.20.4→1.21.11→26.4.1, owner approves before cutover
- [x] Rehearsal converted cleanly through every step; owner approved it at 20:42 {#upgrade-rehearsal}
  by: claude
- [x] Live server switched to 26.4.1; old layout removed from the S3 backup {#upgrade-cutover}
  by: claude
- [x] Rebuild from Terraform and S3 gives the same 26.4.1 server {#upgrade-rebuild}
  by: claude
  tech: Java picked from mc_version (local.java_versions); restore skips _pre-*; -replace rebuild verified 2026-12-22
- [x] Turn the server off and on with one command; off over Christmas {#server-power}
  by: claude
  tech: scripts/minecraft-power.sh; stopped 2026-12-22 after a matching backup; unused 1.15–1.21 jars and libraries removed from disk and bucket
- [x] Reusable helpers kept in scripts/ (ssm-run, mc-status, audit, backup-check, drift-check, upgrade) {#ops-scripts}
  by: claude
- [x] Owner plays 30 minutes on the upgraded server; memory and lag checked {#upgrade-soak}
  by: claude
  tech: tasks 5.3 and 7.1
- [x] Delete the 1.16.5 leftovers after the owner signs off {#upgrade-cleanup}
  by: claude
  tech: /opt/minecraft/server-1.16.5 went with the old instance; _pre-upgrade/ in S3 remains (task 7.3)

- [x] Second, brand-new Minecraft server that backs up to its own folder in the same bucket {#server-default}
  by: claude
  from: agent
  tech: terraform/default-minecraft, prefix s3://lv-426-minecraft-bucket/servers/default/, names lv426-default-minecraft, DNS mc-default; dashwood restore/export/backup-check exclude servers/*

- [x] Shared bucket owned by terraform/aws; each server in its own folder {#bucket-central}
  by: claude
  from: agent
  tech: import into lv-426-aws; dashwood root → servers/dashwood/ (copy, verify, rebuild, then owner-approved root delete)
  status: 2026-12-23 copy verified (2,669 objects, 1,135,549,517 bytes, keys/sizes/ETags match); bucket imported into lv-426-aws; dashwood rebuilt from servers/dashwood/ (i-06c3c08bb4ffccf73, 2,670 files, bucket matches), stopped again; pre-rebuild disk snapshot snap-03adb6bc35f2ea720
- [x] Guide for running a copy of the world without Terraform: single-player, a home or local server, or a hosted server {#server-restore-guide}
  by: claude
  tech: docs/minecraft-restore.md; starts from the world zip made by scripts/minecraft-export.sh --world-zip
- [ ] Delete the old copy of the dashwood world at the bucket root, once the owner approves {#bucket-root-cleanup}
  from: agent
  tech: admin role; delete every key not under servers/ after a final count/bytes check against servers/dashwood/; then snap-03adb6bc35f2ea720 can go too

## Approve the switch to the new server {#signoff}
kind: human
needs: [server]
- [ ] Owner confirms the new server is the live one {#signoff-ok}
  from: roadmap

## Clear away the old setup {#cleanup}
tech: terminate mc-public, delete snapshot, key pairs, S3/DynamoDB state backend, terraform/stages
needs: [signoff]
- [ ] Remove the old server and its leftovers {#cleanup-aws}
  from: roadmap
- [x] Remove the old Terragrunt code {#cleanup-code}
  by: claude

## decisions
- 2026-12-22: Identity Center abandoned (portal never listed the account); IAM user + MFA role used instead.
- 2026-12-22: Two plain Terraform stacks (terraform/aws, terraform/minecraft) with HCP Terraform state replace Terragrunt.
- 2026-12-22: tflint installed from the GitHub release into ~/.local/bin; Homebrew no longer ships it.
- 2026-12-22: Owner asked to remove all Terragrunt references now; terraform/stages deleted before cutover (rollback relies on the stopped old instance, not its code).
- 2026-12-22: Safety copy of the world backup kept in the same bucket under _pre-rebuild/ (server-side copy); the server's restore excludes that prefix.
- 2026-12-22: The ec2-instance module (v6) creates the server's security group, role and Elastic IP itself, so the separate security-group module was dropped.
- 2026-12-22: Fixed clean stop: ExecStop now waits for Java to exit and treats 143 as success; before, systemd SIGTERMed Java immediately and the stop-time backup was skipped.
- 2026-12-22: upgrade 1.16.5 → 26.4.1 as its own change (upgrade-minecraft-server). Rehearse in place with the live server stopped, step through milestone versions, owner joins the rehearsal over SSM port forwarding before cutover; live 1.16.5 directory and _pre-upgrade/ S3 copy kept until sign-off.
- 2026-12-22: Upgrade rehearsed in place on the live instance with the server stopped (not on a second instance); owner joined the rehearsal over an SSM port-forward on 127.0.0.1 and approved before cutover.
- 2026-12-22: After the upgrade, the bucket root was mirrored once with deletes from the admin role (2,226 old-layout objects) — the instance role keeps no s3:DeleteObject; scripts/minecraft-backup-check.sh repeats the check.
- 2026-12-22: Reusable ops helpers live in scripts/ and are committed; ./tmp is scratch only.
- 2026-12-22: The server is turned off when not needed (scripts/minecraft-power.sh) rather than running 24/7; it's off over the Christmas close-down. A scheduled or on-demand start can come later as its own change.
- 2026-12-23: terraform/minecraft split into dashwood-minecraft (the existing family server, workspace lv-426-dashwood-minecraft) and default-minecraft (a clean install). The bucket stays owned by dashwood; default reads it as a data source and keeps everything under servers/default/. Dashwood's restore, export and backup-check skip servers/* so neither server touches the other's files.
- 2026-12-23: The backup bucket moves to terraform/aws (state-only: import there, `removed` with destroy=false in dashwood). Every server keeps its files under servers/<name>/ — dashwood moves from the bucket root to servers/dashwood/ by server-side copy, verified by count and bytes; the root copy is deleted only after a rebuild from the new folder and owner approval. The default server downloads its jar from Mojang (SHA-1 checked) instead of reading dashwood's files.
