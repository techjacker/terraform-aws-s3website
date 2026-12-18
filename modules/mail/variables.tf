variable "zone_id" {
  description = "The Route 53 hosted zone ID."
  type        = string
}

variable "domain" {
  description = "The apex domain."
  type        = string
}

variable "mx_records" {
  description = "MX record values. No MX record is created when empty."
  type        = list(string)
  default     = []
}

variable "spf" {
  description = "Full SPF value for the apex TXT record."
  type        = string
  default     = null
}

variable "txt_records" {
  description = "Extra apex TXT values."
  type        = list(string)
  default     = []
}

variable "dkim_cnames" {
  description = "DKIM CNAME records: record name to target."
  type        = map(string)
  default     = {}
}

variable "dmarc" {
  description = "Value of the `_dmarc` TXT record. Not created when null."
  type        = string
  default     = null
}
