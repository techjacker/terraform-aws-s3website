################################################################################
# General
################################################################################

variable "domain" {
  description = "The apex domain to manage, e.g. `example.com`. Must not start with `www.` or end with a dot."
  type        = string

  validation {
    condition     = !startswith(lower(var.domain), "www.")
    error_message = "The domain must be the apex domain, without a \"www.\" prefix."
  }

  validation {
    condition     = !endswith(var.domain, ".")
    error_message = "The domain must not end with a trailing dot."
  }
}

variable "region" {
  description = "AWS region for regional resources (the S3 bucket)."
  type        = string
  default     = "eu-west-2"
}

variable "tags" {
  description = "Tags applied to every resource through the provider's default_tags."
  type        = map(string)
  default = {
    managed_by = "terraform"
  }
}

################################################################################
# Website
################################################################################

variable "enable_website" {
  description = "Create the website (S3, CloudFront, ACM). Enable only after the hosted zone's name servers are delegated at the registrar, otherwise the certificate cannot validate."
  type        = bool
  default     = false
}

variable "price_class" {
  description = "CloudFront price class: `PriceClass_100`, `PriceClass_200` or `PriceClass_All`."
  type        = string
  default     = "PriceClass_200"

  validation {
    condition     = contains(["PriceClass_100", "PriceClass_200", "PriceClass_All"], var.price_class)
    error_message = "The price_class must be one of PriceClass_100, PriceClass_200 or PriceClass_All."
  }
}

variable "cache_policy" {
  description = "Name of the AWS managed CloudFront cache policy for the default cache behavior."
  type        = string
  default     = "Managed-CachingOptimized"
}

variable "enable_versioning" {
  description = "Enable versioning on the website content bucket."
  type        = bool
  default     = false
}

variable "enable_health_check" {
  description = "Create a Route 53 HTTPS health check on the apex and a CloudWatch alarm for it. Health checks are billed monthly."
  type        = bool
  default     = false
}

variable "health_check_alarm_sns_topics" {
  description = "SNS topic ARNs (in us-east-1) notified when the health check alarm changes state."
  type        = list(string)
  default     = []
}

################################################################################
# Mail
################################################################################

variable "enable_mail" {
  description = "Create the mail DNS records (MX, SPF/TXT, DKIM, DMARC)."
  type        = bool
  default     = true
}

variable "mx_records" {
  description = "MX record values, e.g. `[\"10 aspmx1.migadu.com\", \"20 aspmx2.migadu.com\"]`. No MX record is created when empty."
  type        = list(string)
  default     = []
}

variable "spf" {
  description = "Full SPF value for the apex TXT record, e.g. `v=spf1 include:spf.migadu.com -all`."
  type        = string
  default     = null
}

variable "txt_records" {
  description = "Extra apex TXT values, such as mail provider or `google-site-verification=...` tokens."
  type        = list(string)
  default     = []
}

variable "dkim_cnames" {
  description = "DKIM CNAME records: record name (relative to the zone) to target."
  type        = map(string)
  default     = {}
}

variable "dmarc" {
  description = "Value of the `_dmarc` TXT record, e.g. `v=DMARC1; p=quarantine;`. Not created when null."
  type        = string
  default     = null
}
