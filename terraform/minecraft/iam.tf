# The instance role itself is created by the ec2-instance module (main.tf).
# This policy is the only AWS access the server gets besides SSM: read and
# write on the backup bucket. No DeleteObject, so a compromised host cannot
# wipe the mirror.

resource "aws_iam_policy" "backup_bucket" {
  name        = "lv426-minecraft-backup-bucket"
  description = "Minecraft server: read/write the world backup bucket"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListBackupBucket"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = aws_s3_bucket.backup.arn
      },
      {
        Sid      = "ReadWriteBackupObjects"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "${aws_s3_bucket.backup.arn}/*"
      },
    ]
  })
}
