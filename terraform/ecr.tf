resource "aws_ecr_repository" "api" {
  name                 = "agribridge-api"
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = {
    Name = "agribridge-api"
  }
}

resource "aws_ecr_repository" "web" {
  name                 = "agribridge-web"
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = {
    Name = "agribridge-web"
  }
}