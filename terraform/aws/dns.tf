# abcdevelopment.co.uk: live website, blog and Google mail.
# The zone and the MX record must never be destroyed: recreating the zone
# changes its name servers and breaks mail until the registrar is updated.

locals {
  domain = "abcdevelopment.co.uk"
}

resource "aws_route53_zone" "abcd" {
  name    = local.domain
  comment = "Managed by Terraform"

  tags = {
    Name = local.domain
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_route53_record" "mx" {
  zone_id = aws_route53_zone.abcd.zone_id
  name    = local.domain
  type    = "MX"
  ttl     = 300
  records = [
    "1 ASPMX.L.GOOGLE.COM",
    "5 ALT2.ASPMX.L.GOOGLE.COM",
    "10 ALT1.ASPMX.L.GOOGLE.COM",
  ]

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_route53_record" "mail" {
  zone_id = aws_route53_zone.abcd.zone_id
  name    = "mail.${local.domain}"
  type    = "CNAME"
  ttl     = 300
  records = ["ghs.googlehosted.com"]
}

resource "aws_route53_record" "blog" {
  zone_id = aws_route53_zone.abcd.zone_id
  name    = "blog.${local.domain}"
  type    = "CNAME"
  ttl     = 300
  records = ["abuxton.github.io"]
}

resource "aws_route53_record" "www" {
  zone_id = aws_route53_zone.abcd.zone_id
  name    = "www.${local.domain}"
  type    = "CNAME"

  alias {
    name                   = aws_route53_record.blog.fqdn
    zone_id                = aws_route53_zone.abcd.zone_id
    evaluate_target_health = false
  }
}
