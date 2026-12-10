
variable "amazon_linux_2023_ami" {
  description = "Pinned Amazon Linux 2023 AMI ID for the existing AgriBridge server."
  type        = string
  default     = "ami-0a1a30e5973328b45"
  sensitive   = true
}

resource "aws_instance" "agribridge" {
  ami                                  = var.amazon_linux_2023_ami
  instance_type                        = "t3.medium"
  instance_initiated_shutdown_behavior = "stop"
  subnet_id                            = aws_subnet.public.id
  vpc_security_group_ids               = [aws_security_group.ec2.id]
  iam_instance_profile                 = aws_iam_instance_profile.ec2.name
  associate_public_ip_address          = true
  user_data                            = file("${path.module}/user_data.sh")

  credit_specification {
    cpu_credits = "standard"
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_size           = 20
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }

  lifecycle {
    ignore_changes = [user_data]
  }

  tags = {
    Name = "agribridge-development-server"
  }
}
