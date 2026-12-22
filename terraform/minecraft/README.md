# terraform/minecraft

The family Minecraft server. State: HCP Terraform org `lv-426`, workspace
`lv-426-minecraft` (local execution). The runbook is
[docs/minecraft.md](../../docs/minecraft.md).

| File | Manages |
| --- | --- |
| `bucket.tf` | The world backup bucket `lv-426-minecraft-bucket`, imported and protected with `prevent_destroy`. |
| `main.tf` | The instance via `terraform-aws-modules/ec2-instance` (it also creates the security group, instance role and profile, and the Elastic IP), plus the `mc` DNS record. |
| `iam.tf` | The bucket policy attached to the instance role. |
| `templates/user-data.sh.tftpl` | First-boot bootstrap: Java, restore from the bucket, systemd units, backup timer. |
| `variables.tf` | Game version (must be a key of `local.java_versions` in `main.tf`, which picks the Java), instance type and architecture, AZ, backup interval, heap, DNS name. |

## Run

```bash
export TF_TOKEN_app_terraform_io=...        # HCP Terraform user token
aws sts get-caller-identity --profile lv426 # MFA prompt if the session expired
eval "$(aws configure export-credentials --profile lv426 --format env)"
terraform init
terraform plan
```

Changing `user_data` (the template or its variables) does not replace a
running server (`user_data_replace_on_change = false`). The AWS provider stops
and starts the instance to store the new script, which works as a reboot. The
script itself only runs on a new instance's first boot, so it takes effect on
the next rebuild.

Upgrading the game is a procedure, not just a variable change. See
"Upgrading the game version" in the runbook and
`scripts/minecraft-upgrade.sh`.
