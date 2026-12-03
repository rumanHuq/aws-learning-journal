locals {
  ednpoint = var.is_local == true ? "--endpoint-url ${local.endpoint}" : ""
}

output "executor_role_arn" {
  description = "ARN to pass to sts:AssumeRole"
  value       = aws_iam_role.executor.arn
}

output "executor_role_name" {
  value = aws_iam_role.executor.name
}

output "assume_role_command" {
  description = "Copy/paste to get temporary credentials"
  value = join(" ", compact([
    "aws sts assume-role",
    "--role-arn ${aws_iam_role.executor.arn}",
    "--role-session-name executor-session",
    local.endpoint,
  ]))
}

output "endpoint" {
  description = "Emulator endpoint, empty for real AWS"
  value       = local.endpoint
}
