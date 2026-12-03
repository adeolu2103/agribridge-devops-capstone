terraform {
  backend "s3" {
    bucket       = "agribridge-tf-state-9a1002e8-eu-west-2"
    key          = "agribridge/development/terraform.tfstate"
    region       = "eu-west-2"
    encrypt      = true
    use_lockfile = true
  }
}