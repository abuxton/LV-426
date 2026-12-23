# The backup bucket is owned by terraform/aws and shared with the other server
# stacks. This server keeps its files under local.prefix only.

data "aws_s3_bucket" "backup" {
  bucket = var.bucket
}
