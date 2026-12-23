# The Minecraft backup bucket, shared by every server stack. Each server keeps
# its files under servers/<name>/ (dashwood, default, ...) and its instance
# role can read and write only there. The bucket holds the only copy of the
# worlds, so Terraform must never destroy or replace it. No versioning, by the
# owner's choice.
#
# Moved here from terraform/minecraft (later dashwood-minecraft) on 2026-12-23.
# The import blocks adopt it without change; dashwood forgets it with
# `removed` blocks.

import {
  to = aws_s3_bucket.minecraft
  id = "lv-426-minecraft-bucket"
}

import {
  to = aws_s3_bucket_public_access_block.minecraft
  id = "lv-426-minecraft-bucket"
}

import {
  to = aws_s3_bucket_server_side_encryption_configuration.minecraft
  id = "lv-426-minecraft-bucket"
}

resource "aws_s3_bucket" "minecraft" {
  bucket = "lv-426-minecraft-bucket"

  tags = {
    Name = "lv-426-minecraft-bucket"
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "minecraft" {
  bucket = aws_s3_bucket.minecraft.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "minecraft" {
  bucket = aws_s3_bucket.minecraft.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
    bucket_key_enabled = false
  }
}
