output "github_actions_role_arn" {
  description = "IAM role ARN assumed by GitHub Actions through OIDC."
  value       = aws_iam_role.github_actions.arn
}

output "agribridge_ec2_instance_id" {
  description = "EC2 instance ID used by the AgriBridge deployment workflow."
  value       = aws_instance.agribridge.id
}

output "deployment_ssm_document_name" {
  description = "SSM document used to deploy AgriBridge."
  value       = aws_ssm_document.deploy.name
}

output "deployment_artifacts_bucket" {
  description = "S3 bucket containing versioned AgriBridge deployment packages."
  value       = "agribridge-tf-state-9a1002e8-eu-west-2"
}

output "agribridge_ec2_public_ip" {
  description = "Public IP address of the AgriBridge server."
  value       = aws_instance.agribridge.public_ip
}
