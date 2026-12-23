# The instance role itself is created by the ec2-instance module (main.tf).
# This policy is the only AWS access the server gets besides SSM: read and
# write under its own prefix in the shared bucket. No DeleteObject, and nothing
# outside the prefix, so this host cannot damage another server's backup.

resource "aws_iam_policy" "backup_bucket" {
  name        = "${local.name}-backup-bucket"
  description = "Minecraft server (default): read/write its prefix in the backup bucket"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListOwnPrefix"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = data.aws_s3_bucket.backup.arn
        Condition = {
          StringLike = { "s3:prefix" = ["${local.prefix}*"] }
        }
      },
      {
        Sid      = "ReadWriteOwnPrefix"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "${data.aws_s3_bucket.backup.arn}/${local.prefix}*"
      },
    ]
  })
}
