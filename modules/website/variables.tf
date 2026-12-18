variable "domain" {
  description = "The apex domain. The site is served on it and on `www.<domain>`, which redirects to the apex."
  type        = string
}

variable "zone_id" {
  description = "The Route 53 hosted zone ID for the domain."
  type        = string
}

variable "price_class" {
  description = "CloudFront price class."
  type        = string
  default     = "PriceClass_200"
}

variable "cache_policy" {
  description = "Name of the AWS managed CloudFront cache policy for the default cache behavior."
  type        = string
  default     = "Managed-CachingOptimized"
}

variable "enable_versioning" {
  description = "Enable versioning on the content bucket."
  type        = bool
  default     = false
}

variable "enable_health_check" {
  description = "Create a Route 53 HTTPS health check on the apex and a CloudWatch alarm for it."
  type        = bool
  default     = false
}

variable "health_check_alarm_sns_topics" {
  description = "SNS topic ARNs (in us-east-1) notified when the health check alarm changes state."
  type        = list(string)
  default     = []
}
