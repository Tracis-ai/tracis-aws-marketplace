resource "aws_wafv2_web_acl" "this" {
  name  = "${var.prefix}-request-api"
  scope = "REGIONAL"

  default_action {
    block {}
  }

  association_config {
    request_body {
      api_gateway {
        default_size_inspection_limit = local.waf.body_size_limits.inspection_limit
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
        limit                 = 100
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "ip-rate-limit"
      sampled_requests_enabled   = false
    }
  }

  rule {
    name     = "body-size"
    priority = 1

    action {
      block {}
    }

    statement {
      size_constraint_statement {
        comparison_operator = "GT"
        size                = local.waf.body_size_limits.block_threshold_bytes

        field_to_match {
          body {
            oversize_handling = "MATCH"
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
      metric_name                = "body-size"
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
    for_each = local.request_receivers

    content {
      name     = "allow-${rule.key}"
      priority = 100 + index(keys(local.request_receivers), rule.key)

      action {
        allow {}
      }

      statement {
        and_statement {
          statement {
            regex_match_statement {
              regex_string = "^/(${aws_api_gateway_stage.this.stage_name}/)?${trimprefix(rule.value.path, "/")}$"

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
              search_string         = "POST"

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
              regex_string = "^application/json([ \\t]*;[^\\r\\n]*)?$"

              field_to_match {
                single_header {
                  name = "content-type"
                }
              }

              text_transformation {
                priority = 0
                type     = "LOWERCASE"
              }
            }
          }

          statement {
            size_constraint_statement {
              comparison_operator = "GT"
              size                = 0

              field_to_match {
                body {
                  oversize_handling = "NO_MATCH"
                }
              }

              text_transformation {
                priority = 0
                type     = "NONE"
              }
            }
          }

          dynamic "statement" {
            for_each = rule.value.required_headers

            content {
              size_constraint_statement {
                comparison_operator = "GT"
                size                = 0

                field_to_match {
                  single_header {
                    name = statement.value
                  }
                }

                text_transformation {
                  priority = 0
                  type     = "NONE"
                }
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
    metric_name                = "${var.prefix}-request-api"
    sampled_requests_enabled   = false
  }
}

resource "aws_wafv2_web_acl_association" "this" {
  resource_arn = aws_api_gateway_stage.this.arn
  web_acl_arn  = aws_wafv2_web_acl.this.arn
}

resource "aws_cloudwatch_log_group" "this" {
  name              = "aws-waf-logs-${var.prefix}-request-api"
  retention_in_days = 30
}

resource "aws_wafv2_web_acl_logging_configuration" "this" {
  resource_arn = aws_wafv2_web_acl.this.arn

  log_destination_configs = [
    aws_cloudwatch_log_group.this.arn,
  ]
}
