# terraform/aws

Account-level AWS for LV-426. State: HCP Terraform org `lv-426`, workspace
`lv-426-aws` (local execution).

| File | Manages |
| --- | --- |
| `dns.tf` | The abcdevelopment.co.uk hosted zone and its records: Google mail (MX, `mail`), `blog` and `www` (GitHub Pages). |
| `iam.tf` | The IaC login: user `lv426-iac` and the MFA-only role `LV426-IaC`. |

## Never destroy

The zone, the MX record, the `LV426-IaC` role and the `lv426-iac` user carry
`prevent_destroy`. Recreating the zone gives it new name servers and breaks
mail and the website until the registrar is updated. Do not remove those
guards to "make a plan work": find out why the plan wants to replace them.

The Minecraft DNS name (`mc`) lives in `terraform/minecraft`, not here.

## Run

```bash
export TF_TOKEN_app_terraform_io=...        # HCP Terraform user token
aws sts get-caller-identity --profile lv426 # MFA prompt if the session expired
eval "$(aws configure export-credentials --profile lv426 --format env)"
terraform init
terraform plan
```

See [docs/accounts-and-access.md](../../docs/accounts-and-access.md).
