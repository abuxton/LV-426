# terraform/aws

Account-level AWS for LV-426. State: HCP Terraform org `lv-426`, workspace
`lv-426-aws` (local execution).

| File | Manages |
| --- | --- |
| `dns.tf` | The abcdevelopment.co.uk hosted zone and its records: Google mail (MX, `mail`), `blog` and `www` (GitHub Pages). |
| `iam.tf` | The IaC login: user `lv426-iac` and the MFA-only role `LV426-IaC`. |
| `bucket.tf` | The shared Minecraft backup bucket `lv-426-minecraft-bucket` (imported 2026-12-23 from the server stack). Each server uses `servers/<name>/`. |

## Never destroy

The zone, the MX record, the `LV426-IaC` role, the `lv426-iac` user and the
Minecraft bucket carry
`prevent_destroy`. Recreating the zone gives it new name servers and breaks
mail and the website until the registrar is updated. Do not remove those
guards to "make a plan work": find out why the plan wants to replace them.

The Minecraft DNS names (`mc`, `mc-default`) live in the server stacks, not here.

## Run

```bash
export TF_TOKEN_app_terraform_io=...        # HCP Terraform user token
aws sts get-caller-identity --profile lv426 # MFA prompt if the session expired
eval "$(aws configure export-credentials --profile lv426 --format env)"
terraform init
terraform plan
```

See [docs/accounts-and-access.md](../../docs/accounts-and-access.md).

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | 6.75.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_iam_role.lv426_iac](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy_attachment.lv426_iac_admin](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_user.lv426_iac](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_user) | resource |
| [aws_iam_user_policy.assume_lv426_iac_role](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_user_policy) | resource |
| [aws_route53_record.blog](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_record) | resource |
| [aws_route53_record.mail](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_record) | resource |
| [aws_route53_record.mx](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_record) | resource |
| [aws_route53_record.www](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_record) | resource |
| [aws_route53_zone.abcd](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_zone) | resource |
| [aws_s3_bucket.minecraft](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket) | resource |
| [aws_s3_bucket_public_access_block.minecraft](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_public_access_block) | resource |
| [aws_s3_bucket_server_side_encryption_configuration.minecraft](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_server_side_encryption_configuration) | resource |

## Inputs

No inputs.

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_minecraft_bucket"></a> [minecraft\_bucket](#output\_minecraft\_bucket) | Shared Minecraft backup bucket. Each server stack uses servers/<name>/ inside it. |
| <a name="output_name_servers"></a> [name\_servers](#output\_name\_servers) | Name servers for abcdevelopment.co.uk. These must match the registrar's delegation. |
| <a name="output_zone_id"></a> [zone\_id](#output\_zone\_id) | Route53 hosted zone ID for abcdevelopment.co.uk. |
<!-- END_TF_DOCS -->