
data "aws_ssm_parameter" "amazon_linux_2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_instance" "agribridge" {
  ami                                  = data.aws_ssm_parameter.amazon_linux_2023.value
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
