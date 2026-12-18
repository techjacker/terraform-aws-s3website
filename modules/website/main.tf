locals {
  www_domain = "www.${var.domain}"
  aliases    = [var.domain, local.www_domain]

  # OAC and CloudFront Function names must be unique per account, so derive
  # them from the domain. Function names allow only [A-Za-z0-9_-], max 64.
  name_prefix = substr(replace(var.domain, ".", "-"), 0, 40)

  alias_records = {
    for pair in setproduct(local.aliases, ["A", "AAAA"]) :
    "${pair[0]} ${pair[1]}" => { name = pair[0], type = pair[1] }
  }
}

################################################################################
# S3: private content bucket, read by CloudFront through Origin Access Control
################################################################################

module "bucket" {
  source  = "terraform-aws-modules/s3-bucket/aws"
  version = "5.18.0"

  bucket = "${var.domain}-site"

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true

  control_object_ownership = true
  object_ownership         = "BucketOwnerEnforced"

  server_side_encryption_configuration = {
    rule = {
      apply_server_side_encryption_by_default = {
        sse_algorithm = "AES256"
      }
    }
  }

  versioning = var.enable_versioning ? { enabled = true } : {}
}

# Kept outside the bucket module: the policy needs the distribution ARN, and the
# distribution needs the bucket, so passing it through the module would cycle.
data "aws_iam_policy_document" "bucket" {
  statement {
    sid       = "AllowCloudFrontRead"
    actions   = ["s3:GetObject"]
    resources = ["${module.bucket.s3_bucket_arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [module.cdn.cloudfront_distribution_arn]
    }
  }

  # Lets S3 return 404 rather than 403 for missing objects.
  statement {
    sid       = "AllowCloudFrontList"
    actions   = ["s3:ListBucket"]
    resources = [module.bucket.s3_bucket_arn]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [module.cdn.cloudfront_distribution_arn]
    }
  }
}

resource "aws_s3_bucket_policy" "bucket" {
  bucket = module.bucket.s3_bucket_id
  policy = data.aws_iam_policy_document.bucket.json
}

################################################################################
# ACM certificate (us-east-1, required by CloudFront)
################################################################################

module "certificate" {
  source  = "terraform-aws-modules/acm/aws"
  version = "6.3.1"

  providers = {
    aws = aws.us_east_1
  }

  domain_name               = var.domain
  subject_alternative_names = [local.www_domain]
  validation_method         = "DNS"
  zone_id                   = var.zone_id
  wait_for_validation       = true
}

################################################################################
# CloudFront
################################################################################

data "aws_cloudfront_cache_policy" "this" {
  name = var.cache_policy
}

data "aws_cloudfront_response_headers_policy" "security_headers" {
  name = "Managed-SecurityHeadersPolicy"
}

module "cdn" {
  source  = "terraform-aws-modules/cloudfront/aws"
  version = "6.8.0"

  aliases             = local.aliases
  comment             = "Static website for ${var.domain}"
  enabled             = true
  is_ipv6_enabled     = true
  http_version        = "http2and3"
  default_root_object = "index.html"
  price_class         = var.price_class
  retain_on_delete    = false

  origin_access_control = {
    s3 = {
      name             = "${local.name_prefix}-s3"
      description      = "CloudFront access to the ${var.domain} content bucket"
      origin_type      = "s3"
      signing_behavior = "always"
      signing_protocol = "sigv4"
    }
  }

  origin = {
    s3 = {
      domain_name               = module.bucket.s3_bucket_bucket_regional_domain_name
      origin_access_control_key = "s3"
    }
  }

  cloudfront_functions = {
    viewer_request = {
      name    = "${local.name_prefix}-viewer-request"
      runtime = "cloudfront-js-2.0"
      comment = "Redirect www to apex; add index.html to directory URIs"
      publish = true
      code    = templatefile("${path.module}/functions/viewer_request.js", { domain = var.domain })
    }
  }

  default_cache_behavior = {
    target_origin_id           = "s3"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD", "OPTIONS"]
    cached_methods             = ["GET", "HEAD", "OPTIONS"]
    compress                   = true
    cache_policy_id            = data.aws_cloudfront_cache_policy.this.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security_headers.id

    function_association = {
      viewer-request = {
        function_key = "viewer_request"
      }
    }
  }

  viewer_certificate = {
    # The validated ARN output, so the distribution waits for validation.
    acm_certificate_arn      = module.certificate.acm_certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  custom_error_response = [
    {
      error_code            = 403
      response_code         = 404
      response_page_path    = "/404.html"
      error_caching_min_ttl = 10
    },
    {
      error_code            = 404
      response_code         = 404
      response_page_path    = "/404.html"
      error_caching_min_ttl = 10
    },
  ]
}

################################################################################
# Route 53
################################################################################

resource "aws_route53_record" "alias" {
  for_each = local.alias_records

  zone_id = var.zone_id
  name    = each.value.name
  type    = each.value.type

  alias {
    name                   = module.cdn.cloudfront_distribution_domain_name
    zone_id                = module.cdn.cloudfront_distribution_hosted_zone_id
    evaluate_target_health = false
  }
}

################################################################################
# Health check
################################################################################

resource "aws_route53_health_check" "this" {
  count = var.enable_health_check ? 1 : 0

  type              = "HTTPS"
  port              = 443
  fqdn              = var.domain
  resource_path     = "/"
  enable_sni        = true
  failure_threshold = 3
  request_interval  = 30

  tags = {
    Name = var.domain
  }

  depends_on = [aws_route53_record.alias]
}

# Route 53 health check metrics are only published in us-east-1.
resource "aws_cloudwatch_metric_alarm" "health_check" {
  provider = aws.us_east_1
  count    = var.enable_health_check ? 1 : 0

  alarm_name          = "${var.domain}-health-check"
  alarm_description   = "Route 53 health check for https://${var.domain}/"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 1
  metric_name         = "HealthCheckStatus"
  namespace           = "AWS/Route53"
  period              = 60
  statistic           = "Minimum"
  threshold           = 1
  treat_missing_data  = "breaching"
  ok_actions          = var.health_check_alarm_sns_topics
  alarm_actions       = var.health_check_alarm_sns_topics

  dimensions = {
    HealthCheckId = aws_route53_health_check.this[0].id
  }
}
