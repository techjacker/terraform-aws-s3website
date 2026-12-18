module "dns_zone" {
  source = "./modules/dns_zone"

  domain = var.domain
}

module "website" {
  source = "./modules/website"
  count  = var.enable_website ? 1 : 0

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  domain                        = var.domain
  zone_id                       = module.dns_zone.zone_id
  price_class                   = var.price_class
  cache_policy                  = var.cache_policy
  enable_versioning             = var.enable_versioning
  enable_health_check           = var.enable_health_check
  health_check_alarm_sns_topics = var.health_check_alarm_sns_topics
}

module "mail" {
  source = "./modules/mail"
  count  = var.enable_mail ? 1 : 0

  zone_id     = module.dns_zone.zone_id
  domain      = var.domain
  mx_records  = var.mx_records
  spf         = var.spf
  txt_records = var.txt_records
  dkim_cnames = var.dkim_cnames
  dmarc       = var.dmarc
}
