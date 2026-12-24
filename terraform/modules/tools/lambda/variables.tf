variable "prefix" {
  description = "Prefix for resource names"
  type        = string
}

variable "enabled_tools" {
  description = "Tool or schema reader functions selected by the calling module"
  type        = list(string)
  nullable    = false
}

variable "container_image_urls" {
  description = "Container image URLs keyed by tool name"
  type = object({
    mysql      = optional(string)
    cloudwatch = string
  })
  nullable = false

  validation {
    condition     = try(trimspace(var.container_image_urls.cloudwatch) != "", false)
    error_message = "container_image_urls.cloudwatch must be a non-null, non-empty image URL."
  }

  validation {
    condition = alltrue([
      for tool in var.enabled_tools : try(trimspace(var.container_image_urls[tool]) != "", false)
    ])
    error_message = "Every enabled tool or schema reader must have a non-empty image URL."
  }
}

variable "handler" {
  description = "Handler name for container command override"
  type        = string
  default     = null
}

variable "subnet_ids" {
  description = "List of subnet IDs for VPC configuration"
  type        = list(string)
}

variable "tool_sg_ids" {
  description = "Security group IDs keyed by VPC associated tool name"
  type        = map(string)
}

variable "mysql_connection" {
  description = "Connection configuration for MySQL tool function"
  type = object({
    enabled    = bool
    host       = optional(string)
    port       = optional(number, 3306)
    db_name    = optional(string)
    secret_arn = optional(string)
  })
}

variable "function_name_suffix" {
  description = "Suffix for Lambda function names and their execution role names"
  type        = string
  default     = "tool-function"
  nullable    = false
}
