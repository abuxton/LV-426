provider "aws" {
  region = "eu-west-2"

  default_tags {
    tags = {
      Project   = "LV-426"
      ManagedBy = "terraform"
    }
  }
}
