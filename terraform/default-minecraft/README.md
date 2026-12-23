# terraform/default-minecraft

A clean Minecraft install (a new world) that runs alongside the dashwood
server. State: HCP Terraform org `lv-426`, workspace `lv-426-default-minecraft`
(local execution). The runbook is [docs/minecraft.md](../../docs/minecraft.md).

It uses the shared bucket `lv-426-minecraft-bucket` (owned by
[terraform/aws](../aws/)) and can read and write only
`servers/<server_name>/` (`servers/default/` by default).

| File | Manages |
| --- | --- |
| `bucket.tf` | Reads the shared bucket (data source only). |
| `main.tf` | The instance `lv426-default-minecraft` via `terraform-aws-modules/ec2-instance` (security group, instance role and profile, Elastic IP), plus the `mc-default` DNS record. |
| `iam.tf` | Read/write on its own folder only. No delete. |
| `templates/user-data.sh.tftpl` | First-boot bootstrap: Java, restore from its folder or, if that is empty, download the jar from Mojang (SHA-1 checked) and accept the EULA so a new world is generated; systemd units; backup timer. |
| `variables.tf` | As dashwood, plus `bucket` and `server_name` (the folder). |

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

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_ec2"></a> [ec2](#module\_ec2) | terraform-aws-modules/ec2-instance/aws | ~> 6.4 |

## Resources

| Name | Type |
| ---- | ---- |
| [aws_iam_policy.backup_bucket](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_policy) | resource |
| [aws_route53_record.server](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_record) | resource |
| [aws_route53_zone.domain](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/route53_zone) | data source |
| [aws_s3_bucket.backup](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/s3_bucket) | data source |
| [aws_subnet.server](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/subnet) | data source |
| [aws_vpc.default](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/vpc) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_ami_architecture"></a> [ami\_architecture](#input\_ami\_architecture) | Amazon Linux 2023 AMI architecture. | `string` | `"arm64"` | no |
| <a name="input_availability_zone"></a> [availability\_zone](#input\_availability\_zone) | Availability zone for the server, in the default VPC. | `string` | `"eu-west-2a"` | no |
| <a name="input_backup_interval"></a> [backup\_interval](#input\_backup\_interval) | How often the server syncs to the backup bucket, as a systemd time span. | `string` | `"15min"` | no |
| <a name="input_bucket"></a> [bucket](#input\_bucket) | Existing backup bucket, owned by terraform/aws. This server uses servers/<server\_name>/ only. | `string` | `"lv-426-minecraft-bucket"` | no |
| <a name="input_dns_name"></a> [dns\_name](#input\_dns\_name) | Host name for the server inside var.domain. | `string` | `"mc-default"` | no |
| <a name="input_domain"></a> [domain](#input\_domain) | Existing Route53 zone that holds the server's DNS name. | `string` | `"abcdevelopment.co.uk"` | no |
| <a name="input_instance_type"></a> [instance\_type](#input\_instance\_type) | EC2 instance type. Must match ami\_architecture (t4g = arm64, t3 = x86\_64). | `string` | `"t4g.medium"` | no |
| <a name="input_java_xmx"></a> [java\_xmx](#input\_java\_xmx) | Maximum Java heap for the server (-Xmx). 3G suits 26.x on a t4g.medium (3.8 GB RAM); 1.16.5 ran on 2G. | `string` | `"3G"` | no |
| <a name="input_mc_version"></a> [mc\_version](#input\_mc\_version) | Minecraft server version to run. On a clean install the jar is downloaded from Mojang and checked against its SHA-1; after that it is restored from the backup folder. The version must be listed in local.java\_versions. | `string` | `"26.4.1"` | no |
| <a name="input_server_name"></a> [server\_name](#input\_server\_name) | Short name for this server's folder in the bucket (servers/<server\_name>/). Changing it after the first boot starts a new, empty world. | `string` | `"default"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_backup_location"></a> [backup\_location](#output\_backup\_location) | Where this server's backup lives. |
| <a name="output_dns_name"></a> [dns\_name](#output\_dns\_name) | Address players connect to. |
| <a name="output_instance_id"></a> [instance\_id](#output\_instance\_id) | EC2 instance ID of the server. |
| <a name="output_instance_role_arn"></a> [instance\_role\_arn](#output\_instance\_role\_arn) | IAM role the server runs as. |
| <a name="output_public_ip"></a> [public\_ip](#output\_public\_ip) | The server's Elastic IP. |
| <a name="output_ssm_session_command"></a> [ssm\_session\_command](#output\_ssm\_session\_command) | Open an admin shell on the server. |
<!-- END_TF_DOCS -->