variable "mc_version" {
  description = "Minecraft server version to run. On a clean install the jar is downloaded from Mojang and checked against its SHA-1; after that it is restored from the backup folder. The version must be listed in local.java_versions."
  type        = string
  default     = "26.4.1"

  validation {
    condition     = contains(keys(local.java_versions), var.mc_version)
    error_message = "mc_version has no Java mapping: add it to local.java_versions in main.tf (supported now: 1.16.5, 26.4.1)."
  }
}

variable "instance_type" {
  description = "EC2 instance type. Must match ami_architecture (t4g = arm64, t3 = x86_64)."
  type        = string
  default     = "t4g.medium"
}

variable "ami_architecture" {
  description = "Amazon Linux 2023 AMI architecture."
  type        = string
  default     = "arm64"

  validation {
    condition     = contains(["arm64", "x86_64"], var.ami_architecture)
    error_message = "ami_architecture must be arm64 or x86_64."
  }
}

variable "availability_zone" {
  description = "Availability zone for the server, in the default VPC."
  type        = string
  default     = "eu-west-2a"
}

variable "backup_interval" {
  description = "How often the server syncs to the backup bucket, as a systemd time span."
  type        = string
  default     = "15min"

  validation {
    condition     = can(regex("^[0-9]+(s|min|h)$", var.backup_interval))
    error_message = "backup_interval must be a systemd time span such as 15min."
  }
}

variable "java_xmx" {
  description = "Maximum Java heap for the server (-Xmx). 3G suits 26.x on a t4g.medium (3.8 GB RAM); 1.16.5 ran on 2G."
  type        = string
  default     = "3G"

  validation {
    condition     = can(regex("^[0-9]+[MG]$", var.java_xmx))
    error_message = "java_xmx must look like 2G or 1536M."
  }
}

variable "domain" {
  description = "Existing Route53 zone that holds the server's DNS name."
  type        = string
  default     = "abcdevelopment.co.uk"
}

variable "dns_name" {
  description = "Host name for the server inside var.domain."
  type        = string
  default     = "mc-default"
}

variable "bucket" {
  description = "Existing backup bucket, owned by terraform/aws. This server uses servers/<server_name>/ only."
  type        = string
  default     = "lv-426-minecraft-bucket"
}

variable "server_name" {
  description = "Short name for this server's folder in the bucket (servers/<server_name>/). Changing it after the first boot starts a new, empty world."
  type        = string
  default     = "default"

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.server_name))
    error_message = "server_name must be lower-case letters, digits and hyphens."
  }
}
