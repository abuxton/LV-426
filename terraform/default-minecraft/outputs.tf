output "instance_id" {
  description = "EC2 instance ID of the server."
  value       = module.ec2.id
}

output "public_ip" {
  description = "The server's Elastic IP."
  value       = module.ec2.public_ip
}

output "dns_name" {
  description = "Address players connect to."
  value       = aws_route53_record.server.fqdn
}

output "ssm_session_command" {
  description = "Open an admin shell on the server."
  value       = "aws ssm start-session --profile lv426 --target ${module.ec2.id}"
}

output "instance_role_arn" {
  description = "IAM role the server runs as."
  value       = module.ec2.iam_role_arn
}

output "backup_location" {
  description = "Where this server's backup lives."
  value       = "s3://${data.aws_s3_bucket.backup.id}/${local.prefix}"
}
