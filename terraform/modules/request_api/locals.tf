locals {
  request_receivers = {
    "slack" = {
      path = "/slack"
      required_headers = [
        "x-slack-signature",
        "x-slack-request-timestamp",
      ]
      api_timeout_milliseconds = 3000
      function_timeout_seconds = {
        auth    = 3
        enqueue = 10
      }
    },
    "chatwork" = {
      path = "/chatwork"
      required_headers = [
        "x-chatworkwebhooksignature",
      ]
      api_timeout_milliseconds = 3000
      function_timeout_seconds = {
        auth    = 10
        enqueue = 10
      }
    }
  }

  receiver_functions = merge(
    [
      for key, receiver in local.request_receivers : {
        for function_type in ["auth", "enqueue"] :
        "${key}-${function_type}" => {
          platform   = key
          type       = function_type
          source_dir = "${path.module}/src/lambda/${key}/${function_type}/"
          name       = "${var.prefix}-tracis-ai-${key}-${function_type}-function"
          secret_arn = var.chat_tools_secret_arn
          timeout    = receiver.function_timeout_seconds[function_type]
        }
      }
    ]...
  )

  invoker_function = {
    "invoker" = {
      platform   = "invoker"
      type       = "invoker"
      source_dir = "${path.module}/src/lambda/invoker/"
      name       = "${var.prefix}-tracis-ai-agent-invoker-function"
      secret_arn = null
      timeout    = 360
    }
  }

  dispatcher_function = {
    "dispatcher" = {
      platform   = "dispatcher"
      type       = "dispatcher"
      source_dir = "${path.module}/src/lambda/dispatcher/"
      name       = "${var.prefix}-tracis-ai-response-dispatcher-function"
      secret_arn = var.chat_tools_secret_arn
      timeout    = 60
    }
  }

  lambda_functions = merge(
    local.receiver_functions,
    local.invoker_function,
    local.dispatcher_function,
  )

  waf = {
    body_size_limits = {
      inspection_limit      = "KB_64"
      block_threshold_bytes = 65536
    }

    managed_rules = {
      AWSManagedRulesAmazonIpReputationList = {
        priority    = 10
        count_rules = []
      }
      AWSManagedRulesCommonRuleSet = {
        priority    = 20
        count_rules = ["SizeRestrictions_BODY"]
      }
    }

    protected_field_types = [
      "BODY",
      "QUERY_STRING",
    ]

    sensitive_headers = [
      "authorization",
      "cookie",
      "x-amz-security-token",
      "x-slack-signature",
      "x-chatworkwebhooksignature",
    ]
  }
}
