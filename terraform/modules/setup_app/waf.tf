resource "terraform_data" "origin_token" {
  input = sensitive(uuid())

  lifecycle {
    ignore_changes = [input]
  }
}

resource "aws_wafv2_web_acl" "cloudfront" {
  region = "us-east-1"

  name  = "${var.prefix}-tracis-ai-setup-edge"
  scope = "CLOUDFRONT"

  default_action {
    block {}
  }

  association_config {
    request_body {
      cloudfront {
        default_size_inspection_limit = "KB_64"
      }
    }
  }

  data_protection_config {
    dynamic "data_protection" {
      for_each = local.waf.protected_field_types

      content {
        action = "SUBSTITUTION"

        field {
          field_type = data_protection.value
        }
      }
    }

    data_protection {
      action = "SUBSTITUTION"

      field {
        field_type = "SINGLE_HEADER"
        field_keys = local.waf.sensitive_headers
      }
    }
  }

  rule {
    name     = "ip-rate-limit"
    priority = 0

    action {
      block {}
    }

    statement {
      rate_based_statement {
        evaluation_window_sec = 60
        limit                 = 1000
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "ip-rate-limit"
      sampled_requests_enabled   = false
    }
  }

  dynamic "rule" {
    for_each = local.waf.managed_rules

    content {
      name     = rule.key
      priority = rule.value.priority

      override_action {
        none {}
      }

      statement {
        managed_rule_group_statement {
          name        = rule.key
          vendor_name = "AWS"

          dynamic "rule_action_override" {
            for_each = rule.value.count_rules

            content {
              name = rule_action_override.value

              action_to_use {
                count {}
              }
            }
          }

          dynamic "scope_down_statement" {
            for_each = rule.value.base_path != null ? [rule.value.base_path] : []

            content {
              regex_match_statement {
                regex_string = "^${scope_down_statement.value}(?:/|$)"

                field_to_match {
                  uri_path {}
                }

                text_transformation {
                  priority = 0
                  type     = "URL_DECODE"
                }

                text_transformation {
                  priority = 1
                  type     = "NORMALIZE_PATH"
                }
              }
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = rule.key
        sampled_requests_enabled   = false
      }
    }
  }

  dynamic "rule" {
    for_each = local.waf.allowed_routes

    content {
      name     = "allow-${rule.key}"
      priority = 100 + index(keys(local.waf.allowed_routes), rule.key)

      action {
        allow {}
      }

      statement {
        and_statement {
          statement {
            regex_match_statement {
              regex_string = "^(?:${join("|", rule.value.methods)})$"

              field_to_match {
                method {}
              }

              text_transformation {
                priority = 0
                type     = "NONE"
              }
            }
          }

          statement {
            regex_match_statement {
              regex_string = "^(?:${join(
                "|",
                [
                  for path in rule.value.paths :
                  replace(
                    replace(
                      replace(path, ".", "\\."),
                      "*", ".*"
                    ),
                    "{id}", "[^/]+"
                  )
                ],
              )})$"

              field_to_match {
                uri_path {}
              }

              text_transformation {
                priority = 0
                type     = "URL_DECODE"
              }

              text_transformation {
                priority = 1
                type     = "NORMALIZE_PATH"
              }
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = "allow-${rule.key}"
        sampled_requests_enabled   = false
      }
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "${var.prefix}-tracis-ai-setup-edge"
    sampled_requests_enabled   = false
  }
}

resource "aws_wafv2_web_acl" "api" {
  name  = "${var.prefix}-tracis-ai-setup-api"
  scope = "REGIONAL"

  default_action {
    block {}
  }

  data_protection_config {
    dynamic "data_protection" {
      for_each = local.waf.protected_field_types

      content {
        action = "SUBSTITUTION"

        field {
          field_type = data_protection.value
        }
      }
    }

    data_protection {
      action = "SUBSTITUTION"

      field {
        field_type = "SINGLE_HEADER"
        field_keys = local.waf.sensitive_headers
      }
    }
  }

  rule {
    name     = "cloudfront-origin"
    priority = 0

    action {
      allow {}
    }

    statement {
      byte_match_statement {
        positional_constraint = "EXACTLY"
        search_string         = sensitive(terraform_data.origin_token.output)

        field_to_match {
          single_header {
            name = local.api.origin_header
          }
        }

        text_transformation {
          priority = 0
          type     = "NONE"
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "cloudfront-origin"
      sampled_requests_enabled   = false
    }
  }

  rule {
    name     = "setup-links-iam"
    priority = 1

    action {
      allow {}
    }

    statement {
      and_statement {
        statement {
          regex_match_statement {
            regex_string = "^/(?:${aws_api_gateway_stage.this.stage_name}/)?${trimprefix(aws_api_gateway_resource.child["setup-links"].path, "/")}$"

            field_to_match {
              uri_path {}
            }

            text_transformation {
              priority = 0
              type     = "NONE"
            }
          }
        }

        statement {
          byte_match_statement {
            positional_constraint = "EXACTLY"
            search_string         = one(local.child_resources["setup-links"].methods).http_method

            field_to_match {
              method {}
            }

            text_transformation {
              priority = 0
              type     = "NONE"
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "setup-links-iam"
      sampled_requests_enabled   = false
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "${var.prefix}-tracis-ai-setup-api"
    sampled_requests_enabled   = false
  }
}

resource "aws_wafv2_web_acl_association" "this" {
  resource_arn = aws_api_gateway_stage.this.arn
  web_acl_arn  = aws_wafv2_web_acl.api.arn

  depends_on = [module.web_distribution]
}

resource "aws_cloudwatch_log_group" "waf" {
  for_each = {
    edge = "us-east-1"
    api  = data.aws_region.current.region
  }

  region = each.value

  name              = "aws-waf-logs-${var.prefix}-tracis-ai-setup-${each.key}"
  retention_in_days = 30
}

resource "aws_wafv2_web_acl_logging_configuration" "this" {
  for_each = {
    edge = aws_wafv2_web_acl.cloudfront.arn
    api  = aws_wafv2_web_acl.api.arn
  }

  region = aws_cloudwatch_log_group.waf[each.key].region

  resource_arn            = each.value
  log_destination_configs = [aws_cloudwatch_log_group.waf[each.key].arn]
}
