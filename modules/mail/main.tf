locals {
  apex_txt = compact(concat([var.spf], var.txt_records))
}

resource "aws_route53_record" "mx" {
  count = length(var.mx_records) > 0 ? 1 : 0

  zone_id = var.zone_id
  name    = var.domain
  type    = "MX"
  ttl     = 300
  records = var.mx_records
}

resource "aws_route53_record" "txt" {
  count = length(local.apex_txt) > 0 ? 1 : 0

  zone_id = var.zone_id
  name    = var.domain
  type    = "TXT"
  ttl     = 300
  records = local.apex_txt
}

resource "aws_route53_record" "dkim" {
  for_each = var.dkim_cnames

  zone_id = var.zone_id
  name    = each.key
  type    = "CNAME"
  ttl     = 300
  records = [each.value]
}

resource "aws_route53_record" "dmarc" {
  count = var.dmarc != null ? 1 : 0

  zone_id = var.zone_id
  name    = "_dmarc.${var.domain}"
  type    = "TXT"
  ttl     = 300
  records = [var.dmarc]
}
