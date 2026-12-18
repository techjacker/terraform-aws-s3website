# State moves from the pre-modernization layout, so existing sites keep their
# hosted zone (and therefore their name servers) and mail records.
#
# Website resources are not moved: they are replaced by design. See the
# migration notes in README.md.

moved {
  from = module.dnszone.aws_route53_zone.main
  to   = module.dns_zone.aws_route53_zone.main
}

moved {
  from = module.mx.aws_route53_record.mx
  to   = module.mail[0].aws_route53_record.mx[0]
}

moved {
  from = module.mx.aws_route53_record.mx_txt
  to   = module.mail[0].aws_route53_record.txt[0]
}

moved {
  from = module.mx.aws_route53_record.mx_dmarc
  to   = module.mail[0].aws_route53_record.dmarc[0]
}

# The old DKIM records were hard-coded for Migadu and indexed by count
# (key1..key3). They are now keyed by record name from var.dkim_cnames.
# A site that sets dkim_cnames with these keys keeps its records in place.
moved {
  from = module.mx.aws_route53_record.mx_dkim_arc[0]
  to   = module.mail[0].aws_route53_record.dkim["key1._domainkey"]
}

moved {
  from = module.mx.aws_route53_record.mx_dkim_arc[1]
  to   = module.mail[0].aws_route53_record.dkim["key2._domainkey"]
}

moved {
  from = module.mx.aws_route53_record.mx_dkim_arc[2]
  to   = module.mail[0].aws_route53_record.dkim["key3._domainkey"]
}
