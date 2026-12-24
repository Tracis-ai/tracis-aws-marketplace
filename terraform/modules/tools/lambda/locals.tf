locals {
  cloudwatch_region_condition = [
    {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [data.aws_region.current.region]
    },
  ]

  cloudwatch_policy_statements = {
    "DescribeLogGroups" = {
      actions   = ["logs:DescribeLogGroups"]
      resources = ["*"]
      condition = local.cloudwatch_region_condition
    }
    "AnalyzeLogPatterns" = {
      actions = [
        "logs:StartQuery",
        "logs:GetQueryResults",
      ]
      resources = [
        "arn:aws:logs:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:log-group:*",
      ]
    }
    "ListLogAnomalyDetectors" = {
      actions   = ["logs:ListLogAnomalyDetectors"]
      resources = ["*"]
      condition = local.cloudwatch_region_condition
    }
    "StopLogQuery" = {
      actions   = ["logs:StopQuery"]
      resources = ["*"]
      condition = local.cloudwatch_region_condition
    }
    "ReadLogAnomalies" = {
      actions = ["logs:ListAnomalies"]
      resources = [
        "arn:aws:logs:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:anomaly-detector:*",
      ]
      condition = local.cloudwatch_region_condition
    }
  }

  functions = merge(
    var.mysql_connection.enabled ? {
      mysql = {
        image_url   = var.container_image_urls.mysql
        handler     = var.handler
        memory_size = 256
        timeout     = 60
        environment_variables = {
          MYSQL_HOSTNAME   = var.mysql_connection.host
          MYSQL_PORT       = tostring(var.mysql_connection.port)
          MYSQL_DATABASE   = var.mysql_connection.db_name
          MYSQL_SECRET_ARN = var.mysql_connection.secret_arn
        }
        policy_statements = {
          "GetMysqlSecret" = {
            actions = [
              "secretsmanager:GetSecretValue",
            ]
            resources = [
              var.mysql_connection.secret_arn,
            ]
          }
        }
        vpc_config = {
          enabled    = true
          tool_sg_id = try(var.tool_sg_ids["mysql"], null)
        }
      }
    } : {},
    {
      cloudwatch = {
        image_url   = var.container_image_urls.cloudwatch
        handler     = var.handler
        memory_size = 256
        timeout     = 60
        environment_variables = {
          CLOUDWATCH_TOOL_ACCOUNT_ID = data.aws_caller_identity.current.account_id
        }
        policy_statements = {
          for key, statement in local.cloudwatch_policy_statements : key => statement
          if var.handler == null || key == "DescribeLogGroups"
        }
        vpc_config = {
          enabled    = false
          tool_sg_id = null
        }
      }
    },
  )

  enabled_functions = {
    for key, function in local.functions : key => function
    if contains(var.enabled_tools, key)
  }
}
