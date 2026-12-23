LV-426
------

Terraform for a small personal AWS estate:

| Stack | What it manages |
| --- | --- |
| `terraform/dashwood-minecraft` (workspace `lv-426-dashwood-minecraft`) | The family Minecraft server (dashwood). See [docs/minecraft.md](docs/minecraft.md). |
| `terraform/default-minecraft` (workspace `lv-426-default-minecraft`) | A second, clean-install Minecraft server. |
| `terraform/aws` (workspace `lv-426-aws`) | Route53 DNS for abcdevelopment.co.uk, including the Google mail records (live: never destroy), the IaC login role and user, and the shared Minecraft backup bucket (one `servers/<name>/` folder per server). |

### Access in brief

- AWS: IAM user `lv426-iac` with MFA, which assumes the `LV426-IaC` role
  (CLI profile `lv426`, 4-hour sessions). No root keys, no SSO.
- Servers: SSM Session Manager only. No SSH keys, no port 22. Private ports
  are reached through SSM port forwarding, see
  [docs/ssm-port-forwarding.md](docs/ssm-port-forwarding.md).
- State: HCP Terraform org `lv-426`, workspaces `lv-426-aws`,
  `lv-426-dashwood-minecraft` and `lv-426-default-minecraft`, local execution.

```bash
aws sts get-caller-identity --profile lv426      # asks for the MFA code
eval "$(aws configure export-credentials --profile lv426 --format env)"
terraform plan
```

Start with [docs/accounts-and-access.md](docs/accounts-and-access.md) for the
full sign-in setup, key rotation, where state lives and what was cleaned up.
Operational helpers live in `scripts/` (each has `--help`) and are listed in
[docs/minecraft.md](docs/minecraft.md#everyday-commands). Planned work is tracked
with [OpenSpec](https://github.com/Fission-AI/OpenSpec) under `openspec/`.

The rest of this README is the original collection of Terraform links and
notes.

---

A host repository for experimenting with Terraform and related tools (hence the whimsical name).

Also to collect tools in relevant reference file, based on tooling from an OSX workstation (hence Brewfile, bundler etc)

Some one beat me to this little project but I'm going to use it a a reference not a blocker to self learning http://eddwardo.github.io/terraform/cloud/iac/2019/06/24/terraform-project-structure/

### Tools

* tfenv, akin to rbenv or pyenv for terraform version management https://github.com/tfutils/tfenv
* terraform, https://learn.hashicorp.com/terraform/getting-started/install.html installed via `tfenv`.

* Atlantis, if you are going to C(x) from source you may as well use source to log. https://github.com/runatlantis/atlantis
* Terraform Import extras, https://github.com/dtan4/terraforming, and now https://github.com/dcaponi/tfrewind
* Terraform import extension to convert .tfstate to .hcl https://gitlab.com/Nowaker/terraform-import-as-hcl
* Puppet/Bolt Provisioner
  * https://puppet.com/blog/cloud-provisioning-terraform-and-bolt/
  * https://www.terraform.io/docs/provisioners/puppet.html
  * https://github.com/rodjek/terraform-provisioner-puppet
* security scanning .tf https://github.com/liamg/tfsec, and associated workflow https://github.com/marketplace/actions/terraform-security-scan
* github workflows, https://github.com/marketplace?utf8=%E2%9C%93&query=terraform
* https://github.com/gruntwork-io/pre-commit
* https://github.com/abuxton/terraform-module-template #reference for tf module files.
* https://github.com/servian/hashiqube/ all in a box
* tf docs, https://github.com/segmentio/terraform-docs
* output improvement https://github.com/coinbase/terraform-landscape
* graphing or resources and state data manipulation https://github.com/camptocamp/terraboard
* opinionated development kit https://github.com/boltops-tools/terraspace
* pipeline validation https://github.com/GoogleCloudPlatform/terraform-validator
* migration tool https://github.com/cneralich/tfe-tfc-migration-tool
* AWS TE API cli <https://github.com/awslabs/tecli>

### Config

* AWS, ~/aws/credentials is obviously required.
* command line and credentials, https://blog.gruntwork.io/authenticating-to-aws-with-the-credentials-file-d16c0fbcbf9e
* gitignore, https://github.com/github/gitignore/blob/master/Terraform.gitignore
* https://www.terraform.io/docs/commands/cli-config.html#credentials
* https://github.com/tonedefdev/terracreds

### Interfaces

* AWS, https://console.aws.amazon.com/ obv. you need to know where the AWS console is so you can do the initial config and or setup.
* Azure, https://portal.azure.com, cos why use one cloud when you can hybridize (is that even a word)
* GCP, https://console.cloud.google.com/

## intergration

* https://github.com/timidri/terraform-aws-pe_arch
* Vault and TF, https://www.hashicorp.com/resources/using-dynamic-secrets-in-terraform/

### Links

* https://github.com/shuaibiyy/awesome-terraform
* https://github.com/brikis98/terraform-up-and-running-code/tree/master/code/terraform
* https://testdriven.io/blog/running-vault-and-consul-on-kubernetes/
* https://kubernetes.io/docs/tasks/tools/install-minikube/
* https://kubernetes.io/docs/reference/kubectl/cheatsheet/
* https://medium.com/faun/10-useful-kubernetes-tools-ddffa62089cc
* https://github.com/hashicorp/awesome-terraform-enterprise

#### helpful

* https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/instancedata-data-retrieval.html
* https://www.terraform.io/docs/backends/types/remote.html#excluding-files-from-upload-with-terraformignore
* https://github.com/abuxton/TFE-Vagrant

## Learning

https://learn.hashicorp.com/terraform?utm_source=terraform_io
all three platforms, and more, plus links to hashicorps public code examples to support the tutorials.

Azures platform best practices https://registry.terraform.io/modules/aztfmod/caf/azurerm/latest

a series of modules for gcp start with the bootstrap one https://github.com/terraform-google-modules all available on the regsitry too.

read up on aws well architected framework and you'll find github/gitlab code for terraform to follow this structure https://rst.software/blog/2020/08/the-5-pillars-of-the-aws-well-architected-framework-i-operational-excellence/
https://github.com/awslabs/aws-well-architected-labs
