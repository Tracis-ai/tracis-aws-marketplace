output "request_api_urls" {
  description = "Webhook URLs for each configured chat platform"
  value = {
    for key, receiver in local.request_receivers :
    key => "${aws_api_gateway_stage.this.invoke_url}${receiver.path}"
  }
}

output "invoker_function_role" {
  description = "Execution role of Agent Invoker function"
  value = {
    arn  = module.lambda["invoker"].lambda_role_arn
    name = module.lambda["invoker"].lambda_role_name
  }
}
