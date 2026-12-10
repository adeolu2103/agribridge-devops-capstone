resource "aws_secretsmanager_secret" "app" {
  name        = "agribridge/development/app"
  description = "AgriBridge development application secrets"

  tags = {
    Name = "agribridge-development-app-secrets"
  }
}

resource "aws_secretsmanager_secret_version" "app" {
  secret_id = aws_secretsmanager_secret.app.id

  secret_string_wo = jsonencode({
    PGPASSWORD    = var.pgpassword
    JWT_SECRET    = var.jwt_secret
    SEED_PASSWORD = var.seed_password
  })

  secret_string_wo_version = var.app_secret_version
}
