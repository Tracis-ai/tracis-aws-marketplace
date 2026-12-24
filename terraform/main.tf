data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

resource "aws_secretsmanager_secret" "chat_tools" {
  count = local.chat_tools_secret_arn == "" ? 1 : 0

  name_prefix = "${var.prefix}-tracis-chat-tools-credentials"
}

resource "aws_secretsmanager_secret_version" "chat_tools" {
  count = local.chat_tools_secret_arn == "" ? 1 : 0

  secret_id = aws_secretsmanager_secret.chat_tools[0].id
  secret_string = jsonencode({
    SLACK_BOT_TOKEN        = ""
    SLACK_SIGNING_SECRET   = ""
    CHATWORK_WEBHOOK_TOKEN = ""
    CHATWORK_API_TOKEN     = ""
  })

  lifecycle {
    ignore_changes = [
      secret_string,
    ]
  }
}

# Secrets Manager secrets for MySQL credentials if not provided
resource "aws_secretsmanager_secret" "mysql" {
  count = local.mysql_secret_arn == "" ? 1 : 0

  name_prefix = "${var.prefix}-tracis-mysql-credentials"
}

resource "aws_secretsmanager_secret_version" "mysql" {
  count = local.mysql_secret_arn == "" ? 1 : 0

  secret_id = aws_secretsmanager_secret.mysql[0].id
  secret_string = jsonencode({
    username = ""
    password = ""
  })

  lifecycle {
    ignore_changes = [
      secret_string,
    ]
  }
}

data "aws_iam_policy_document" "secret_account_boundary" {
  statement {
    sid    = "DenyExternalPrincipals"
    effect = "Deny"

    actions   = ["secretsmanager:*"]
    resources = ["*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "StringNotEquals"
      variable = "aws:PrincipalAccount"
      values = [
        data.aws_caller_identity.current.account_id,
      ]
    }

    condition {
      test     = "BoolIfExists"
      variable = "aws:PrincipalIsAWSService"
      values   = ["false"]
    }
  }

  statement {
    sid    = "DenyExternalServiceSources"
    effect = "Deny"

    actions   = ["secretsmanager:*"]
    resources = ["*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:PrincipalIsAWSService"
      values   = ["true"]
    }

    condition {
      test     = "Null"
      variable = "aws:SourceAccount"
      values   = ["false"]
    }

    condition {
      test     = "StringNotEquals"
      variable = "aws:SourceAccount"
      values = [
        data.aws_caller_identity.current.account_id,
      ]
    }
  }
}

resource "aws_secretsmanager_secret_policy" "chat_tools" {
  count = length(aws_secretsmanager_secret.chat_tools)

  secret_arn          = aws_secretsmanager_secret.chat_tools[count.index].arn
  policy              = data.aws_iam_policy_document.secret_account_boundary.json
  block_public_policy = true
}

resource "aws_secretsmanager_secret_policy" "mysql" {
  count = length(aws_secretsmanager_secret.mysql)

  secret_arn          = aws_secretsmanager_secret.mysql[count.index].arn
  policy              = data.aws_iam_policy_document.secret_account_boundary.json
  block_public_policy = true
}

# Main agent module
module "agent" {
  source = "./modules/tracis_agentcore"

  prefix              = var.prefix
  container_image_url = local.effective_agent_image_url
  model_config = {
    bedrock_model_id       = var.bedrock_model_id
    max_tokens             = var.max_tokens
    temperature            = 0.1
    enable_guardrail_trace = "enabled"
  }
  pii_output_entity_types = local.pii_output_entity_types
  gateway_tools_config = {
    gateway_url = module.tools.gateway_url
  }
}

module "tools" {
  source = "./modules/tools"

  prefix            = var.prefix
  runtime_role      = module.agent.runtime_role
  lambda_subnet_ids = local.subnet_ids
  mysql_connection = {
    enabled               = local.enable_mysql_connection
    host                  = var.mysql_endpoint
    port                  = var.mysql_port
    db_name               = var.mysql_db_name
    db_security_group_ids = local.mysql_sg_ids
    secret_arn = coalesce(
      local.mysql_secret_arn,
      try(aws_secretsmanager_secret.mysql[0].arn, null),
    )
  }
  container_image_urls = {
    mysql      = local.enable_mysql_connection ? trimspace(var.mysql_tools_image_url) : null
    cloudwatch = trimspace(var.cloudwatch_tools_image_url)
  }
}

module "request_api" {
  source = "./modules/request_api"

  prefix               = var.prefix
  agent_invocation_url = module.agent.agent_api.invocation_url
  agentcore_config = {
    enabled     = true
    runtime_arn = module.agent.agentcore_runtime.arn
  }
  vpc_config = {
    enabled = false
  }
  chat_tools_secret_arn = local.effective_chat_tools_secret_arn
  setup_config = {
    enabled        = var.enable_setup_app
    invocation_url = try(module.setup_app[0].setup_links_api.invocation_url, null)
  }
}

module "setup_app" {
  count = var.enable_setup_app ? 1 : 0

  source = "./modules/setup_app"

  prefix                     = var.prefix
  setup_api_image_url        = local.effective_agent_image_url
  chat_tools_secret_arn      = local.effective_chat_tools_secret_arn
  invoker_function_role_name = module.request_api.invoker_function_role.name
  lambda_subnet_ids          = local.subnet_ids
  mysql_connection = {
    enabled = local.enable_mysql_connection
    host    = var.mysql_endpoint
    port    = var.mysql_port
    db_name = var.mysql_db_name
    secret_arn = coalesce(
      local.mysql_secret_arn,
      try(aws_secretsmanager_secret.mysql[0].arn, null),
    )
  }
  schema_reader_image_urls = {
    mysql      = local.enable_mysql_connection ? trimspace(var.mysql_tools_image_url) : null
    cloudwatch = trimspace(var.cloudwatch_tools_image_url)
  }
  enabled_tools = module.tools.enabled_tools
  tool_sg_ids = {
    for key, function in module.tools.tool_functions : key => function.security_group_id
  }
  knowledge_bases = module.agent.knowledge_bases
}
