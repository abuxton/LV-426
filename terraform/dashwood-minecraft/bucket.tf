# The backup bucket is owned by terraform/aws (moved there on 2026-12-23) and
# shared with the other server stacks. This server keeps its files under
# local.prefix only.

data "aws_s3_bucket" "backup" {
  bucket = var.bucket
}

# Forget the bucket without touching it: terraform/aws now manages it.
removed {
  from = aws_s3_bucket.backup
  lifecycle {
    destroy = false
  }
}

removed {
  from = aws_s3_bucket_public_access_block.backup
  lifecycle {
    destroy = false
  }
}

removed {
  from = aws_s3_bucket_server_side_encryption_configuration.backup
  lifecycle {
    destroy = false
  }
}
