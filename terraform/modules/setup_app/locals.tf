locals {
  api = {
    stage_name    = "setup"
    base_path     = "/api"
    origin_header = "x-tracis-ai-setup-origin"
  }

  root_resources = {
    "api" = {
      parent_resource_key = null
      path_part           = trimprefix(local.api.base_path, "/")
      methods             = []
    }
  }

  child_resources = {
    "proxy" = {
      parent_resource_key = "api"
      path_part           = "{proxy+}"
      methods = [
        {
          http_method   = "GET"
          authorization = "NONE"
        },
        {
          http_method   = "POST"
          authorization = "NONE"
        },
      ]
    }
    "setup-links" = {
      parent_resource_key = "api"
      path_part           = "setup-links"
      methods = [
        {
          http_method   = "POST"
          authorization = "AWS_IAM"
        },
      ]
    }
  }

  all_resources = merge(
    local.root_resources,
    local.child_resources,
  )

  api_resource_ids = merge(
    { for key, resource in aws_api_gateway_resource.root : key => resource.id },
    { for key, resource in aws_api_gateway_resource.child : key => resource.id },
  )

  method_definitions = merge(
    [
      for resource_key, resource in local.all_resources :
      {
        for method in resource.methods :
        "${resource_key}-${lower(method.http_method)}" => {
          resource_key  = resource_key
          http_method   = method.http_method
          authorization = method.authorization
          integration = {
            type                 = "AWS_PROXY"
            http_method          = "POST"
            integration_uri      = module.setup_api_function.lambda_function_invoke_arn
            timeout_milliseconds = 29000
          }
        }
      }
    ]...
  )

  oidc_chat_tools = [
    "slack",
  ]

  oidc_redirect_paths = {
    for chat_tool in local.oidc_chat_tools :
    chat_tool => "${local.root_resources["api"].path_part}/oidc/${chat_tool}/callback"
  }

  waf = {
    managed_rules = {
      AWSManagedRulesAmazonIpReputationList = {
        priority    = 10
        count_rules = []
        base_path   = null
      }
      AWSManagedRulesCommonRuleSet = {
        priority    = 20
        count_rules = ["SizeRestrictions_BODY"]
        base_path   = local.api.base_path
      }
    }

    allowed_routes = {
      "web" = {
        methods = [
          "GET",
          "HEAD",
        ]
        paths = [
          "/",
          "/setup",
          "/index.html",
          "/assets/*",
        ]
      }
      "api-get" = {
        methods = ["GET"]
        paths = [
          "${local.api.base_path}/setup",
          "${local.api.base_path}/session",
          "${local.api.base_path}/resources/cloudwatch/log-groups",
          "${local.api.base_path}/resources/mysql/tables",
          "${local.api.base_path}/resources/mysql/tables/schema",
          "${local.api.base_path}/context/drafts/{id}",
          "${local.api.base_path}/context/registrations/{id}",
        ]
      }
      "api-post" = {
        methods = ["POST"]
        paths = [
          "${local.api.base_path}/session/activity",
          "${local.api.base_path}/context/generations",
          "${local.api.base_path}/context/drafts",
          "${local.api.base_path}/context/drafts/{id}",
          "${local.api.base_path}/context/registrations",
        ]
      }
      "oidc-callback" = {
        methods = [
          "GET",
          "POST",
        ]
        paths = [
          for path in values(local.oidc_redirect_paths) : "/${path}"
        ]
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
      local.api.origin_header,
    ]
  }
}
