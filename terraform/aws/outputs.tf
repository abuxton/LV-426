output "zone_id" {
  description = "Route53 hosted zone ID for abcdevelopment.co.uk."
  value       = aws_route53_zone.abcd.zone_id
}

output "name_servers" {
  description = "Name servers for abcdevelopment.co.uk. These must match the registrar's delegation."
  value       = aws_route53_zone.abcd.name_servers
}
