# The world backup: a mirror of the server directory. It is the only copy of
# the world, so Terraform must never destroy or replace it. No versioning, by
# the owner's choice; _pre-rebuild/ holds a one-off copy taken on 2026-12-22.

resource "aws_s3_bucket" "backup" {
  bucket = "lv-426-minecraft-bucket"

  tags = {
    Name = "lv-426-minecraft-bucket"
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "backup" {
  bucket = aws_s3_bucket.backup.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "backup" {
  bucket = aws_s3_bucket.backup.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
    bucket_key_enabled = false
  }
}
