# Allow EventBridge Scheduler to stop AgriBridge after the assessment period.
# These resources are created only when an assessment deadline is supplied.

resource "aws_iam_role" "assessment_shutdown" {
  count = var.assessment_end_utc == null ? 0 : 1

  name = "agribridge-assessment-shutdown-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "scheduler.amazonaws.com"
        }
        Action = "sts:AssumeRole"

        Condition = {
          StringEquals = {
            "aws:SourceAccount" = "358529446700"
            "aws:SourceArn"     = "arn:aws:scheduler:eu-west-2:358529446700:schedule-group/default"
          }
        }
      }
    ]
  })
}

# Restrict the scheduler to stopping the AgriBridge EC2 instance only.
resource "aws_iam_role_policy" "assessment_shutdown" {
  count = var.assessment_end_utc == null ? 0 : 1

  name = "agribridge-assessment-stop-instance"
  role = aws_iam_role.assessment_shutdown[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "ec2:StopInstances"
        Resource = aws_instance.agribridge.arn
      }
    ]
  })
}

# One-time shutdown at the end of the seven-day assessment period.
resource "aws_scheduler_schedule" "assessment_shutdown" {
  count = var.assessment_end_utc == null ? 0 : 1

  name        = "agribridge-assessment-shutdown"
  group_name  = "default"
  description = "Stops the AgriBridge EC2 instance after the seven-day assessment period."

  schedule_expression          = "at(${trimsuffix(var.assessment_end_utc, "Z")})"
  schedule_expression_timezone = "Etc/UTC"

  state                   = "ENABLED"
  action_after_completion = "DELETE"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ec2:stopInstances"
    role_arn = aws_iam_role.assessment_shutdown[0].arn

    input = jsonencode({
      InstanceIds = [aws_instance.agribridge.id]
    })
  }
}