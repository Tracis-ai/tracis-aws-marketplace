variable "prefix" {
  description = "Prefix for resources (1 to 20 lowercase letters, numbers, and hyphens)"
  type        = string

  validation {
    condition = (
      length(var.prefix) >= 1 && length(var.prefix) <= 20 &&
      can(regex("^[a-z0-9]([a-z0-9-]*[a-z0-9])?$", var.prefix))
    )
    error_message = "prefix must be 1 to 20 lowercase letters, numbers, and hyphens, and must not begin or end with a hyphen."
  }
}

variable "subnet_ids" {
  description = "Subnet IDs for Tool Lambda VPC connectivity"
  type        = string
}

variable "enabled_db_types" {
  description = "Database type to connect. Only mysql is currently supported."
  type        = string

  validation {
    condition     = contains(["", "mysql"], trimspace(var.enabled_db_types))
    error_message = "enabled_db_types must be empty or mysql."
  }
}

variable "mysql_endpoint" {
  description = "Endpoint of MySQL database for log analysis"
  type        = string
}

variable "mysql_port" {
  description = "Port of MySQL database for log analysis"
  type        = number
}

variable "mysql_db_name" {
  description = "Database name for log analysis"
  type        = string
}

variable "mysql_security_group_ids" {
  description = "List of security group IDs for RDS instance"
  type        = string
}


variable "mysql_secret_arn" {
  description = "ARN of Secret for MySQL credentials"
  type        = string
}

variable "chat_tools_secret_arn" {
  description = "ARN of Secret for chat tool credentials"
  type        = string
}

variable "bedrock_model_id" {
  description = "Model ID of Bedrock for Agents"
  type        = string
}

variable "max_tokens" {
  description = "Max tokens for Bedrock model"
  type        = number
}

variable "agent_image_url" {
  description = "ECR image URL for TracisAI agent"
  type        = string
}

variable "pii_output_entity_types" {
  description = "Comma-separated PII entity types to anonymize in agent output"
  type        = string
  default     = ""
}

variable "mysql_tools_image_url" {
  description = "ECR image URL for the MySQL Tool Lambda in the deployment Region"
  type        = string
  default     = ""

  validation {
    condition     = trimspace(var.enabled_db_types) != "mysql" || trimspace(var.mysql_tools_image_url) != ""
    error_message = "mysql_tools_image_url is required when MySQL is enabled."
  }
}

variable "cloudwatch_tools_image_url" {
  description = "Internal CloudWatch Tool image URI supplied by the distribution pipeline in the deployment Region"
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.cloudwatch_tools_image_url) != ""
    error_message = "cloudwatch_tools_image_url must contain the standard CloudWatch Tool image URI."
  }
}

variable "enable_setup_app" {
  description = "Whether to deploy the TracisAI Setup application"
  type        = bool
  default     = false
}
