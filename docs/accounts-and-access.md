# Accounts and access

How LV-426 is reached and who (or what) can change it. This repo is public:
account IDs, email addresses and secrets are deliberately left out. Look them
up with the commands shown, or in the owner's password manager.

## AWS

| Item | Value |
| --- | --- |
| Account | The "lv-426" account, management account of its own AWS Organization (one member). `aws sts get-caller-identity` shows the ID. |
| Home region | `eu-west-2` (London). Route53 is global. |
| Root user | Owner's `+aws` Gmail alias. MFA on. **No access keys** (deleted 2026-12-22). Use only for billing and break-glass. |
| Day-to-day access | IAM user `lv426-iac` with MFA. Its only permission is to assume the role `LV426-IaC` (AdministratorAccess, 4h sessions), and the role can only be assumed with MFA. |

A second account opened with the owner's plain Gmail address exists but holds
nothing and is not used by this project. If `aws sts get-caller-identity`
shows an account with no `lv-426-*` buckets, you are in the wrong one.

### How access works

```
lv426-iac (IAM user)  --sts:AssumeRole + MFA code-->  LV426-IaC (role, AdministratorAccess)
  access key in ~/.aws/credentials                    4-hour session, cached by the CLI
```

The access key on its own can do nothing except ask to assume the role, and
that request is refused without a current MFA code. A leaked key is useless
without the authenticator.

What lives where:

| Piece | Where | Managed by |
| --- | --- | --- |
| `LV426-IaC` role, AdministratorAccess attachment, MFA-only trust policy | IAM | Terraform `lv-426-aws`, `terraform/aws/iam.tf` (created by hand 2026-12-22 to bootstrap, imported the same day) |
| `lv426-iac` user and its `assume-lv426-iac-role` inline policy | IAM | Terraform `lv-426-aws`, `terraform/aws/iam.tf` |
| Virtual MFA device `lv426-iac` | IAM, plus the owner's authenticator app | By hand. Never in Terraform: the seed would land in state. |
| Access key | `~/.aws/credentials`, profile `[lv426-iac]`, mode 600 | By hand. Never in Terraform or the repo. |

### CLI profiles

`~/.aws/config`:

```ini
[profile lv426-iac]
region = eu-west-2
output = json

[profile lv426]
role_arn = arn:aws:iam::<account-id>:role/LV426-IaC
source_profile = lv426-iac
mfa_serial = arn:aws:iam::<account-id>:mfa/lv426-iac
duration_seconds = 14400
role_session_name = lv426-iac
region = eu-west-2
output = json
```

`~/.aws/credentials` holds the `[lv426-iac]` access key. Use `lv426` for
everything; `lv426-iac` exists only as the source of the role.

### Signing in

```bash
export AWS_PROFILE=lv426
aws sts get-caller-identity     # asks for the MFA code, then caches the session for 4h
```

Terraform cannot prompt for an MFA code, so hand it the cached session as
environment variables:

```bash
aws sts get-caller-identity --profile lv426      # enter MFA code if asked
eval "$(aws configure export-credentials --profile lv426 --format env)"
terraform plan
```

Re-run the `eval` line when the 4-hour session expires.

### Rotating or replacing the key

```bash
# with a working lv426 session (or root)
aws iam create-access-key --user-name lv426-iac      # write the new pair into ~/.aws/credentials [lv426-iac]
aws iam update-access-key --user-name lv426-iac --access-key-id <old-id> --status Inactive
aws iam delete-access-key --user-name lv426-iac --access-key-id <old-id>
```

If the phone with the authenticator is lost, sign in as root, deactivate the
MFA device on `lv426-iac` and register a new one.

### Reaching servers

Instances are managed with **SSM Session Manager**, not SSH. No key pairs, no
port 22.

```bash
brew install --cask session-manager-plugin
aws ssm start-session --target <instance-id>
```

To reach a port that is only open on the instance itself, such as a test
server on `127.0.0.1`, forward it to your Mac. See
[SSM port forwarding](ssm-port-forwarding.md).

## Terraform state (HCP Terraform)

| Item | Value |
| --- | --- |
| Organization | `lv-426` on app.terraform.io |
| Execution mode | Local: HCP Terraform stores state and locks; plans and applies run on your machine with your `lv426` role session. |
| Token | User API token, kept outside the repo in the owner's Dropbox profile folder. Export it as `TF_TOKEN_app_terraform_io`, or run `terraform login`. |

Workspaces, both in the `LV-426` project, local execution, Terraform 1.17.3:

| Workspace | Holds |
| --- | --- |
| `lv-426-aws` | Account-level AWS: the Route53 zone for abcdevelopment.co.uk (was `prod/abcd`) and shared resources. |
| `lv-426-dashwood-minecraft` | The dashwood Minecraft server (was `lv-426-minecraft`, before that `dev/das-minecraft`). |
| `lv-426-default-minecraft` | The clean-install Minecraft server. |

No AWS credentials are stored in HCP Terraform. Older experiment workspaces in
the org were removed on 2026-12-22.

## History and clean-up log

Recorded so nobody goes looking for things that were removed on purpose.

**2026-12-22**
- Root access key deleted. It and the `tg_user` key were last used in the same
  minute on 2025-10-02 (STS, us-west-2), which looks like a leaked-key check.
- The `tg_user` IAM user (AdministratorAccess, no MFA, key from 2020) was
  deactivated. Its secret had been stored as a plain-text, non-sensitive
  variable in the HCP Terraform workspace `digitaladept/LV-426`.
- `digitaladept/LV-426` workspace deleted. Its state was empty; a stuck plan from
  2020 was discarded first.
- AWS Organization created for IAM Identity Center. Identity Center was then
  abandoned: the user, permission set and account assignment all checked out,
  but the access portal never listed the account and `GetRoleCredentials`
  returned "No access", even after removing the replica region, switching to an
  AWS-owned key and signing in again. Replaced by the `lv426-iac` IAM user and
  MFA-only `LV426-IaC` role described above. The Identity Center instance,
  its user, permission set and account assignment were then deleted.
- `tg_user` deleted, with its inactive access key and IAM SSH key. Its groups
  `tf_users` (AdministratorAccess) and `tf_state_admin` were deleted too, as
  was the role-less instance profile `lv-426-tfe-instance-profile-us-east-1`.
  The local `tg_user` SSH key symlinks were moved to
  `~/.ssh/retired-2026-12-22/`; the EC2 key pairs built from that key remain
  until the old instance is terminated.
- Orphaned customer policies `tf_user`, `tf_ecr_user` and
  `tg_consolidated_state_admin` deleted.
- The Identity Center customer-managed KMS key and its us-west-2 replica were
  scheduled for deletion (replica on 2026-12-29, then the primary 7 days
  after). Cancel with `aws kms cancel-key-deletion` if ever needed.
- Old Minecraft instance stopped after a root-disk snapshot. See
  [minecraft.md](minecraft.md).
- Removed stacks: `prod/azure` (Azure resources already gone), `local/`,
  `terraform_cloud/`, `dev/sentinel`, `dev/console`, `example/`.
- Minecraft upgraded from 1.16.5 to 26.4.1. The 1.16.5 world is kept in
  `s3://lv-426-minecraft-bucket/_pre-upgrade/` until sign-off, then deleted
  when the owner signed off the same evening. The older
  `_pre-rebuild/` copy of the same world was deleted as redundant.
- Old S3 state backend deleted: bucket `lv-426-terraform-state` (state for
  `dev/das-minecraft`, `prod/abcd`, `prod/azure`, `example`) and DynamoDB
  table `lv-426-lock-table`. The files were downloaded to the owner's machine
  first, not into this repo.
- Leftovers from the 2020 Terraform Enterprise experiment in us-east-1 were
  removed: two unattached Elastic IPs ($7.20 a month as idle public IPv4) and
  the RDS final snapshot `lv-426-tfe-rds-…-final-snapshot` (50 GB).
