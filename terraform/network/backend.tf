terraform {
  # The bucket and the state role come from backend.hcl, which stays out of the repository.
  backend "s3" {
    key          = "network/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
