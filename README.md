# LV-426

[![terraform](https://img.shields.io/github/actions/workflow/status/abuxton/LV-426/terraform.yml?branch=main&label=terraform&logo=github)](https://github.com/abuxton/LV-426/actions/workflows/terraform.yml)
[![License: Unlicense](https://img.shields.io/github/license/abuxton/LV-426)](https://github.com/abuxton/LV-426/blob/main/LICENSE)
[![Terraform](https://img.shields.io/badge/Terraform-%3E%3D1.17-844FBA?logo=terraform&logoColor=white)](https://github.com/abuxton/LV-426/tree/main/terraform)
[![AWS](https://img.shields.io/badge/AWS-eu--west--2-FF9900?logo=amazonwebservices&logoColor=white)](https://github.com/abuxton/LV-426/blob/main/docs/accounts-and-access.md)
[![Minecraft](https://img.shields.io/badge/Minecraft-26.4.1-62B47A)](https://github.com/abuxton/LV-426/blob/main/docs/minecraft.md)

Terraform for a small personal AWS estate: family Minecraft servers and the
abcdevelopment.co.uk DNS zone.

## Stacks

State is in HCP Terraform (org `lv-426`), one workspace per stack, local execution.

| Stack | Workspace | Manages |
| --- | --- | --- |
| [`terraform/aws`](terraform/aws) | `lv-426-aws` | Route53 zone for abcdevelopment.co.uk (live Google mail: never destroy), the IaC login role and user, and the shared Minecraft backup bucket. |
| [`terraform/dashwood-minecraft`](terraform/dashwood-minecraft) | `lv-426-dashwood-minecraft` | The family Minecraft server, `mc.abcdevelopment.co.uk`. |
| [`terraform/default-minecraft`](terraform/default-minecraft) | `lv-426-default-minecraft` | A second, clean-install Minecraft server (not yet deployed). |

Each Minecraft server backs up to its own folder, `servers/<name>/`, in the
shared bucket, and can reach only that folder.

## Repository layout

| Path | Contents |
| --- | --- |
| `docs/` | [Accounts and access](docs/accounts-and-access.md), the [Minecraft runbook](docs/minecraft.md), [SSM port forwarding](docs/ssm-port-forwarding.md). |
| `scripts/` | Operational helpers (power, backup check, export, upgrade, SSM). Each has `--help`. |
| `openspec/` | Planned and archived changes ([OpenSpec](https://github.com/Fission-AI/OpenSpec)). |
| `PLAN.md` | The living plan. |
| `Brewfile` | Tools for a fresh Mac. |

## Access

- **AWS:** IAM user `lv426-iac` with MFA assumes the `LV426-IaC` role (CLI profile
  `lv426`). No root keys, no SSO.
- **Servers:** SSM Session Manager only. No SSH keys, no port 22.

```bash
aws sts get-caller-identity --profile lv426   # asks for the MFA code
eval "$(aws configure export-credentials --profile lv426 --format env)"
cd terraform/<stack> && terraform init && terraform plan
```

Pre-commit hooks and the `terraform` workflow run fmt, validate, tflint and
shellcheck on every change.

## License

[Unlicense](LICENSE): public domain.
