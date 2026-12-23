terraform {
  required_version = ">= 1.17.0"

  cloud {
    organization = "lv-426"

    workspaces {
      name = "lv-426-default-minecraft"
    }
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
