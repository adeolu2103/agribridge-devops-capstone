
resource "aws_vpc" "agribridge" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "agribridge-development-vpc"
  }
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.agribridge.id
  cidr_block              = "10.20.1.0/24"
  availability_zone       = "eu-west-2a"
  map_public_ip_on_launch = false

  tags = {
    Name = "agribridge-development-public-subnet"
  }
}

resource "aws_internet_gateway" "agribridge" {
  vpc_id = aws_vpc.agribridge.id

  tags = {
    Name = "agribridge-development-igw"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.agribridge.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.agribridge.id
  }

  tags = {
    Name = "agribridge-development-public-rt"
  }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_security_group" "ec2" {
  name        = "agribridge-development-ec2-sg"
  description = "Allow public web traffic to AgriBridge"
  vpc_id      = aws_vpc.agribridge.id

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Allow outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "agribridge-development-ec2-sg"
  }
}
