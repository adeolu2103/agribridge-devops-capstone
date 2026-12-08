
resource "aws_iam_role" "ec2_ssm" {
  name = "agribridge-development-ec2-ssm-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Project     = "AgriBridge"
    Environment = "development"
    ManagedBy   = "Terraform"
  }
}

resource "aws_iam_role_policy_attachment" "ec2_ssm" {
  role       = aws_iam_role.ec2_ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ec2" {
  name = "agribridge-development-ec2-profile"
  role = aws_iam_role.ec2_ssm.name

  tags = {
    Project     = "AgriBridge"
    Environment = "development"
    ManagedBy   = "Terraform"
  }
}

resource "aws_iam_role_policy" "ec2_ecr_read" {
  name = "agribridge-development-ecr-read"
  role = aws_iam_role.ec2_ssm.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AuthenticateWithECR"
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken"
        ]
        Resource = "*"
      },
      {
        Sid    = "PullAgriBridgeImages"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer"
        ]
        Resource = [
          aws_ecr_repository.api.arn,
          aws_ecr_repository.web.arn
        ]
      }
    ]
  })
}
resource "aws_iam_role_policy" "ec2_secrets_read" {
  name = "agribridge-development-secrets-read"
  role = aws_iam_role.ec2_ssm.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadAgriBridgeApplicationSecrets"
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue"
        ]
        Resource = aws_secretsmanager_secret.app.arn
      }
    ]
  })
}
resource "aws_iam_role_policy" "ec2_artifacts_read" {
  name = "agribridge-development-artifacts-read"
  role = aws_iam_role.ec2_ssm.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject"
        ]
        Resource = "arn:aws:s3:::agribridge-tf-state-9a1002e8-eu-west-2/deployment-artifacts/*"
      }
    ]
  })
}

resource "aws_iam_role_policy" "github_artifacts_upload" {
  name = "agribridge-development-artifacts-upload"
  role = aws_iam_role.github_actions.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:AbortMultipartUpload"
        ]
        Resource = "arn:aws:s3:::agribridge-tf-state-9a1002e8-eu-west-2/deployment-artifacts/*"
      }
    ]
  })
}

resource "aws_iam_role_policy" "github_ssm_deploy" {
  name = "agribridge-development-ssm-deploy"
  role = aws_iam_role.github_actions.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "SendDeploymentCommand"
        Effect = "Allow"
        Action = [
          "ssm:SendCommand"
        ]
        Resource = [
          aws_ssm_document.deploy.arn,
          aws_instance.agribridge.arn
        ]
      },
      {
        Sid    = "ReadDeploymentCommandResult"
        Effect = "Allow"
        Action = [
          "ssm:GetCommandInvocation"
        ]
        Resource = "*"
      }
    ]
  })
}
resource "aws_iam_role_policy" "github_ec2_start" {
  name = "agribridge-development-ec2-start"
  role = aws_iam_role.github_actions.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      merge(
        {
          Sid      = "StartAgriBridgeInstance"
          Effect   = "Allow"
          Action   = "ec2:StartInstances"
          Resource = aws_instance.agribridge.arn
        },
        var.assessment_end_utc == null ? {} : {
          Condition = {
            DateLessThan = {
              "aws:CurrentTime" = var.assessment_end_utc
            }
          }
        }
      ),
      {
        Sid      = "DescribeEC2Instances"
        Effect   = "Allow"
        Action   = "ec2:DescribeInstances"
        Resource = "*"
      },
      {
        Sid      = "CheckSSMManagedInstance"
        Effect   = "Allow"
        Action   = "ssm:DescribeInstanceInformation"
        Resource = "*"
      }
    ]
  })
}
