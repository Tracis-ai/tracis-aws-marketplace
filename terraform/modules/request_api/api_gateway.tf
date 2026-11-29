resource "aws_api_gateway_rest_api" "this" {
  name = "${var.prefix}-tracis-ai-webhooks"

  binary_media_types = ["application/json"]

  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

resource "aws_api_gateway_resource" "this" {
  for_each = local.request_receivers

  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_rest_api.this.root_resource_id
  path_part   = trimprefix(each.value.path, "/")
}

resource "aws_api_gateway_method" "this" {
  for_each = local.request_receivers

  rest_api_id   = aws_api_gateway_rest_api.this.id
  resource_id   = aws_api_gateway_resource.this[each.key].id
  http_method   = "POST"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "this" {
  for_each = local.request_receivers

  rest_api_id             = aws_api_gateway_rest_api.this.id
  resource_id             = aws_api_gateway_resource.this[each.key].id
  http_method             = aws_api_gateway_method.this[each.key].http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = module.lambda["${each.key}-auth"].lambda_function_invoke_arn
  timeout_milliseconds    = each.value.api_timeout_milliseconds
}

resource "aws_api_gateway_deployment" "this" {
  rest_api_id = aws_api_gateway_rest_api.this.id

  triggers = {
    redeployment = sha1(jsonencode({
      resources    = aws_api_gateway_resource.this
      methods      = aws_api_gateway_method.this
      integrations = aws_api_gateway_integration.this
      binary_types = aws_api_gateway_rest_api.this.binary_media_types
    }))
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_stage" "this" {
  rest_api_id   = aws_api_gateway_rest_api.this.id
  deployment_id = aws_api_gateway_deployment.this.id
  stage_name    = "v2"
}
