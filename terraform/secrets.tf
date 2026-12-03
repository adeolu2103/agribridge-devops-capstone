resource "aws_secretsmanager_secret" "app" {
  name        = "agribridge/development/app"
  description = "AgriBridge development application secrets"

  tags = {
    Name = "agribridge-development-app-secrets"
  }
}