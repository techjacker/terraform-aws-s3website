# Plan-only tests with mocked AWS providers: no credentials needed.
#
# Assertions can only reach resources of the module under test and the outputs
# of its child modules. Attributes that live inside the registry modules (the
# distribution's aliases and TLS policy, the bucket's public access block) are
# not reachable, so they are not asserted here. modules/website can't be the
# module under test either: it declares configuration_aliases, so it can't be
# validated as a root module.

mock_provider "aws" {}

mock_provider "aws" {
  alias = "us_east_1"
}

variables {
  domain     = "example.com"
  mx_records = ["10 aspmx1.migadu.com", "20 aspmx2.migadu.com"]
  spf        = "v=spf1 include:spf.migadu.com -all"
  dkim_cnames = {
    "key1._domainkey" = "key1.example.com._domainkey.migadu.com."
  }
  dmarc = "v=DMARC1; p=quarantine;"
}

run "website_disabled_plans_only_zone_and_mail" {
  command = plan

  variables {
    enable_website = false
  }

  assert {
    condition     = length(module.website) == 0
    error_message = "No website resources should be planned when enable_website is false."
  }

  assert {
    condition     = length(module.mail) == 1
    error_message = "The mail module should be planned when enable_mail is true."
  }

  assert {
    condition     = output.bucket_name == null && output.distribution_id == null
    error_message = "Website outputs should be null when the website is disabled."
  }
}

run "website_enabled" {
  command = plan

  variables {
    enable_website = true
  }

  assert {
    condition     = length(module.website) == 1
    error_message = "Exactly one website module instance should be planned."
  }

  assert {
    condition     = module.website[0].dns_names == toset(["example.com", "www.example.com"])
    error_message = "The apex and www should both have alias records to the distribution."
  }
}

run "mail_records" {
  command = plan

  module {
    source = "./modules/mail"
  }

  variables {
    zone_id     = "Z0000000000000"
    txt_records = ["google-site-verification=abc123"]
  }

  assert {
    condition     = aws_route53_record.mx[0].records == toset(["10 aspmx1.migadu.com", "20 aspmx2.migadu.com"])
    error_message = "The MX record should hold the given values."
  }

  assert {
    condition     = aws_route53_record.txt[0].records == toset(["v=spf1 include:spf.migadu.com -all", "google-site-verification=abc123"])
    error_message = "The apex TXT record should hold the SPF value and the extra TXT values."
  }

  assert {
    condition     = keys(aws_route53_record.dkim) == ["key1._domainkey"]
    error_message = "DKIM records should be keyed by record name."
  }

  assert {
    condition     = aws_route53_record.dmarc[0].name == "_dmarc.example.com"
    error_message = "The DMARC record should be at _dmarc.<domain>."
  }
}

run "no_apex_txt_without_spf_or_txt_records" {
  command = plan

  module {
    source = "./modules/mail"
  }

  variables {
    zone_id     = "Z0000000000000"
    spf         = null
    txt_records = []
    mx_records  = []
    dmarc       = null
  }

  assert {
    condition     = length(aws_route53_record.txt) == 0
    error_message = "No apex TXT record should be planned when spf and txt_records are empty."
  }

  assert {
    condition     = length(aws_route53_record.mx) == 0 && length(aws_route53_record.dmarc) == 0
    error_message = "No MX or DMARC record should be planned when they are not set."
  }
}

run "rejects_www_domain" {
  command = plan

  variables {
    domain = "www.example.com"
  }

  expect_failures = [var.domain]
}

run "rejects_trailing_dot" {
  command = plan

  variables {
    domain = "example.com."
  }

  expect_failures = [var.domain]
}

run "rejects_unknown_price_class" {
  command = plan

  variables {
    price_class = "PriceClass_50"
  }

  expect_failures = [var.price_class]
}
