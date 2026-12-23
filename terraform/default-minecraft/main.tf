# The default Minecraft server: a clean install (new world) alongside the
# dashwood server, one EC2 instance in the default VPC. The ec2-instance
# module also creates the security group (only TCP 25565 in), the instance
# role and profile (SSM + backup bucket), and the Elastic IP. No key pair:
# admin access is SSM Session Manager only.

locals {
  name = "lv426-default-minecraft"

  # Everything this server stores in the shared bucket lives under here.
  prefix = "servers/${var.server_name}/"

  # Java major version each supported Minecraft release needs. Add a release
  # here before setting mc_version to it (see docs/minecraft.md).
  java_versions = {
    "1.16.5" = 11
    "26.4.1" = 25
  }
}

data "aws_vpc" "default" {
  default = true
}

data "aws_subnet" "server" {
  vpc_id            = data.aws_vpc.default.id
  availability_zone = var.availability_zone
  default_for_az    = true
}

module "ec2" {
  source  = "terraform-aws-modules/ec2-instance/aws"
  version = "~> 6.4"

  name = local.name

  ami_ssm_parameter  = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-${var.ami_architecture}"
  ignore_ami_changes = true
  instance_type      = var.instance_type
  subnet_id          = data.aws_subnet.server.id

  user_data_base64 = base64gzip(templatefile("${path.module}/templates/user-data.sh.tftpl", {
    bucket          = data.aws_s3_bucket.backup.id
    prefix          = local.prefix
    mc_version      = var.mc_version
    java_xmx        = var.java_xmx
    java_major      = local.java_versions[var.mc_version]
    backup_interval = var.backup_interval
  }))
  user_data_replace_on_change = false

  root_block_device = {
    type      = "gp3"
    size      = 20
    encrypted = true
  }

  create_iam_instance_profile = true
  iam_role_name               = local.name
  iam_role_use_name_prefix    = false
  iam_role_description        = "Minecraft server (default): SSM access and its backup prefix"
  iam_role_policies = {
    ssm    = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
    backup = aws_iam_policy.backup_bucket.arn
  }

  security_group_name            = local.name
  security_group_use_name_prefix = false
  security_group_description     = "Minecraft server (default): game port only"
  security_group_vpc_id          = data.aws_vpc.default.id
  security_group_ingress_rules = {
    minecraft = {
      description = "Minecraft Java Edition"
      from_port   = 25565
      to_port     = 25565
      ip_protocol = "tcp"
      cidr_ipv4   = "0.0.0.0/0"
    }
  }

  create_eip = true
  eip_tags = {
    Name = local.name
  }
}

data "aws_route53_zone" "domain" {
  name         = var.domain
  private_zone = false
}

resource "aws_route53_record" "server" {
  zone_id = data.aws_route53_zone.domain.zone_id
  name    = "${var.dns_name}.${var.domain}"
  type    = "A"
  ttl     = 300
  records = [module.ec2.public_ip]
}
